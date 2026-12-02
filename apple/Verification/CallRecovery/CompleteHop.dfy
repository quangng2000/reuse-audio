include "ClockBounds.dfy"
include "RealtimeCallPolicy.dfy"

datatype CallBlock<T> = Block(generation: CallWord, start: CallWord, samples: seq<T>)

// Models the coordinator after a successful, shape-checked push on its serial worker.
// Only the host clock can change during the push. Samples are opaque renderer outputs.
method CompleteHop<T>(active: CallWord, observed: CallWord, prior: RealtimeHopState<CallWord>,
                      pushedStart: CallWord, pending: RealtimePendingInput<T, CallWord>,
                      prefix: CallWord, rendered: seq<T>)
    returns (nextID: CallWord, next: RealtimeHopState<CallWord>, backlog: RealtimePendingInput<T, CallWord>,
             publication: Option<CallBlock<T>>)
  requires |rendered| == (if prior.latentStart.Some? then 320 else 0)
  requires prior.latentStart.Some? ==> prior.latentStart.value + |rendered| <= 0xffffffffffffffff
  ensures nextID == (if observed > active then observed else active)
  ensures observed > active ==> next == MakeRealtimeHopState(None, true, false)
  ensures observed > active ==> backlog == MakeRealtimePendingInput([], None)
  ensures observed <= active ==> backlog == pending
  ensures observed != active ==> publication.None?
  ensures observed == active ==> (next.latentStart == Some(pushedStart) &&
      next.needsReset == prior.needsReset &&
      next.awaitingFirstOutput == (prior.awaitingFirstOutput && prior.latentStart.None?))
  ensures observed == active && prior.latentStart.None? ==> publication.None?
  ensures observed == active && prior.latentStart.Some? ==>
      var origin := prior.latentStart.value;
      var removed := ExpiredSamples(origin, prefix, |rendered|);
      publication == (if removed < |rendered|
                      then Some(Block(active, origin + removed, rendered[removed..])) else None)
{
  var expected := RealtimeHopState_expectedOutputCount(prior);
  assert |rendered| == expected;
  next := RealtimeHopState_afterPush(prior, pushedStart);
  var action := realtimeGenerationAction(Some(active), observed, observed < active);
  nextID, backlog := active, pending;
  if action == replace() {
    nextID := observed;
    backlog := RealtimePendingInput_discard(backlog);
    next := RealtimeHopState_discarded<CallWord>(false);
  }
  var origin := prior.latentStart;
  var expired := if origin.Some? then ExpiredSamples(origin.value, prefix, |rendered|) else 0;
  var completion := realtimeCompletionAction(action, active, observed);
  var removed := realtimeDiscardCount(completion, origin.Some?, |rendered|, expired);
  publication := if removed < |rendered|
                 then Some(Block(active, origin.value + removed, rendered[removed..])) else None;
}

// Exercise a real, nonempty in-flight result from A; getting None can only be
// explained by the call switch when the block was still timely.
method DiscardOldCompletion<T>(a: CallWord, b: CallWord, origin: CallWord, pushed: CallWord,
                               oldQueue: RealtimePendingInput<T, CallWord>, prefix: CallWord, oldAudio: seq<T>)
    returns (active: CallWord, state: RealtimeHopState<CallWord>, backlog: RealtimePendingInput<T, CallWord>,
             publication: Option<CallBlock<T>>)
  requires a < b && |oldAudio| == 320 && origin + 320 <= 0xffffffffffffffff
  ensures backlog == MakeRealtimePendingInput([], None)
  ensures active == b && state == MakeRealtimeHopState(None, true, false) && publication.None?
{
  var running := MakeRealtimeHopState(Some(origin), false, false);
  active, state, backlog, publication := CompleteHop(a, b, running, pushed, oldQueue, prefix, oldAudio);
}
