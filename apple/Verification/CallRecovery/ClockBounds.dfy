// The coordinator compares UInt64 timestamps before subtracting and clamps the
// difference to output.count before converting it to a Swift Int.
type CallWord = n: int | 0 <= n <= 0xffffffffffffffff witness 0

function ExpiredPrefix(playback: CallWord, delay: nat): CallWord
{
  if playback > delay then playback - delay else 0
}

function ExpiredSamples(start: CallWord, prefix: CallWord, count: nat): nat
  ensures ExpiredSamples(start, prefix, count) <= count
  ensures prefix <= start ==> ExpiredSamples(start, prefix, count) == 0
  ensures start + count <= prefix ==> ExpiredSamples(start, prefix, count) == count
  ensures ExpiredSamples(start, prefix, count) < count ==>
    start + ExpiredSamples(start, prefix, count) >= prefix
{
  if prefix > start then
    (if count < prefix - start then count else prefix - start)
  else 0
}
