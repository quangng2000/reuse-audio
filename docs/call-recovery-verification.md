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

The worker calls two verified Swift files. The policy compares the actual `UInt64` call IDs and updates the queue and hop state. The clock helpers reject an input interval exactly when its end exceeds `UInt64.max`, calculate which samples have expired, and bound the dropped sample count before converting to `Int`. The PR #92 study supplied the ordering from outside the proof and modeled the clock separately. The `brownfield-ios` workspace checks these implementations directly. [Call policy](../apple/Sources/ReuseStreaming/RealtimeCallPolicy.swift) · [Clock arithmetic](../apple/Sources/ReuseStreaming/RealtimeCallClock.swift) · [Verifier workspace](../apple/Verification/CallRecovery/lemmaswift.toml)

The handwritten Dafny proof calls the translated Swift operations in the worker’s order, including the clock read after inference. It checks any finite sequence of older packet IDs and then the two new hops. It also proves that a partly expired block returns exactly its unexpired suffix at the correct sample position. The proof models queue appends, dequeues and callback order. Changes to those steps in the Swift class need a corresponding review of the harness. [Worker](../apple/Sources/ReuseStreaming/RealtimeStreamingEnhancer+Processing.swift) · [Handoff theorem](../apple/Verification/CallRecovery/CallRecovery.dfy) · [Publication proof](../apple/Verification/CallRecovery/CompleteHop.dfy) · [Input proof](../apple/Verification/CallRecovery/FreshIngress.dfy)

## Regression checks

The workspace verified the production policy, clock arithmetic and handoff theorems with zero errors and zero Dafny audit findings. All 22 coordinator tests passed, and the complete `ReuseStreaming` target typechecked for the arm64 iOS Simulator.

One native test switches from A to `UInt64.max` during inference with another A hop queued. It submits a late A packet, then checks every sample and the timestamp of the first block returned for B at its deadline. Another test advances playback from zero to `UInt64.max` during inference. The worker drops exactly 320 samples without overflowing `Int`. [Native tests](../apple/Tests/ReuseStreamingTests/RealtimeStreamingCallRecoveryTests.swift)

The proof runner tried seven deliberate faults, including publishing stale output, retaining A’s queue, dropping B’s eligible block, and accepting a wrapped sample position. Each failed a postcondition. [Proof runner](../apple/Verification/CallRecovery/check.sh)

## Reproduce

From this case-study checkout on macOS, use the unmodified verifier from
[LemmaSwift’s brownfield-ios branch at 40046d8](https://github.com/midspiral/LemmaSwift/tree/40046d877f0357615e356dfcc13d4670429c19bc) and the
project's pinned Dafny 4.11.0 / Z3 4.14.1 pair.

```sh
verifier_dir=$(mktemp -d)
git clone https://github.com/midspiral/LemmaSwift.git "$verifier_dir"
git -C "$verifier_dir" checkout --detach 40046d877f0357615e356dfcc13d4670429c19bc
swift build --package-path "$verifier_dir/tools" --product lemmaswift
sh "$verifier_dir/scripts/install-dafny.sh" "$verifier_dir/dafny-tools"
export LEMMASWIFT_DAFNY="$verifier_dir/dafny-tools/bin/dafny"
export LEMMASWIFT="$(swift build --package-path "$verifier_dir/tools" --show-bin-path)/lemmaswift"
bash apple/Verification/CallRecovery/check.sh
bash apple/Verification/CallRecovery/test-coordinator.sh
```
