include "CompleteHop.dfy"
include "RealtimeCallClock.dfy"

// The worker takes the maximum accepted playback position in each call.
// entry and completed are effective positions, in 16 kHz samples. The
// deadline can exceed the clock range, so use a mathematical integer budget.
method CompleteRenderedHop<T(==)>(active: SwiftUInt64, observed: SwiftUInt64, origin: SwiftUInt64,
                                  pushed: SwiftUInt64, entry: SwiftUInt64, completed: SwiftUInt64,
                                  delay: SwiftInt, rendered: seq<T>) returns (publication: Option<CallBlock<T>>)
  requires origin + 320 <= 0xffffffffffffffff && |rendered| == 320
  requires entry <= completed && delay >= 0
  ensures observed != active ==> publication.None?
  ensures observed == active ==>
    var elapsed := (completed as int) - entry;
    var budget := (origin as int) + delay - entry;
    var late := elapsed - budget;
    publication == (if late <= 0 then Some(Block(active, origin, rendered))
                    else if late < 320 then Some(Block(active, origin + late, rendered[late..]))
                    else None)
{
  var prefix := realtimeExpiredPrefix(completed, delay);
  var deadline := (origin as int) + delay;
  if completed <= deadline {
    assert prefix <= origin;
  } else {
    assert prefix == origin + (completed - deadline);
  }
  var prior := MakeRealtimeHopState(Some(origin), false, false);
  var pending: RealtimePendingInput<T, SwiftUInt64> := MakeRealtimePendingInput([], None);
  var _, _, _, ready := CompleteHop(active, observed, prior, pushed, pending, prefix, rendered);
  publication := ready;
}
