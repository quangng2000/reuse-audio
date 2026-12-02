include "RealtimeBacklog.dfy"
include "RealtimeCallClock.dfy"

method KeepLatestOnOverflow<T(==)>(pending: SwiftArray<T>, incoming: SwiftArray<T>,
                                   incomingStart: SwiftUInt64, capacity: SwiftInt)
    returns (retained: SwiftArray<T>, start: SwiftUInt64, discarded: int)
  requires capacity >= 320 && |pending| <= capacity && |incoming| <= 0x7fffffffffffffff
  requires |incoming| > capacity - |pending|
  requires |pending| <= incomingStart && incomingStart + |incoming| <= 0xffffffffffffffff
  ensures |retained| == 320 <= capacity
  ensures retained == (pending + incoming)[|pending| + |incoming| - 320..]
  ensures start + |retained| == incomingStart + |incoming|
  ensures discarded + |retained| == |pending| + |incoming|
{
  var end := realtimeEnd(incomingStart, |incoming|);
  assert end.Some?;
  var selected := realtimeOverflowSuffix(pending, incoming, end.value);
  retained, start, discarded := selected.0, selected.1, (selected.2 as int) + (selected.3 as int);
  var joined := pending + incoming;
  var first := |joined| - 320;
  if |incoming| < 320 {
    assert joined[first..|pending|] == pending[first..];
    assert joined[|pending|..] == incoming;
    assert joined[first..] == joined[first..|pending|] + joined[|pending|..];
  } else {
    assert joined[first..] == incoming[|incoming|-320..];
  }
}

method CatchUpToDeadline<T(==)>(pending: SwiftArray<T>, start: SwiftUInt64, playback: SwiftUInt64, delay: SwiftInt)
    returns (retained: SwiftArray<T>, origin: Option<SwiftUInt64>, discarded: SwiftInt)
  requires 320 <= |pending| <= 0x7fffffffffffffff
  requires start + |pending| <= 0xffffffffffffffff && delay >= 0
  ensures |retained| + discarded == |pending|
  // A source sample expires when playback passes its timestamp plus its delay.
  ensures playback >= start + |pending| + delay ==> retained == [] && origin.None?
  ensures playback < start + |pending| + delay ==>
    retained == pending[|pending|-320..] && origin == Some(start + |pending| - 320)
{
  var prefix := realtimeExpiredPrefix(playback, delay);
  var selected := realtimeDeadlineSuffix(pending, start, prefix);
  retained, origin, discarded := selected.0, selected.1, selected.2;
}
