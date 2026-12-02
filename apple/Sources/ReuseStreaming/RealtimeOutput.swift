struct RealtimeOutput<Sample> {
    let samples: [Sample]
    let start: UInt64?
}

//@ verify
//@ requires origin == nil || origin! + UInt64(output.count) <= UInt64.max
//@ ensures (observation != .keep || origin == nil || output.count == 0) ==> \result.start == nil
//@ ensures \result.start == nil <==> \result.samples.count == 0
//@ ensures \result.samples.count <= output.count
//@ ensures observation == .keep && origin != nil && prefix <= origin! && output.count > 0 ==> \result.start == origin && \result.samples == output
//@ ensures observation == .keep && origin != nil && prefix >= origin! + UInt64(output.count) ==> \result.start == nil
//@ ensures observation == .keep && origin != nil && origin! < prefix && prefix < origin! + UInt64(output.count) ==> \result.start == prefix && \result.samples == Array(output[Int(prefix - origin!)...])
func realtimeOutput<Sample: Equatable>(_ observation: RealtimeGenerationAction, _ origin: UInt64?, _ prefix: UInt64,
                                       _ output: [Sample]) -> RealtimeOutput<Sample> {
    guard observation == .keep, let origin else { return RealtimeOutput(samples: [], start: nil) }
    let expired = realtimeExpiredCount(origin, prefix, output.count)
    guard expired < output.count else { return RealtimeOutput(samples: [], start: nil) }
    return RealtimeOutput(samples: Array(output[expired...]), start: origin + UInt64(expired))
}
