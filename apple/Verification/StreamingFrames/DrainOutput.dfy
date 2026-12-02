include "BufferedWindows.dfy"
include "StreamingFrameOperations.dfy"

// Match the translated Swift drain's frame slices to the indexed reference.
lemma FullDrainCount<T>(input: seq<T>, before: nat, drained: StreamingFrameDrain<T>)
  requires 640 <= |input| && before <= LiveCount(|input|)
  requires |input| <= 9223372036854775167
  requires 320*|drained.frames| <= |PendingSamples(input, before)|
  requires drained.buffer == DropFirst(PendingSamples(input, before), 320*|drained.frames|)
  requires |drained.frames| == 9223372036854775807 || |drained.buffer| < 640
  requires 0 < |drained.frames| ==> 320*(|drained.frames|-1)+640 <= |PendingSamples(input, before)|
  ensures |drained.frames| == LiveCount(|input|) - before
  ensures drained.buffer == PendingSamples(input, LiveCount(|input|))
{
  var frames := |drained.frames|;
  BufferLength(input, before);
  var len := |PendingSamples(input, before)|;
  assert len <= 9223372036854775807;
  var q := LiveCount(|input|);
  assert len == 320*(q-before + 1)+|input|%320;
  assert frames < 9223372036854775807;
  assert |drained.buffer| == len - 320*frames;
  assert len-320*frames < 640;
  assert q-before <= frames;
  if 0 < frames {
    assert 320*(frames-1)+640 <= len;
    assert frames <= q-before;
  }
  assert DropFirst(PendingSamples(input, before), 320*frames)
    == PendingSamples(input, before)[320*frames..];
  DropLiveFrames(input, before, frames);
}

lemma LiveOutput<T>(seen: seq<T>, input: seq<T>, before: nat,
                    published: seq<seq<T>>, live: seq<seq<T>>)
  requires 640 <= |seen|
  requires 640 <= |input| && seen <= input
  requires before <= LiveCount(|seen|)
  requires LiveCount(|seen|) <= |ExpectedFrames(input)|
  requires |live| == LiveCount(|seen|) - before
  requires published == ExpectedFrames(input)[..before]
  requires forall i :: 0 <= i < |live| ==>
    (320*i+640 <= |PendingSamples(seen, before)| && live[i] == PendingSamples(seen, before)[320*i..320*i+640])
  ensures published+live == ExpectedFrames(input)[..LiveCount(|seen|)]
{
  var combined := published + live;
  var expected := ExpectedFrames(input)[..LiveCount(|seen|)];
  forall i | 0 <= i < |combined| ensures combined[i] == expected[i]
  {
    if before <= i {
      var pos := i - before;
      PhysicalLiveFrame(seen, before, i);
      FrameCannotDependOnFutureInput(seen, input, i);
      assert live[pos] == PendingSamples(seen, before)[320*pos..320*pos+640];
      assert combined[i] == live[pos] == LiveFrame(seen, i) == expected[i];
    }
  }
}

lemma FinalOutput<T>(input: seq<T>, published: seq<seq<T>>, tail: seq<seq<T>>)
  requires 640 <= |input|
  requires published == ExpectedFrames(input)[..LiveCount(|input|)]
  requires |tail| == TailCount(|input|)
  requires forall i :: 0 <= i < |tail| ==>
    (320*i+640 <= |FinishBuffer(input)| && tail[i] == FinishBuffer(input)[320*i..320*i+640])
  ensures published+tail == ExpectedFrames(input)
{
  FrameCount(|input|);
  var combined := published + tail;
  var expected := ExpectedFrames(input);
  forall i | 0 <= i < |combined| ensures combined[i] == expected[i]
  {
    if |published| <= i {
      var pos := i - |published|;
      PhysicalFinalFrame(input, i);
      assert tail[pos] == FinishBuffer(input)[320*pos..320*pos+640];
      assert combined[i] == tail[pos] == FinalFrame(input, i) == expected[i];
    }
  }
}
