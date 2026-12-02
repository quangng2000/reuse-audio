include "RealtimeCallPolicy.dfy"
include "ClockBounds.dfy"

// On the shipping submit path .ignore returns before appending or advancing.
// This loop permits any finite sequence, including empty and repeated stale tags.
method DiscardLatePackets(b: CallWord, late: seq<CallWord>) returns (active: CallWord, accepted: nat)
  requires forall i :: 0 <= i < |late| ==> late[i] < b
  ensures active == b && accepted == 0
{
  active, accepted := b, 0;
  var i := 0;
  while i < |late|
    invariant 0 <= i <= |late| && active == b && accepted == 0
    decreases |late| - i
  {
    var action := realtimeGenerationAction(Some(active), late[i], late[i] < active);
    if action != ignore() {
      accepted := accepted + 1;
      if action == replace() { active := late[i]; }
    }
    i := i + 1;
  }
}

// One valid contiguous current-call hop into an empty queue. This mirrors
// native UInt64 range validation and the no-gap, no-overflow append branch.
method SubmitFreshHop<T>(active: CallWord, incoming: CallWord, pending: RealtimePendingInput<T, CallWord>,
                         expectedEnd: Option<CallWord>, start: CallWord, samples: seq<T>, capacity: SwiftInt)
    returns (queued: RealtimePendingInput<T, CallWord>, end: CallWord)
  requires incoming == active && pending.samples == [] && pending.start.None? && |samples| == 320
  requires start + |samples| <= 0xffffffffffffffff && capacity >= 320
  requires expectedEnd.None? || expectedEnd == Some(start)
  ensures queued == MakeRealtimePendingInput(samples, Some(start)) && end == start + 320
{
  end := start + |samples|;
  var ingress := realtimeGenerationAction(Some(active), incoming, incoming < active);
  assert ingress == keep() && (expectedEnd.Some? ==> start == expectedEnd.value);
  assert |samples| <= capacity - |pending.samples|;
  var origin := if |pending.samples| == 0 then Some(start) else pending.start;
  queued := MakeRealtimePendingInput(pending.samples + samples, origin);
}

// processNext dequeues only after the entry and any post-reset checks pass.
method TakeFreshHop<T>(queued: RealtimePendingInput<T, CallWord>)
    returns (remaining: RealtimePendingInput<T, CallWord>, input: seq<T>, pushedStart: CallWord)
  requires |queued.samples| == 320 && queued.start.Some?
  ensures remaining == MakeRealtimePendingInput([], None) && input == queued.samples
  ensures pushedStart == queued.start.value
{
  pushedStart, input := queued.start.value, queued.samples[..320];
  var rest := queued.samples[320..];
  remaining := MakeRealtimePendingInput(rest, if |rest| == 0 then None else Some(pushedStart + 320));
}
