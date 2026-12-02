include "RealtimeCallPolicy.dfy"

datatype CallBlock<T> = Block(generation: SwiftUInt64, start: SwiftUInt64, samples: seq<T>)

// Models the coordinator after a successful, shape-checked push on its serial worker.
// Only the host clock can change during the push. Samples are opaque renderer outputs.
method CompleteHop<T>(active: SwiftUInt64, observed: SwiftUInt64, prior: RealtimeHopState<SwiftUInt64>,
                      pushedStart: SwiftUInt64, pending: RealtimePendingInput<T, SwiftUInt64>,
                      prefix: SwiftUInt64, rendered: seq<T>)
    returns (nextID: SwiftUInt64, next: RealtimeHopState<SwiftUInt64>, backlog: RealtimePendingInput<T, SwiftUInt64>,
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
      publication == (if prefix <= origin then Some(Block(active, origin, rendered))
                      else if prefix < origin + |rendered|
                      then Some(Block(active, prefix, rendered[prefix - origin..])) else None)
{
  var expected := RealtimeHopState_expectedOutputCount(prior);
  assert |rendered| == expected;
  next := RealtimeHopState_afterPush(prior, pushedStart);
  var action := realtimeGenerationAction(Some(active), observed);
  nextID, backlog := active, pending;
  if action == replace() {
    nextID := observed;
    backlog := RealtimePendingInput_discard(backlog);
    next := RealtimeHopState_discarded<SwiftUInt64>(false);
  }
  var origin := prior.latentStart;
  var expired := if origin.Some? then realtimeExpiredCount(origin.value, prefix, |rendered|) else 0;
  var completion := realtimeCompletionAction(action, active, observed);
  var removed := realtimeDiscardCount(completion, origin.Some?, |rendered|, expired);
  publication := if removed < |rendered|
                 then Some(Block(active, origin.value + removed, rendered[removed..])) else None;
}

// Exercise a real, nonempty in-flight result from A; getting None can only be
// explained by the call switch when the block was still timely.
method DiscardOldCompletion<T>(a: SwiftUInt64, b: SwiftUInt64, origin: SwiftUInt64, pushed: SwiftUInt64,
                               oldQueue: RealtimePendingInput<T, SwiftUInt64>, prefix: SwiftUInt64, oldAudio: seq<T>)
    returns (active: SwiftUInt64, state: RealtimeHopState<SwiftUInt64>, backlog: RealtimePendingInput<T, SwiftUInt64>,
             publication: Option<CallBlock<T>>)
  requires a < b && |oldAudio| == 320 && origin + 320 <= 0xffffffffffffffff
  ensures backlog == MakeRealtimePendingInput([], None)
  ensures active == b && state == MakeRealtimeHopState(None, true, false) && publication.None?
{
  var running := MakeRealtimeHopState(Some(origin), false, false);
  active, state, backlog, publication := CompleteHop(a, b, running, pushed, oldQueue, prefix, oldAudio);
}
