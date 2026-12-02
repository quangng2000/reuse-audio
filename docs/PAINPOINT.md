# Pain points verifying RE-USE Audio with LemmaSwift PR #92

Source links are relative to `docs/` on the `codex/lemmaswift-pr92-case-study`
branch of `reuse-audio`.

## Live call recovery

**What we proved.** Suppose inference starts on call A and finishes after the
serial worker observes a newer call B. The worker discards A’s result even if
it could still meet the playback deadline. It clears A’s queued samples and
their source position. Any finite sequence of late packets carrying older
call IDs leaves B active.

Discarding everything would satisfy that safety property. For recovery, we
considered two contiguous, timely 320-sample blocks from B, with the clock
staying on B and both model pushes succeeding with their expected output
lengths. We proved the worker resets the model before the first push. The first
push primes it. The second returns all 320 rendered samples for B’s first
block, tagged with B’s ID and the first block’s original source position.
[Handoff theorem and assumptions](call-recovery-verification.md)

**Unsigned IDs and clocks.** Swift uses `UInt64` for both call IDs and sample
positions. PR #92 can translate equality on a generic ID, but its checked
integer model covers signed `Int`. Converting IDs above `Int.max` to signed
bit patterns would reverse their ordering across that boundary. We kept the
unsigned comparison in Swift and passed its result into the verified policy.
Dafny modeled the full unsigned range for the clock calculation. A native test
switches from call `Int64.max` to call `UInt64.max` while A’s audio is still
timely, so expiration cannot hide an ordering bug.
[Swift policy](../apple/Sources/ReuseStreaming/RealtimeCallPolicy.swift) ·
[Boundary test](../apple/Tests/ReuseStreamingTests/RealtimeStreamingCallRecoveryTests.swift)

**A guarantee across callbacks.** A postcondition on “discard this block”
cannot say what the worker returns two pushes later. The coordinator is a
class that invokes a renderer and reads a playback clock that can change
during inference. We moved the queue and call-state decisions into Swift
value types and functions that PR #92 can translate. A handwritten Dafny
harness then calls those operations in the worker’s order, including the
clock read after inference. Changes to callback order or queue handling
require reviewing the harness alongside the Swift caller. The guarantee ends
when the coordinator returns the block. The host rechecks the clock at
playback, and the model’s internal reset behavior is an assumption.
[Worker](../apple/Sources/ReuseStreaming/RealtimeStreamingEnhancer+Processing.swift) ·
[Recovery proof](../apple/Verification/CallRecovery/CallRecovery.dfy)

Dafny reported zero errors and zero audit findings. The proof rejected all
three deliberate changes that we tried. One published A’s result, one retained
A’s queue, and one dropped B’s healthy output. All 21 native coordinator tests passed.
[Reproduction commands](call-recovery-verification.md#reproduce)

## Offline convolution

We wanted to know whether splitting a convolution into 32-row tiles could skip
an input row at a tile boundary. Both offline inference paths share the same
tiler, so a comparison between them could pass even if both used the wrong
slice. In a temporary copy, we shortened each slice by one row. Two proof
obligations failed, and an independent Swift check caught the missing row.
[Case study and reproduction commands](convolution-tile-verification.md)

### A few lines of Swift needed eleven arithmetic hints

The output count is `(inputRows - receptive) / stride + 1`, where `receptive`
is the input width needed for one output along the time axis. For any positive
stride we needed to prove that the last output fits, the next one would run
past the input, and Swift can compute the count and slice endpoints without
overflow. Early proof attempts timed out. The two planner methods now carry
eleven `//@ assert` hints, including the quotient–remainder identity and the
fact that multiplying by a positive stride preserves order. Dafny checks each
hint. [Annotated planner](../apple/Sources/ReuseAudio/ConvolutionTile.swift)

One distinction matters at `Int.max`. With `inputRows = Int.max`, width 1,
and stride 1, the last valid slice ends exactly at `Int.max`. The *next*
hypothetical slice would end at `Int.max + 1`. That value belongs in the
mathematical contract. Computing it in executable Swift would itself overflow.
A worked example of this pattern in LemmaSwift’s proof guide would give the
next library author a starting point.

### The proof starts after MLX supplies the shape

The original method mixed integer arithmetic, an `MLXArray` subscript, and a
`conv2d` call. We extracted the integer planner and made the shipping loop
use its returned bounds directly. Its proof requires a positive stride and
a kernel width that fits the padded input. The MLX caller still supplies those
values and computes the effective width from kernel size and dilation. A change
to that calculation needs a separate check. [Production call site](../apple/Sources/ReuseAudio/ModelConvolution.swift)

### Covering every output row depends on one cursor update

A correct tile says nothing by itself about which tile the caller requests
next. We proved that starting at zero and advancing to `tile.outputEnd` visits
each output row exactly once and terminates. The Dafny harness calls the
translated production planner and spells out the cursor update separately
from the Swift loop. Changing only the Swift loop could therefore leave that
proof green. Keep the two cursor updates together in review. The resulting
guarantee covers time-axis indexing for one convolution. FP32 accumulation,
GPU execution, and audio quality remain outside its scope.
[Traversal harness](../apple/Verification/ConvolutionTiles/Partition.dfy)
