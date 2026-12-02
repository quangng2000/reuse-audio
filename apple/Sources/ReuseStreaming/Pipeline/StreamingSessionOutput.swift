// NVIDIA Real-time RE-USE adaptation; NVIDIA One-Way Noncommercial License (NSCLv1).
// See LICENSE in this module. Noncommercial research and education only.

//@ verify
//@ requires 0 <= limit && 0 <= emitted
//@ requires emitted + min(limit, output.count) <= Int.max
//@ ensures \result.0.count == min(limit, output.count)
//@ ensures \result.0 == Array(output.prefix(limit))
//@ ensures \result.1 == emitted + \result.0.count
func streamingRetainOutput<Sample: Equatable>(_ output: [Sample], limit: Int, emitted: Int)
    -> (samples: [Sample], emitted: Int) {
    let retained = Array(output.prefix(limit))
    return (retained, emitted + retained.count)
}
