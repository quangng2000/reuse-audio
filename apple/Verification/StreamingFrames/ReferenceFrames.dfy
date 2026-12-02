include "FrameMath.dfy"

// This is the compact physical-input view: left reflection excludes the
// first sample and the EOF reflection starts at the penultimate sample.
function ReflectedSample<T>(input: seq<T>, raw: int): T
  requires 640 <= |input|
  requires -320 <= raw < |input| + 639
{
  input[MirrorIndex(|input|, raw)]
}

function LiveFrame<T>(input: seq<T>, frame: nat): seq<T>
  requires frame < LiveCount(|input|)
{
  seq(640, i requires 0 <= i < 640 =>
    (LiveFrameIndex(|input|, frame, i); ReflectedSample(input, FrameStart(frame) + i)))
}

function FinalFrame<T>(input: seq<T>, frame: nat): seq<T>
  requires 640 <= |input| && frame < FinishedCount(|input|)
{
  seq(640, i requires 0 <= i < 640 =>
    (FinishedFrameIndex(|input|, frame, i); ReflectedSample(input, FrameStart(frame) + i)))
}

lemma FrameCannotDependOnFutureInput<T>(prefix: seq<T>, input: seq<T>, frame: nat)
  requires 640 <= |input|
  requires prefix <= input
  requires frame < LiveCount(|prefix|)
  ensures frame < FinishedCount(|input|)
  ensures LiveFrame(prefix, frame) == FinalFrame(input, frame)
{
  LiveCountIsMonotonic(|prefix|, |input|);
  FrameCount(|input|);
  forall i | 0 <= i < 640
    ensures LiveFrame(prefix, frame)[i] == FinalFrame(input, frame)[i]
  {
    LiveFrameIndex(|prefix|, frame, i);
    var raw := FrameStart(frame) + i;
    assert raw < |prefix| <= |input|;
    var sample := MirrorIndex(|prefix|, raw);
    assert sample == MirrorIndex(|input|, raw);
    assert prefix[sample] == input[sample];
  }
}

function ExpectedFrames<T>(input: seq<T>): seq<seq<T>>
  requires 640 <= |input|
{
  seq(FinishedCount(|input|), i requires 0 <= i < FinishedCount(|input|) => FinalFrame(input, i))
}

function SamplesThrough(cuts: seq<nat>): nat
  decreases |cuts|
{
  if |cuts| == 0 then 0 else SamplesThrough(cuts[..|cuts|-1]) + cuts[|cuts|-1]
}

lemma NextChunk(cuts: seq<nat>, next: nat)
  requires next < |cuts|
  ensures SamplesThrough(cuts[..next+1]) == SamplesThrough(cuts[..next]) + cuts[next]
{
  assert cuts[..next+1][..next] == cuts[..next];
}

lemma PrefixLengthBound(cuts: seq<nat>, i: nat)
  requires i <= |cuts|
  ensures SamplesThrough(cuts[..i]) <= SamplesThrough(cuts)
  decreases |cuts|-i
{
  if i < |cuts| {
    NextChunk(cuts, i);
    PrefixLengthBound(cuts, i+1);
  } else {
    assert cuts[..i] == cuts;
  }
}
