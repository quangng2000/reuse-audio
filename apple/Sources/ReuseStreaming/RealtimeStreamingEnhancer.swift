/// Optional bounded live-stream coordinator. Use exclusively from one serial worker,
/// never a render callback. Not thread-safe or reentrant. All positions share a 16 kHz clock.
public final class RealtimeStreamingEnhancer {
    public var statistics: RealtimeStreamingStatistics { counters }
    public var pendingSampleCount: Int { pending.samples.count }

    let configuration: RealtimeStreamingConfiguration
    let pushSamples: ([Float]) throws -> [Float]
    let resetModel: () -> Void
    var counters = RealtimeStreamingStatistics()
    var pending = RealtimePendingInput<Float, UInt64>(samples: [], start: nil)
    var expectedInputEnd: UInt64?
    var generation: UInt64?
    var hops = RealtimeHopState<UInt64>.discarded(retainingHop: false)
    var latestPlaybackSample: UInt64 = 0

    // Injection point for deterministic coordinator tests without MLX or model weights.
    init(configuration: RealtimeStreamingConfiguration,
         push: @escaping ([Float]) throws -> [Float], reset: @escaping () -> Void) {
        self.configuration = configuration
        pushSamples = push
        resetModel = reset
    }

    /// Accepts any chunk size. Invalid or overlapping input leaves state unchanged.
    /// Stale generations are discarded; a new generation invalidates the old model stream.
    public func submit(_ block: RealtimeAudioBlock) throws {
        let (end, overflow) = block.startSample.addingReportingOverflow(UInt64(block.samples.count))
        guard !overflow else { throw RealtimeStreamingError.sampleRangeOverflow }
        guard block.samples.allSatisfy({ $0.isFinite }) else { throw RealtimeStreamingError.nonfiniteInput }
        let action = generationAction(for: block.generation)
        if action == .ignore {
            increase(\.discardedInputSamples, by: UInt64(block.samples.count))
            return
        }
        if action == .keep, let expectedInputEnd, block.startSample < expectedInputEnd {
            throw RealtimeStreamingError.overlappingInput
        }
        if action == .replace { advanceGeneration(block.generation) }
        guard !block.samples.isEmpty else { return }
        if let expectedInputEnd, block.startSample > expectedInputEnd {
            discardStream()
            increase(\.gapResets)
        }
        if block.samples.count > configuration.maximumPendingSamples - pending.samples.count {
            retainNewestSubmittedHop(block, end: end)
            increase(\.overflowResets)
        } else {
            if pending.samples.isEmpty { pending.start = block.startSample }
            pending.samples.append(contentsOf: block.samples)
        }
        expectedInputEnd = end
    }

    /// Explicit lifecycle reset. Generations never move backwards; a same-generation
    /// reset preserves accepted-input ordering. Model reset runs before the next push.
    public func reset(generation: UInt64) {
        switch generationAction(for: generation) {
        case .ignore: return
        case .keep: discardStream()
        case .replace: advanceGeneration(generation)
        }
    }

    private func generationAction(for incoming: UInt64) -> RealtimeGenerationAction {
        let isOlder = generation.map { incoming < $0 } ?? false
        return realtimeGenerationAction(generation, incoming, isOlder)
    }

    private func advanceGeneration(_ next: UInt64) {
        if generation != nil { increase(\.generationResets) }
        discardStream()
        generation = next
        expectedInputEnd = nil
        latestPlaybackSample = 0
    }

    func observePlayback(_ position: RealtimePlaybackPosition) -> RealtimeGenerationAction {
        let action = generationAction(for: position.generation)
        if action == .ignore { return action }
        if action == .replace { advanceGeneration(position.generation) }
        latestPlaybackSample = max(latestPlaybackSample, position.nextSample)
        return action
    }

    var expiredSourcePrefix: UInt64 {
        let delay = UInt64(configuration.playoutDelaySamples)
        return latestPlaybackSample > delay ? latestPlaybackSample - delay : 0
    }

    func fullyExpired(start: UInt64) -> Bool {
        let prefix = expiredSourcePrefix
        return prefix >= start && prefix - start >= 320
    }

    func discardStream() {
        increase(\.discardedInputSamples, by: UInt64(pending.samples.count))
        if hops.latentStart != nil { increase(\.discardedInputSamples, by: 320) }
        pending.discard()
        hops = .discarded(retainingHop: false)
    }

    func retainNewestSubmittedHop(_ block: RealtimeAudioBlock, end: UInt64) {
        // Never concatenate a potentially huge caller block with the existing queue.
        let fromPending = max(0, 320 - block.samples.count)
        var newest = Array(pending.samples.suffix(fromPending))
        newest.append(contentsOf: block.samples.suffix(320))
        increase(\.discardedInputSamples, by: UInt64(pending.samples.count - fromPending))
        increase(\.discardedInputSamples, by: UInt64(max(0, block.samples.count - 320)))
        if hops.latentStart != nil { increase(\.discardedInputSamples, by: 320) }
        pending.samples = newest
        pending.start = end - 320
        hops = .discarded(retainingHop: true)
    }

    func recoverDeadline() {
        let start = pending.start! + UInt64(pending.samples.count - 320)
        let newest = fullyExpired(start: start) ? [] : Array(pending.samples.suffix(320))
        increase(\.discardedInputSamples, by: UInt64(pending.samples.count - newest.count))
        if hops.latentStart != nil { increase(\.discardedInputSamples, by: 320) }
        pending.samples = newest
        pending.start = newest.isEmpty ? nil : start
        hops = .discarded(retainingHop: !newest.isEmpty)
        increase(\.deadlineResets)
    }

    func increase(_ field: WritableKeyPath<RealtimeStreamingStatistics, UInt64>, by amount: UInt64 = 1) {
        let (value, overflow) = counters[keyPath: field].addingReportingOverflow(amount)
        counters[keyPath: field] = overflow ? .max : value
    }
}
