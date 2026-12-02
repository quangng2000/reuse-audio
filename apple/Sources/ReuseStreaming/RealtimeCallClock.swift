//@ verify
//@ requires count >= 0
//@ ensures \result == nil <==> start + UInt64(count) > UInt64.max
//@ ensures \result != nil ==> \result! == start + UInt64(count)
func realtimeEnd(_ start: UInt64, _ count: Int) -> UInt64? {
    let (end, overflow) = start.addingReportingOverflow(UInt64(count))
    if overflow { return nil }
    return end
}

//@ verify
//@ pure
//@ requires delay >= 0
//@ ensures \result == (playback > UInt64(delay) ? playback - UInt64(delay) : 0)
func realtimeExpiredPrefix(_ playback: UInt64, _ delay: Int) -> UInt64 {
    let offset = UInt64(delay)
    return playback > offset ? playback - offset : 0
}

//@ verify
//@ pure
//@ requires count >= 0
//@ ensures 0 <= \result && \result <= count
//@ ensures prefix <= start ==> \result == 0
//@ ensures prefix > start && prefix - start >= UInt64(count) ==> \result == count
//@ ensures prefix > start && prefix - start < UInt64(count) ==> UInt64(\result) == prefix - start
func realtimeExpiredCount(_ start: UInt64, _ prefix: UInt64, _ count: Int) -> Int {
    if prefix <= start { return 0 }
    let age = prefix - start
    return age >= UInt64(count) ? count : Int(age)
}
