include "FrameMath.dfy"

// Connect the rolling-buffer representation to that independent reference.
function LeadingPad<T>(input: seq<T>): seq<T>
  requires 640 <= |input|
{
  seq(320, i requires 0 <= i < 320 => input[320-i])
}

function TailStart(length: nat): nat {
  if length <= 641 then 0 else length - 641
}

function RecentSamples<T>(input: seq<T>): seq<T> {
  input[TailStart(|input|)..]
}

function TrailingPad<T>(recent: seq<T>): seq<T> {
  seq(if |recent| == 0 then 0 else |recent|-1,
    i requires 0 <= i < |recent|-1 => recent[|recent|-2-i])
}

function LeftPadded<T>(input: seq<T>): seq<T>
  requires 640 <= |input|
{
  LeadingPad(input) + input
}

function PendingSamples<T>(input: seq<T>, frames: nat): seq<T>
  requires frames <= LiveCount(|input|)
{
  if |input| < 640 then input else LeftPadded(input)[320*frames..]
}

lemma RecentPreservedOnAppend<T>(prior: seq<T>, chunk: seq<T>)
  ensures RecentSamples(RecentSamples(prior) + chunk) == RecentSamples(prior + chunk)
{
  var cut := TailStart(|prior|);
  var joined := prior + chunk;
  assert (prior[cut..] + chunk) == joined[cut..];
  var cutAll := TailStart(|joined|);
  var cutRest := TailStart(|joined|-cut);
  assert cutAll == cut + cutRest;
  assert joined[cut..][cutRest..] == joined[cutAll..];
}

lemma PushBufferMatchesReference<T>(input: seq<T>, chunk: seq<T>, emitted: nat, before: seq<T>)
  requires emitted == LiveCount(|input|)
  requires before == PendingSamples(input, emitted)
  ensures emitted <= LiveCount(|input|+|chunk|)
  ensures PendingSamples(input+chunk, emitted)
    == (if |input| < 640 <= |input| + |chunk|
        then LeadingPad(before+chunk) + before+chunk else before+chunk)
{
  LiveCountIsMonotonic(|input|, |input|+|chunk|);
  if |input| >= 640 {
    assert LeadingPad(input) == LeadingPad(input + chunk) by {
      forall i | 0 <= i < 320
        ensures LeadingPad(input)[i] == LeadingPad(input+chunk)[i]
      {
        assert (input+chunk)[320-i] == input[320-i];
      }
    }
    var first := LeftPadded(input);
    var joined := LeftPadded(input+chunk);
    assert joined == first+chunk;
    assert first[320*emitted..] + chunk == joined[320*emitted..];
  }
}

lemma BufferLength<T>(input: seq<T>, emitted: nat)
  requires |input| >= 640 && emitted <= LiveCount(|input|)
  ensures |PendingSamples(input, emitted)| == |input| + 320 - 320*emitted
  ensures |PendingSamples(input, emitted)| / 320 - 1 == LiveCount(|input|) - emitted
{
  var q := |input| / 320;
  var r := |input| % 320;
  assert |input| == 320*q+r;
  assert |PendingSamples(input, emitted)| == 320*(q + 1 - emitted)+r;
}

lemma DropLiveFrames<T>(input: seq<T>, emitted: nat, frames: nat)
  requires |input| >= 640
  requires emitted <= emitted + frames <= LiveCount(|input|)
  ensures PendingSamples(input, emitted)[320*frames..] == PendingSamples(input, emitted+frames)
{
  assert LeftPadded(input)[320*emitted..][320*frames..] == LeftPadded(input)[320*(emitted+frames)..];
}
