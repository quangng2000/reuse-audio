include "RealtimeCallPolicy.dfy"

// On the shipping submit path a valid older packet returns before appending
// or advancing. This loop permits any finite sequence of older generation tags.
method DiscardLatePackets(b: SwiftUInt64, late: seq<SwiftUInt64>) returns (active: SwiftUInt64, accepted: nat)
  requires forall i :: 0 <= i < |late| ==> late[i] < b
  ensures active == b && accepted == 0
{
  active, accepted := b, 0;
  var i := 0;
  while i < |late|
    invariant 0 <= i <= |late| && active == b && accepted == 0
    decreases |late| - i
  {
    var action := realtimeGenerationAction(Some(active), late[i]);
    if action != ignore() {
      accepted := accepted + 1;
      if action == replace() { active := late[i]; }
    }
    i := i + 1;
  }
}

// One valid contiguous current-call hop into an empty queue. The production
// range check runs before classification and the no-gap, no-overflow append branch.
method SubmitFreshHop<T>(active: SwiftUInt64, incoming: SwiftUInt64, pending: RealtimePendingInput<T, SwiftUInt64>,
                         expectedEnd: Option<SwiftUInt64>, start: SwiftUInt64, samples: seq<T>, capacity: SwiftInt)
    returns (queued: RealtimePendingInput<T, SwiftUInt64>, end: SwiftUInt64)
  requires incoming == active && pending.samples == [] && pending.start.None? && |samples| == 320
  requires start + |samples| <= 0xffffffffffffffff && capacity >= 320
  requires expectedEnd.None? || expectedEnd == Some(start)
  ensures queued == MakeRealtimePendingInput(samples, Some(start)) && end == start + 320
{
  var checkedEnd := realtimeEnd(start, |samples|);
  assert checkedEnd.Some?;
  end := checkedEnd.value;
  var ingress := realtimeGenerationAction(Some(active), incoming);
  assert ingress == keep() && (expectedEnd.Some? ==> start == expectedEnd.value);
  assert |samples| <= capacity - |pending.samples|;
  var origin := if |pending.samples| == 0 then Some(start) else pending.start;
  queued := MakeRealtimePendingInput(pending.samples + samples, origin);
}

// processNext dequeues only after the entry and any post-reset checks pass.
method TakeFreshHop<T>(queued: RealtimePendingInput<T, SwiftUInt64>)
    returns (remaining: RealtimePendingInput<T, SwiftUInt64>, input: seq<T>, pushedStart: SwiftUInt64)
  requires |queued.samples| == 320 && queued.start.Some?
  ensures remaining == MakeRealtimePendingInput([], None) && input == queued.samples
  ensures pushedStart == queued.start.value
{
  pushedStart, input := queued.start.value, queued.samples[..320];
  var rest := queued.samples[320..];
  remaining := MakeRealtimePendingInput(rest, if |rest| == 0 then None else Some(pushedStart + 320));
}
