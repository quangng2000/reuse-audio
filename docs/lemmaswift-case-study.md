# Verifying RE-USE Audio with LemmaSwift

RE-USE Audio’s Apple implementation restores audio with an FP32 model on
MLX and Metal. Real-time RE-USE uses convolutional encoders and decoders with
time-frequency Mamba blocks. The Apple streaming API uses zero model lookahead
and supports exits after layers 3–12. The offline engine uses a separate
30-layer checkpoint. This case study follows three production paths: offline
inference, recorded streams, and live call scheduling.
[NVIDIA Real-time RE-USE model card](https://huggingface.co/nvidia/Real-time_RE-USE#model-architecture)

The main questions are whether chunk boundaries change the input to the model,
whether inference can return stale audio after a delay or a call switch, and
what the 20 ms streaming cadence tells us about hardware performance.

## Offline inference preserves the convolution input

The offline Apple engine limits temporary GPU memory by processing up to 32
time rows at once. A wrong slice bound can skip a kernel tap, and comparing two
inference variants can miss the error if both share the tiler. The proof checks
the production tile planner for every valid 64-bit shape and positive stride.
It then walks the generated planner from the first output to the last and
proves that each output row is visited once, in order, with the same input
window as untiled convolution. The final partial tile is included.

An independent Swift oracle checked 7,715 small geometries and five cases near
`Int.max`. Dafny rejected a final tile that ended one row too early. MLX
supplies the actual tensor dimensions and performs the convolution. For the
proof and its shape assumptions, see `docs/convolution-tile-verification.md`.

## Streaming boundaries preserve model work

A stream can arrive one sample at a time, as one large buffer, or in any
mixture of chunk sizes. Each model frame contains 640 samples and overlaps
the next frame by 320. At 16 kHz that is a 40 ms window and a 20 ms hop.
The framer reflects samples at the start and at end of input.

The proof calls the translated Swift for reflection, recent-sample retention,
and frame extraction. The same input samples produce the same ordered
640-sample frames for every chunk partition, including empty chunks.
An available frame depends only on samples that have already arrived.
Before the first 640 samples arrive the framer emits no model work. On reaching
that threshold it emits its first two frames. Thereafter, each additional
320 samples makes another frame available. A bulk push may submit several
at once.

For an accepted recording of length `N >= 640`, the framer produces
`floor(N / 320)` model frames during pushes and one or two at `finish()`.
The total is exactly `1 + ceil(N / 320)`, independent of chunking. The model
renderer returns zero samples for the first frame and 320 for every later
frame. The session keeps `320 + N % 320` samples from the tail output to
return exactly `N` samples across the whole stream. The partition proof assumes
`N <= Int.max - 640` so all modeled buffers fit in Swift's checked integers.

Equal ordered model inputs imply equal concatenated output for a deterministic
renderer started from the same state. The native GPU run separately checked
the actual checkpoint with hop-sized and irregular input chunks.

## Live inference respects sample-clock deadlines

The optional live worker submits at most one 320-sample input hop per
`processNext` call. The underlying model still performs its two-frame startup
when the second hop arrives. The worker samples the playback clock after
inference and never uses a previous call’s result once it observes the new
call. The recovery theorem shows that queued audio from the old call is
cleared, late old packets cannot reactivate it, and the new call can return its
first block at the original timestamp after a successful reset and two timely,
contiguous hops.

For a completed 320-sample block starting at source sample `s`, let `d`
be the playout delay and `p` the effective playback position after inference.
The worker keeps the greatest accepted playback position for the active call.
The proof checks the production Swift that slices the returned PCM and tags
its first sample.

- At `p <= s + d` the whole block is eligible.
- At `s + d < p < s + d + 320` exactly the unexpired suffix is eligible.
- At `p >= s + d + 320` the worker returns no samples for this block.

If the clock is at `e` when inference starts, the full-block budget is
`s + d - e` samples of playback-clock advance. At 16 kHz, 16 samples
represent one millisecond. A late result can therefore be safe to discard
even when the GPU does useful work. On queue overflow, the worker keeps
exactly the newest 320 submitted samples and preserves their source timestamp.
During deadline recovery it skips that hop if even its last sample has expired.
If the last sample is still eligible, the worker retains the whole hop as
model context and trims expired samples at publication.

These are guarantees at the worker’s decision point. The host clock, the
order of Swift callbacks, physical model reset, and actual playback cross
the proof boundary. The host checks tags and deadlines again when it plays
the block. See `docs/call-recovery-verification.md` for the handoff premises.

## What inference time means here

The 20 ms hop is the steady-state input cadence. The 40 ms startup window,
per-frame GPU time, and host playout delay describe different parts of the
timeline. With a sustained average above 20 ms per frame, a serial worker
accumulates unprocessed work on a continuously fed stream.
A buffer can absorb a finite stall. The proof establishes the amount of
model work and the deadline and discard policy for a given playback clock.
A worst-case wall-clock guarantee would also require a bound on GPU
execution and host scheduling.

### Checkpoint-backed results

We ran the shipping Apple library in Release on an M4 Pro Mac with 20 GPU
cores, macOS 15.7.3, Xcode 16.4, and MLX Swift 0.29.1. Each run processed the
same 96,053-sample synthetic input at 16 kHz, in 320-sample pushes followed
by `finish()`. Each configuration ran twice, in forward and reverse order.
Each trial made 302 renderer calls, as the frame count predicts. Per-frame
timing spans analysis, model, synthesis, and GPU completion. The real-time
factor is the total push and finish wall time divided by audio duration.
Both measures exclude model loading, warm-up, and file I/O.

- **Four layers, standard optimized.** 3.80 ms median, 4.55 ms p95, 0.198 real-time factor.
- **Four layers, optimizations disabled.** 5.23 ms median, 6.76 ms p95, 0.277 real-time factor.
- **Eight layers, standard optimized.** 4.38 ms median, 5.27 ms p95, 0.229 real-time factor.
- **Eight layers, specialized Metal.** 4.39 ms median, 5.26 ms p95, 0.230 real-time factor.

No measured frame exceeded 20 ms in these short, unpaced replays. Both
eight-layer configurations took about 5.3 ms at p95 on this Mac.
The four-layer default produced 96,053 finite samples, bit-identical when
replayed with the repeating chunk sizes 197, 1, 641, 37, and 997.
In a checkpoint-backed live handoff with a scripted playback clock, the
worker dropped all 320 old-call output samples. The first block returned
for the new call matched a fresh model’s output bit for bit.
The 30-layer offline engine separately returned 64,000 finite samples for
a four-second synthetic input in 2.60 seconds of GPU-backed processing.
The streaming input and model hashes, per-configuration maximums, and
wall-time results are in `docs/benchmarks/lemmaswift-reuse-timing.json`.

## What changed in the verification

The case study moved framing, output clipping, and live catch-up decisions
into Swift functions called by the library and by the prover. An
overflow-safe frame-count formula replaces `(N + 319) / 320`, whose addition
can overflow near `Int.max`. The tools rejected twelve intentional defects,
including duplicating the reflected endpoint, trimming one valid sample
from the flush, publishing an old call’s result, and skipping a hop whose
last sample is still eligible. All five Dafny audits reported zero findings.

The framing proof models the mutable Swift wrapper’s sequence of operations.
The call and deadline theorems similarly model the coordinator’s callback
order. The 24 native coordinator tests exercise call changes during inference,
overload, source timestamps near `UInt64.max`, and simulated GPU stalls.
The 24 selected Xcode tests passed, covering frame boundaries, session
lifecycle, large input, model parity across exits 3–12, and a real
checkpoint-backed call switch. Both Apple library targets also typechecked
for the arm64 iOS Simulator.

## Reproduce

The proof uses the unmodified LemmaSwift `brownfield-ios` commit
`40046d877f0357615e356dfcc13d4670429c19bc` with Dafny 4.11.0 and Z3 4.14.1.
The LemmaSwift checkout requires GitHub access to its repository. Run the
commands from the root of the RE-USE Audio checkout on macOS.

```sh
verifier_dir=$(mktemp -d)
git clone https://github.com/midspiral/LemmaSwift.git "$verifier_dir"
git -C "$verifier_dir" checkout --detach 40046d877f0357615e356dfcc13d4670429c19bc
swift build --package-path "$verifier_dir/tools" --product lemmaswift
sh "$verifier_dir/scripts/install-dafny.sh" "$verifier_dir/dafny-tools"
export LEMMASWIFT_DAFNY="$verifier_dir/dafny-tools/bin/dafny"
export LEMMASWIFT="$(swift build --package-path "$verifier_dir/tools" --show-bin-path)/lemmaswift"
bash apple/Verification/check.sh
```

Run `bash apple/Verification/CallRecovery/test-coordinator.sh` to exercise
the coordinator with the injected renderer using Swift alone.

Run the GPU replay separately with Xcode and Apple silicon. It uses a
synthetic PCM signal and the repository’s SHA-pinned streaming model.

```sh
bash apple/Verification/Timing/run.sh
```

Set `REUSE_STREAMING_CHECKPOINT` to reuse a downloaded copy of the pinned
checkpoint. The runner prints the run directory and writes per-frame
measurements to `timing.json`.

To rerun the call-switch test with the actual checkpoint, set `checkpoint_path`
to the downloaded model and run this Xcode test.

```sh
TEST_RUNNER_REUSE_STREAMING_CHECKPOINT="$checkpoint_path" \
  xcodebuild test -scheme ReuseApple-Package -configuration Release \
  -destination 'platform=macOS,arch=arm64' ENABLE_TESTABILITY=YES CODE_SIGNING_ALLOWED=NO \
  -only-testing:ReuseStreamingTests/StreamingRealtimeCheckpointTests
```

The proof and measurements apply to the Apple implementation. Android,
browser, numerical FP32 correctness for all inputs, and end-to-end call
latency require separate evidence. The short summary of the verification
experience is in `docs/PAINPOINT.md`.
