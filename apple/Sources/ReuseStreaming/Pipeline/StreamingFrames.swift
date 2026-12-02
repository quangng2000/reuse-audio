// NVIDIA Real-time RE-USE adaptation; NVIDIA One-Way Noncommercial License (NSCLv1).
// Copyright (c) 2025 NVIDIA CORPORATION. All rights reserved.
// See LICENSE in this module. Noncommercial research and education only.

/// Bounded input buffer. Frames become available only after their samples arrive.
/// Reflection at the beginning waits for 40 ms; end reflection occurs only at EOF.
struct StreamingFrames {
    private var buffer = [Float]()
    private var recent = [Float]()
    private var initialized = false
    private var total = 0
    private var emitted = 0

    mutating func push(_ samples: [Float]) -> [[Float]] {
        total += samples.count
        recent = streamingKeepRecent(recent, samples)
        buffer += samples
        if !initialized && buffer.count >= 640 {
            buffer = streamingInitialReflection(buffer) + buffer
            initialized = true
        }
        return initialized ? drain() : []
    }

    mutating func finish() -> [[Float]] {
        let target = streamingTargetFrameCount(total)
        buffer += streamingTrailingReflection(recent)
        return drain(limit: target - emitted)
    }

    private mutating func drain(limit: Int = Int.max) -> [[Float]] {
        let drain = streamingDrain(buffer, limit: limit)
        buffer = drain.buffer
        emitted += drain.frames.count
        return drain.frames
    }
}
