include "ConvolutionTile.dfy"

// This proof harness follows the cursor update in the Swift inference loop.
// Swift supplies the checked output count and each tile's half-open end.
method CheckOutputPartition(inputRows: SwiftInt, receptive: SwiftInt, stride: SwiftInt, target: int)
    returns (count: SwiftInt, visits: nat)
  requires 1 <= receptive <= inputRows && 1 <= stride
  ensures visits == (if 0 <= target < count then 1 else 0)
{
  count := ConvolutionTile_outputCount(inputRows, receptive, stride);
  var start: SwiftInt := 0;
  visits := 0;
  while start < count
    invariant 0 <= start <= count
    invariant visits == (if 0 <= target < start then 1 else 0)
    decreases count - start
  {
    var tile := ConvolutionTile_next(start, count, inputRows, receptive, stride);
    if start <= target < tile.outputEnd {
      visits := visits + 1;
    }
    start := tile.outputEnd;
  }
}
