include "CompleteHop.dfy"
include "FreshIngress.dfy"

// The serial caller has submitted one valid contiguous 320-sample hop into an
// empty queue. These assertions discharge the entry, deadline and reset guards
// on the successful path; reset and inference are opaque synchronous callbacks.
method BeginTimelyHop(id: SwiftUInt64, state: RealtimeHopState<SwiftUInt64>, start: SwiftUInt64,
                      entryPrefix: SwiftUInt64, resetPrefix: SwiftUInt64)
    returns (ready: RealtimeHopState<SwiftUInt64>, resetBeforePush: bool)
  requires entryPrefix <= (if state.latentStart.Some? then state.latentStart.value else start)
  requires resetPrefix <= (if state.latentStart.Some? then state.latentStart.value else start)
  ensures !ready.needsReset && ready.latentStart == state.latentStart
  ensures resetBeforePush == state.needsReset
  ensures ready.awaitingFirstOutput == (state.needsReset || state.awaitingFirstOutput)
{
  var entry := realtimeGenerationAction(Some(id), id);
  assert entry == keep();
  var origin := if state.latentStart.Some? then state.latentStart.value else start;
  assert realtimeExpiredCount(origin, entryPrefix, 320) < 320;
  ready, resetBeforePush := state, false;
  if state.needsReset {
    resetBeforePush := true;
    ready := RealtimeHopState_afterReset(ready, false);
    var clockAfterReset := realtimeGenerationAction(Some(id), id);
    var resetAction := realtimeCompletionAction(clockAfterReset, id, id);
    assert resetAction == keep();
    assert realtimeExpiredCount(origin, resetPrefix, 320) < 320;
    ready := RealtimeHopState_afterReset(ready, true);
  }
}

// One old completion, any delayed older packets, then two successful current
// pushes. clocks[0] observes the switch; [1..4] span startup/reset/second entry;
// [5] is the post-inference playback snapshot for the returned block.
datatype InFlight<T> = Old(id: SwiftUInt64, origin: SwiftUInt64, pushed: SwiftUInt64,
                           pending: RealtimePendingInput<T, SwiftUInt64>, rendered: seq<T>)
datatype FreshAudio<T> = Audio(firstHop: seq<T>, secondHop: seq<T>, renderedFirst: seq<T>)

method RecoverNewCall<T(==)>(previous: InFlight<T>, b: SwiftUInt64, first: SwiftUInt64, late: seq<SwiftUInt64>,
                         clocks: seq<SwiftUInt64>, delay: SwiftInt, capacity: SwiftInt, audio: FreshAudio<T>)
    returns (publication: Option<CallBlock<T>>, resetsBeforeFirst: nat)
  requires previous.id < b && previous.origin + 320 <= 0xffffffffffffffff && |previous.rendered| == 320
  requires forall i :: 0 <= i < |late| ==> late[i] < b
  requires first + 640 <= 0xffffffffffffffff && capacity >= 320
  requires |audio.firstHop| == 320 && |audio.secondHop| == 320 && |audio.renderedFirst| == 320
  requires 0 <= delay && |clocks| == 6
  requires forall i, j :: 0 <= i <= j < |clocks| ==> clocks[i] <= clocks[j]
  // This sum is a mathematical deadline; it can exceed the UInt64 clock range.
  requires clocks[5] <= first + delay
  ensures publication == Some(Block(b, first, audio.renderedFirst)) && resetsBeforeFirst == 1
{
  var active, clean, queue, stale := DiscardOldCompletion(previous.id, b, previous.origin, previous.pushed,
                                                   previous.pending, realtimeExpiredPrefix(clocks[0], delay), previous.rendered);
  assert stale.None? && clean.needsReset && clean.latentStart.None?;
  var accepted;
  active, accepted := DiscardLatePackets(active, late);
  assert active == b && accepted == 0;

  var inputEnd;
  queue, inputEnd := SubmitFreshHop(active, b, queue, None, first, audio.firstHop, capacity);
  assert |queue.samples| >= 320;
  var ready, reset := BeginTimelyHop(active, clean, queue.start.value, realtimeExpiredPrefix(clocks[1], delay),
                                     realtimeExpiredPrefix(clocks[2], delay));
  var input, pushed;
  queue, input, pushed := TakeFreshHop(queue);
  assert input == audio.firstHop;
  resetsBeforeFirst := if reset then 1 else 0;
  var primed: RealtimeHopState<SwiftUInt64>, firstOutput: Option<CallBlock<T>>;
  active, primed, queue, firstOutput := CompleteHop(active, b, ready, pushed, queue, realtimeExpiredPrefix(clocks[3], delay), []);
  assert firstOutput.None? && primed.latentStart == Some(first) && primed.awaitingFirstOutput;

  var second: SwiftUInt64 := first + 320;
  queue, inputEnd := SubmitFreshHop(active, b, queue, Some(inputEnd), second, audio.secondHop, capacity);
  assert |queue.samples| >= 320;
  ready, reset := BeginTimelyHop(active, primed, queue.start.value, realtimeExpiredPrefix(clocks[4], delay),
                                 realtimeExpiredPrefix(clocks[4], delay));
  assert !reset;
  queue, input, pushed := TakeFreshHop(queue);
  assert input == audio.secondHop;
  var finished: RealtimeHopState<SwiftUInt64>;
  active, finished, queue, publication := CompleteHop(active, b, ready, pushed, queue,
                                                      realtimeExpiredPrefix(clocks[5], delay), audio.renderedFirst);
  assert !finished.awaitingFirstOutput;
}
