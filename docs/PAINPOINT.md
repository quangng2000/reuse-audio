# LemmaSwift case study in RE-USE Audio

## Pain points

- **Callback order.** The proof models when Swift calls reset, inference, and the playback clock. Moving a clock read in Swift can leave the Dafny proof passing.
- **Swift library coverage.** We expressed reflection with explicit indexing so LemmaSwift could check the actual sample order. Convolution tile bounds still needed eleven arithmetic hints.
- **Timing.** The proof bounds model work and checks deadline decisions. Metal timing still needs a hardware measurement.

## What went well

- **Streaming.** Arbitrary input chunks produce the same ordered model frames. The session returns exactly the original sample count after flushing.
- **Live calls.** The production code’s deadline and overload decisions are checked. It drops old-call results, preserves source timestamps, and retains at most one 320-sample hop during catch-up.
- **Real inference.** The four-layer Mamba model returned bit-identical output with regular and irregular chunks in the checkpoint-backed run.
