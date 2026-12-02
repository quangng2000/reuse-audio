include "FrameBuffer.dfy"
include "ReferenceFrames.dfy"

lemma PhysicalLiveFrame<T>(input: seq<T>, emitted: nat, frame: nat)
  requires |input| >= 640 && emitted <= frame < LiveCount(|input|)
  ensures 320*(frame-emitted)+640 <= |PendingSamples(input, emitted)|
  ensures PendingSamples(input, emitted)[320*(frame-emitted)..320*(frame-emitted)+640] == LiveFrame(input, frame)
{
  var base := 320*(frame-emitted);
  var buffer := PendingSamples(input, emitted);
  BufferLength(input, emitted);
  var window := buffer[base..base+640];
  forall i | 0 <= i < 640
    ensures window[i] == LiveFrame(input, frame)[i]
  {
    LiveFrameIndex(|input|, frame, i);
    var pos := 320*frame + i;
    var raw := pos - 320;
    assert raw == FrameStart(frame) + i;
    assert LiveFrame(input, frame)[i] == ReflectedSample(input, raw);
    assert window[i] == LeftPadded(input)[pos];
    if pos < 320 {
      assert LeftPadded(input)[pos] == LeadingPad(input)[pos] == input[320-pos];
      assert 320 - pos == MirrorIndex(|input|, raw);
    } else {
      assert LeftPadded(input)[pos] == input[raw];
      assert raw == MirrorIndex(|input|, raw);
    }
  }
}

function FinishBuffer<T>(input: seq<T>): seq<T>
  requires |input| >= 640
{
  PendingSamples(input, LiveCount(|input|)) + TrailingPad(RecentSamples(input))
}

lemma FinishBufferSupportsTarget<T>(input: seq<T>)
  requires |input| >= 640
  ensures 1 <= TailCount(|input|) <= 2
  ensures 320 * TailCount(|input|) + 320 <= |FinishBuffer(input)|
{
  FrameCount(|input|);
  var n := |input|;
  var r := n % 320;
  var tail := RecentSamples(input);
  assert |TrailingPad(tail)| >= 639;
  if r == 0 {
    assert 320 <= |PendingSamples(input, LiveCount(n))|;
  } else {
    assert 321 <= |PendingSamples(input, LiveCount(n))|;
  }
}

lemma PhysicalFinalFrame<T>(input: seq<T>, frame: nat)
  requires |input| >= 640 && LiveCount(|input|) <= frame < FinishedCount(|input|)
  ensures 320*(frame-LiveCount(|input|))+640 <= |FinishBuffer(input)|
  ensures var i := 320*(frame-LiveCount(|input|)); FinishBuffer(input)[i..i+640] == FinalFrame(input, frame)
{
  FrameCount(|input|);
  FinishBufferSupportsTarget(input);
  var q := LiveCount(|input|);
  var base := 320*(frame-q);
  var buffer := FinishBuffer(input);
  var pending := PendingSamples(input, q);
  var recent := RecentSamples(input);
  var window := buffer[base..base+640];
  forall i | 0 <= i < 640
    ensures window[i] == FinalFrame(input, frame)[i]
  {
    FinishedFrameIndex(|input|, frame, i);
    var raw := FrameStart(frame) + i;
    assert 0 <= raw;
    if base+i < |pending| {
      assert window[i] == LeftPadded(input)[320*frame+i] == input[raw];
      assert raw < |input|;
      assert raw == MirrorIndex(|input|, raw);
    } else {
      var offset := base+i-|pending|;
      assert offset == raw - |input|;
      assert window[i] == TrailingPad(recent)[offset] == recent[|recent|-2-offset];
      assert |recent| + TailStart(|input|) == |input|;
      assert recent[|recent|-2-offset] == input[|input|-2-offset];
      assert |input|-2-offset == MirrorIndex(|input|, raw);
    }
  }
}
