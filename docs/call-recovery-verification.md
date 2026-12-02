# Discarding old-call audio and recovering on a new call

An inference can finish after the host has switched calls. Suppose call A has
a 320-sample block ready when the worker reads the playback clock and sees
call B. Returning that block would make the host responsible for catching
audio from the previous call. Dropping every subsequent block would leave
the user on B without enhanced audio.

This case study covers the Apple `RealtimeStreamingEnhancer` on its documented
single, nonreentrant worker. A *generation* is the host's monotonically
increasing call ID. Each input hop contains 320 samples at 16 kHz (20 ms).
[Host and worker contract](realtime-streaming.md)

## A concrete handoff

1. A's first hop primes the model. Its second hop starts producing A's first
   block. While that inference runs, the host switches to B.
2. At completion the worker reads the playback clock again. Seeing B, it
   discards A's output, empties any queued A samples and clears their source
   position. Late input with A's ID cannot switch the worker back.
3. B supplies two consecutive hops. The worker resets the model before B's
   first push. That push primes the model. The second push returns the block
   for B's first hop, tagged with B's generation and the first hop's original
   source position, if the entire block is still eligible for playback.

## What recovery requires

The clock stays on B throughout its two hops. The caller supplies valid finite
audio and processes both hops in order, without a gap, queue overflow, further
reset or inference error. A successful model reset and push produce zero
samples for the first hop and 320 finite samples for the second. The source
intervals fit in the 64-bit unsigned clock. The first block is still timely
when the worker makes its final publication decision.

The host checks the generation and deadline again when it plays a returned
block. That clock can advance after the worker returns. The numerical contents
of the neural model's caches, GPU execution time and end-to-end playback are
outside the formal guarantee.

## How the proof connects to Swift

The shipping coordinator calls the verified Swift policy at submission, reset
and inference completion. PR #92 translates its call-ID equality checks, queue
clearing, delayed-output state and discard count. Call IDs and source positions
retain their native `UInt64` representation. The Swift adapter supplies the
result of unsigned ordering and converts an expired sample count to `Int`
only after clamping it to the output length. [Production policy](../apple/Sources/ReuseStreaming/RealtimeCallPolicy.swift)
· [Inference completion](../apple/Sources/ReuseStreaming/RealtimeStreamingEnhancer+Processing.swift)

The Dafny harness composes the generated operations in the worker's event
order. It models the native clock arithmetic over the full unsigned 64-bit
range and treats renderer output as an arbitrary sequence. On B's second
successful push the returned block contains that entire sequence, carries B's
ID, and starts at B's first source position. It also checks any finite
sequence of older packet IDs after the switch. A small handwritten part models
the caller appending and removing each fresh hop. The scheduling of callbacks,
Swift array slicing in the caller and the physical model reset are integration
boundaries. [Handoff theorem](../apple/Verification/CallRecovery/CallRecovery.dfy)
· [Publication proof](../apple/Verification/CallRecovery/CompleteHop.dfy)
· [Fresh input and source positions](../apple/Verification/CallRecovery/FreshIngress.dfy)
· [Clock arithmetic](../apple/Verification/CallRecovery/ClockBounds.dfy)

## Regression checks

The pinned tools verified the shipping Swift policy and the handoff theorems
with zero errors. Their joint Dafny audit reported zero findings. All 21 native
coordinator tests passed, and the complete `ReuseStreaming` target typechecked
for the arm64 iOS Simulator with the pinned MLX dependency.

The native XCTest switches calls during inference with a third A hop still in
the queue. A and B use distinct audio values and overlapping source positions,
so timestamps alone cannot distinguish the calls. The test checks that A's
completed and queued hops are discarded, submits another late A packet, then
compares every returned B sample with the deterministic renderer's expected
output. B uses generation `UInt64.max`, and its result is still timely exactly
at the deadline boundary. [Native handoff test](../apple/Tests/ReuseStreamingTests/RealtimeStreamingCallRecoveryTests.swift)

The formal runner also tests three temporary changes to the production policy.
They allow a stale block to be returned, discard a fully eligible new-call
block, or keep old samples in the queue. Each must fail a postcondition.
[Proof runner](../apple/Verification/CallRecovery/check.sh)

## Reproduce

From this case-study checkout on macOS, use the unmodified verifier from
[LemmaSwift PR #92](https://github.com/midspiral/LemmaSwift/pull/92) and the
project's pinned Dafny 4.11.0 / Z3 4.14.1 pair.

```sh
verifier_dir=$(mktemp -d)
git clone https://github.com/midspiral/LemmaSwift.git "$verifier_dir"
git -C "$verifier_dir" checkout --detach 62cc47f7a9f3481abe405fed8fcdc2bc3e801924
swift build --package-path "$verifier_dir/tools" --product lemmaswift
sh "$verifier_dir/scripts/install-dafny.sh" "$verifier_dir/dafny-tools"
export LEMMASWIFT_DAFNY="$verifier_dir/dafny-tools/bin/dafny"
export LEMMASWIFT="$(swift build --package-path "$verifier_dir/tools" --show-bin-path)/lemmaswift"
bash apple/Verification/CallRecovery/check.sh
bash apple/Verification/CallRecovery/test-coordinator.sh
```
