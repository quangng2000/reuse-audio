include "DrainOutput.dfy"

// The loop composes the shipping Swift buffering operations over an arbitrary
// finite partition. input and cuts stand for the known concatenation and chunk
// lengths. The only stream-size premise is headroom for the bounded padding.
method ChunksProduceCanonicalFrames<T(==)>(input: seq<T>, cuts: seq<nat>)
    returns (frames: seq<seq<T>>)
  requires 640 <= |input| <= 9223372036854775167
  requires SamplesThrough(cuts) == |input|
  ensures frames == ExpectedFrames(input)
  ensures |frames| == 1 + (|input| + 319) / 320
{
  frames := [];
  var buffer: seq<T> := [];
  var recent: seq<T> := [];
  var delivered: nat := 0;
  var emitted: nat := 0;
  var expected := ExpectedFrames(input);
  for c := 0 to |cuts|
    invariant delivered == SamplesThrough(cuts[..c]) <= |input|
    invariant emitted == LiveCount(delivered) <= |expected|
    invariant frames == expected[..emitted]
    invariant recent == RecentSamples(input[..delivered])
    invariant buffer == PendingSamples(input[..delivered], emitted)
  {
    NextChunk(cuts, c);
    PrefixLengthBound(cuts, c+1);
    var prior := input[..delivered];
    var prev := delivered;
    delivered := delivered + cuts[c];
    var chunk := input[prev..delivered];
    var seen := input[..delivered];
    assert chunk == seen[prev..];
    assert prior+chunk == seen;
    RecentPreservedOnAppend(prior, chunk);
    assert |recent| <= |prior| && |recent| <= 641;
    recent := streamingKeepRecent(recent, chunk);
    assert recent == RecentSamples(seen);
    PushBufferMatchesReference(prior, chunk, emitted, buffer);
    buffer := buffer+chunk;
    if prev < 640 <= delivered {
      var pad := streamingInitialReflection(buffer);
      forall i | 0 <= i < |pad| ensures pad[i] == LeadingPad(seen)[i]
      {
        assert buffer == seen;
      }
      assert pad == LeadingPad(seen);
      buffer := pad + buffer;
    }
    assert buffer == PendingSamples(seen, emitted);
    if delivered >= 640 {
      LiveCountIsMonotonic(delivered, |input|);
      FrameCount(|input|);
      BufferLength(seen, emitted);
      var drained := streamingDrain(buffer, 9223372036854775807);
      if 0 < |drained.frames| {
        var i: nat := |drained.frames|-1;
        var last := drained.frames[i];
        assert 320*i+640 <= |buffer|;
        assert last == buffer[320*i..320*i+640];
      }
      FullDrainCount(seen, emitted, drained);
      assert seen <= input;
      LiveOutput(seen, input, emitted, frames, drained.frames);
      frames := frames + drained.frames;
      emitted := emitted+|drained.frames|;
      buffer := drained.buffer;
    }
  }
  assert cuts[..|cuts|] == cuts;
  assert delivered == |input|;
  assert input[..delivered] == input;
  FrameCount(delivered);
  streamingTargetFrameCount_ensures(delivered);
  var target := streamingTargetFrameCount(delivered);
  assert target == FinishedCount(delivered);
  var limit := target-emitted;
  assert limit == TailCount(delivered);
  var tail := streamingTrailingReflection(recent);
  forall i | 0 <= i < |tail| ensures tail[i] == TrailingPad(recent)[i] {}
  assert tail == TrailingPad(recent);
  buffer := buffer+tail;
  assert buffer == FinishBuffer(input);
  FinishBufferSupportsTarget(input);
  assert |buffer| <= 1279;
  var drained := streamingDrain(buffer, limit);
  if |drained.frames| < limit {
    assert drained.buffer == DropFirst(buffer, 320*|drained.frames|);
    assert 320*limit+320 <= |buffer|;
    assert |drained.buffer| >= 640;
    assert false;
  }
  FinalOutput(input, frames, drained.frames);
  frames := frames+drained.frames;
}
