include "StreamingFrameOperations.dfy"
include "StreamingSessionOutput.dfy"

// StreamingFrames supplies liveFrames and tailFrames. StreamingSession validates
// each renderer result, so the live output has one empty priming result and the
// rest, including every tail result, contain 320 samples.
method FinishRecording<T(==)>(received: SwiftInt, liveFrames: nat, tailFrames: nat,
                              live: seq<T>, renderedTail: seq<T>)
    returns (tail: seq<T>, emitted: SwiftInt)
  requires received >= 640
  requires liveFrames == received / 320
  requires liveFrames + tailFrames == 1 + (received + 319) / 320
  requires |live| == (liveFrames - 1) * 320 && |renderedTail| == tailFrames * 320
  ensures 1 <= tailFrames <= 2
  ensures |tail| == 320 + received % 320
  ensures 0 <= |renderedTail| - |tail| < 320
  ensures |live + tail| == received && emitted == received
  ensures live + tail == (live + renderedTail)[..received]
{
  var target := streamingTargetFrameCount(received);
  assert target == liveFrames + tailFrames;
  assert received == liveFrames * 320 + received % 320;
  assert (received + 319) / 320 == liveFrames + (received % 320 + 319) / 320;
  assert 1 <= tailFrames <= 2;
  var remaining: SwiftInt := received - |live|;
  assert 320 <= remaining <= |renderedTail|;
  var retained := streamingRetainOutput(renderedTail, remaining, |live|);
  tail, emitted := retained.0, retained.1;
  assert tail == renderedTail[..remaining];
}
