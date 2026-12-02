//@ verify
//@ requires incoming.count > 0 && pending.count + incoming.count >= 320
//@ requires end >= 320
//@ ensures \result.0.count == 320
//@ ensures \result.1 == end - 320
//@ ensures incoming.count >= 320 ==> \result.0 == Array(incoming.suffix(320))
//@ ensures incoming.count < 320 ==> \result.0 == Array(pending.suffix(320 - incoming.count)) + incoming
//@ ensures \result.2 == pending.count - max(0, 320 - incoming.count)
//@ ensures \result.3 == max(0, incoming.count - 320)
func realtimeOverflowSuffix<Sample: Equatable>(_ pending: [Sample], _ incoming: [Sample], _ end: UInt64)
    -> (samples: [Sample], start: UInt64, droppedPending: Int, droppedIncoming: Int) {
    let fromPending = max(0, 320 - incoming.count)
    let droppedPending = pending.count - fromPending
    let droppedIncoming = max(0, incoming.count - 320)
    // Slice before joining so even oversized input only copies one hop.
    let newest = Array(pending[droppedPending...] + incoming[droppedIncoming...])
    return (newest, end - 320, droppedPending, droppedIncoming)
}

//@ verify
//@ requires pending.count >= 320
//@ requires start + UInt64(pending.count) <= UInt64.max
//@ ensures \result.0.count == (prefix >= start + UInt64(pending.count) ? 0 : 320)
//@ ensures prefix >= start + UInt64(pending.count) ==> \result.1 == nil
//@ ensures prefix < start + UInt64(pending.count) ==> \result.1 == start + UInt64(pending.count - 320)
//@ ensures prefix < start + UInt64(pending.count) ==> \result.0 == Array(pending.suffix(320))
//@ ensures \result.2 == pending.count - \result.0.count
func realtimeDeadlineSuffix<Sample: Equatable>(_ pending: [Sample], _ start: UInt64, _ prefix: UInt64)
    -> (samples: [Sample], start: UInt64?, dropped: Int) {
    let newestStart = start + UInt64(pending.count - 320)
    if realtimeExpiredCount(newestStart, prefix, 320) == 320 {
        return ([], nil, pending.count)
    }
    return (Array(pending.suffix(320)), newestStart, pending.count - 320)
}
