enum RealtimeGenerationAction: Equatable {
    case ignore, keep, replace
}

//@ verify
//@ ensures active == nil ==> \result == .replace
//@ ensures active != nil && incoming < active! ==> \result == .ignore
//@ ensures active == incoming ==> \result == .keep
//@ ensures active != nil && incoming > active! ==> \result == .replace
func realtimeGenerationAction(_ active: UInt64?, _ incoming: UInt64) -> RealtimeGenerationAction {
    guard let active else { return .replace }
    if incoming < active { return .ignore }
    if incoming == active { return .keep }
    return .replace
}

//@ verify
//@ ensures observation == .ignore ==> \result == .ignore
//@ ensures observation != .ignore && started == observed ==> \result == .keep
//@ ensures observation != .ignore && started != observed ==> \result == .replace
func realtimeCompletionAction<ID: Equatable>(_ observation: RealtimeGenerationAction,
                                             _ started: ID, _ observed: ID) -> RealtimeGenerationAction {
    if observation == .ignore { return .ignore }
    if started == observed { return .keep }
    return .replace
}

struct RealtimePendingInput<Sample, Position: Equatable> {
    var samples: [Sample]
    var start: Position?

    //@ verify
    //@ ensures samples.count == 0 && start == nil
    mutating func discard() {
        samples = []
        start = nil
    }
}

struct RealtimeHopState<Position: Equatable> {
    let latentStart: Position?
    let needsReset: Bool
    let awaitingFirstOutput: Bool

    //@ verify
    //@ ensures \result.latentStart == nil && \result.needsReset
    //@ ensures \result.awaitingFirstOutput == retainingHop
    static func discarded(retainingHop: Bool) -> RealtimeHopState<Position> {
        RealtimeHopState(latentStart: nil, needsReset: true, awaitingFirstOutput: retainingHop)
    }

    //@ verify
    //@ ensures \result.latentStart == latentStart && !\result.needsReset
    //@ ensures \result.awaitingFirstOutput == ready
    func afterReset(ready: Bool) -> RealtimeHopState<Position> {
        RealtimeHopState(latentStart: latentStart, needsReset: false, awaitingFirstOutput: ready)
    }

    // A validated push with a latent hop completes 320 samples. Release the
    // startup latch even if the playback clock later rejects that output.
    //@ verify
    //@ ensures \result.latentStart == start && \result.needsReset == needsReset
    //@ ensures \result.awaitingFirstOutput == (awaitingFirstOutput && latentStart == nil)
    func afterPush(start: Position) -> RealtimeHopState<Position> {
        RealtimeHopState(latentStart: start, needsReset: needsReset,
                         awaitingFirstOutput: awaitingFirstOutput && latentStart == nil)
    }

    //@ verify
    //@ ensures \result == (latentStart == nil ? 0 : 320)
    func expectedOutputCount() -> Int {
        latentStart == nil ? 0 : 320
    }
}

//@ verify
//@ requires 0 <= expired && expired <= outputCount
//@ ensures 0 <= \result && \result <= outputCount
//@ ensures (observation != .keep || !hasOrigin) ==> \result == outputCount
//@ ensures observation == .keep && hasOrigin ==> \result == expired
func realtimeDiscardCount(_ observation: RealtimeGenerationAction, _ hasOrigin: Bool,
                          _ outputCount: Int, _ expired: Int) -> Int {
    if observation != .keep || !hasOrigin { return outputCount }
    return expired
}
