// The indexed reference follows the public 640-sample window and 320-sample hop.
function LiveCount(length: nat): nat {
  if length < 640 then 0 else length / 320
}

function FinishedCount(length: nat): nat {
  1 + (length + 319) / 320
}

function TailCount(length: nat): nat
  requires 640 <= length
{
  if length % 320 == 0 then 1 else 2
}

function FrameStart(frame: nat): int { 320 * frame - 320 }

function MirrorIndex(length: nat, index: int): nat
  requires 640 <= length
  requires -320 <= index < length + 639
  ensures MirrorIndex(length, index) < length
{
  if index < 0 then -index
  else if length <= index then length - 2 - (index - length)
  else index
}

lemma FrameCount(length: nat)
  requires 640 <= length
  ensures LiveCount(length) == length / 320
  ensures FinishedCount(length) == LiveCount(length) + TailCount(length)
  ensures 320 <= length - FrameStart(LiveCount(length)) < 640
{
  var r := length % 320;
  var ceil := (length + 319) / 320;
  var floor := length / 320;
  assert length == 320 * floor + r;
  if r == 0 {
    assert 0 <= length + 319 - 320 * floor < 320;
    assert ceil == floor;
  } else {
    assert 0 <= length + 319 - 320 * (floor + 1) < 320;
    assert ceil == floor + 1;
  }
}

lemma LiveCountIsMonotonic(before: nat, after: nat)
  requires before <= after
  ensures LiveCount(before) <= LiveCount(after)
{
  if before >= 640 {
    assert before / 320 <= after / 320;
  }
}

lemma LiveFrameIndex(length: nat, frame: nat, offset: nat)
  requires frame < LiveCount(length) && offset < 640
  ensures 640 <= length
  ensures -320 <= FrameStart(frame) + offset < length
  ensures MirrorIndex(length, FrameStart(frame) + offset) < length
{
  assert frame + 1 <= length / 320;
  assert 320 * (length / 320) <= length;
}

lemma FinishedFrameIndex(length: nat, frame: nat, offset: nat)
  requires 640 <= length && frame < FinishedCount(length) && offset < 640
  ensures -320 <= FrameStart(frame) + offset < length + 639
  ensures MirrorIndex(length, FrameStart(frame) + offset) < length
{
  FrameCount(length);
  var q := length / 320;
  var r := length % 320;
  assert length == 320 * q + r;
  if r == 0 {
    assert frame <= q;
    assert FrameStart(frame) + offset <= length + 319;
  } else {
    assert frame <= q + 1;
    assert FrameStart(frame) + offset <= length + 638;
  }
}
