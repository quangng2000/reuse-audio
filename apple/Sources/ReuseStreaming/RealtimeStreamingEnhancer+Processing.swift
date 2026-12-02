extension RealtimeStreamingEnhancer {
    /// Processes at most one 320-sample hop. Refresh host ingress between calls.
    /// The host must still revalidate returned tags before rendering: the clock keeps moving.
    public func processNext(playbackPosition: () -> RealtimePlaybackPosition) throws -> RealtimeAudioBlock? {
        guard observePlayback(playbackPosition()) != .ignore, pending.samples.count >= 320 else { return nil }
        let nextOutput = hops.latentStart ?? pending.start!
        if (!hops.awaitingFirstOutput || hops.needsReset) && fullyExpired(start: nextOutput) { recoverDeadline() }
        guard pending.samples.count >= 320 else { return nil }
        if hops.needsReset {
            let resetGeneration = generation!
            resetModel()
            increase(\.modelResets)
            hops = hops.afterReset(ready: false)
            // Reset can run synchronous GPU work too. Its entry clock cannot
            // authorize a later push after the generation or deadline changes.
            guard observeCompletion(playbackPosition(), startedIn: resetGeneration) == .keep else { return nil }
            if fullyExpired(start: hops.latentStart ?? pending.start!) {
                recoverDeadline()
                return nil
            }
            hops = hops.afterReset(ready: true)
        }
        let pushedStart = pending.start!
        let pushedGeneration = generation!
        let outputStart = hops.latentStart
        let expected = hops.expectedOutputCount()
        let input = Array(pending.samples.prefix(320))
        pending.samples.removeFirst(320)
        pending.start = pending.samples.isEmpty ? nil : pushedStart + 320
        let output: [Float]
        do {
            output = try pushSamples(input)
        } catch {
            inferenceFailed(playback: playbackPosition())
            throw error
        }
        let after = playbackPosition()
        do {
            guard output.allSatisfy({ $0.isFinite }) else { throw RealtimeStreamingError.nonfiniteOutput }
            guard output.count == expected else {
                throw RealtimeStreamingError.unexpectedOutputCount(expected: expected, actual: output.count)
            }
        } catch {
            increase(\.discardedOutputSamples, by: UInt64(output.count))
            inferenceFailed(playback: after)
            throw error
        }
        hops = hops.afterPush(start: pushedStart)
        increase(\.processedHops)
        let observation = observeCompletion(after, startedIn: pushedGeneration)
        let prefix = expiredSourcePrefix
        let expired = outputStart.map { start in
            prefix > start ? Int(min(UInt64(output.count), prefix - start)) : 0
        } ?? 0
        let removed = realtimeDiscardCount(observation, outputStart != nil, output.count, expired)
        increase(\.discardedOutputSamples, by: UInt64(removed))
        guard let outputStart, removed < output.count else { return nil }
        return RealtimeAudioBlock(samples: Array(output.dropFirst(removed)),
                                  startSample: outputStart + UInt64(removed), generation: pushedGeneration)
    }

    private func observeCompletion(_ position: RealtimePlaybackPosition,
                                   startedIn generation: UInt64) -> RealtimeGenerationAction {
        let observation = observePlayback(position)
        return realtimeCompletionAction(observation, generation, position.generation)
    }

    private func inferenceFailed(playback: RealtimePlaybackPosition) {
        // The current push may have consumed input before throwing. Discard it,
        // the older latent hop, and pending input before resetting the vendor model.
        increase(\.inferenceFailures)
        increase(\.discardedInputSamples, by: 320)
        discardStream()
        _ = observePlayback(playback)
    }
}
