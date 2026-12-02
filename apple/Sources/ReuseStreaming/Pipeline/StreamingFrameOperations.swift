// NVIDIA Real-time RE-USE adaptation; NVIDIA One-Way Noncommercial License (NSCLv1).
// Copyright (c) 2025 NVIDIA CORPORATION. All rights reserved.
// See LICENSE in this module. Noncommercial research and education only.

// The startup prefix reflects the first 320 samples after index zero.
//@ verify
//@ requires samples.count >= 640
//@ ensures \result.count == 320
//@ ensures forall(i: nat, i < 320 ==> \result[i] == samples[320 - i])
func streamingInitialReflection<T: Equatable>(_ samples: [T]) -> [T] {
    var result: [T] = []
    var index = 0
    //@ invariant 0 <= index && index <= 320
    //@ invariant result.count == index
    //@ invariant forall(i: nat, i < index ==> result[i] == samples[320 - i])
    //@ decreases 320 - index
    while index < 320 {
        result.append(samples[320 - index])
        index += 1
    }
    return result
}

// Skip the endpoint itself when reflecting the retained suffix at EOF.
//@ verify
//@ requires recent.count <= 641
//@ ensures \result.count == (recent.count == 0 ? 0 : recent.count - 1)
//@ ensures forall(i: nat, i < \result.count ==> \result[i] == recent[recent.count - 2 - i])
func streamingTrailingReflection<T: Equatable>(_ recent: [T]) -> [T] {
    guard !recent.isEmpty else { return [] }
    let count = recent.count - 1
    var result: [T] = []
    var index = 0
    //@ invariant 0 <= index && index <= count
    //@ invariant result.count == index
    //@ invariant forall(i: nat, i < index ==> result[i] == recent[recent.count - 2 - i])
    //@ decreases count - index
    while index < count {
        result.append(recent[count - 1 - index])
        index += 1
    }
    return result
}

// Round up without adding to the unrounded sample count near Int.max.
//@ verify
//@ pure
//@ requires total >= 0
//@ ensures \result == 1 + (total + 319) / 320
func streamingTargetFrameCount(_ total: Int) -> Int {
    1 + total / 320 + (total % 320 == 0 ? 0 : 1)
}

//@ verify
//@ requires recent.count <= 641
//@ requires recent.count + samples.count <= Int.max
//@ ensures \result.count == min(recent.count + samples.count, 641)
//@ ensures \result == Array((recent + samples).suffix(641))
func streamingKeepRecent<T: Equatable>(_ recent: [T], _ samples: [T]) -> [T] {
    Array((recent + samples).suffix(641))
}

struct StreamingFrameDrain<T> {
    let frames: [[T]]
    let buffer: [T]
}

// Advance by a hop for each 640-sample frame. Remove the consumed prefix
// once so forming multiple frames does not shift the buffer repeatedly.
//@ verify
//@ requires limit >= 0
//@ ensures \result.frames.count <= limit
//@ ensures \result.frames.count * 320 <= buffer.count
//@ ensures \result.buffer == Array(buffer.dropFirst(\result.frames.count * 320))
//@ ensures \result.frames.count == limit || \result.buffer.count < 640
//@ ensures forall(i: nat, i < \result.frames.count ==> i * 320 + 640 <= buffer.count)
//@ ensures forall(i: nat, i < \result.frames.count ==> \result.frames[i] == Array(buffer[(i * 320)..<(i * 320 + 640)]))
func streamingDrain<T: Equatable>(_ buffer: [T], limit: Int) -> StreamingFrameDrain<T> {
    var frames: [[T]] = []
    var cursor = 0
    //@ invariant 0 <= cursor && cursor <= buffer.count
    //@ invariant cursor == frames.count * 320
    //@ invariant frames.count <= limit
    //@ invariant forall(i: nat, i < frames.count ==> i * 320 + 640 <= buffer.count)
    //@ invariant forall(i: nat, i < frames.count ==> frames[i] == Array(buffer[(i * 320)..<(i * 320 + 640)]))
    //@ decreases buffer.count - cursor
    while buffer.count - cursor >= 640 && frames.count < limit {
        frames.append(Array(buffer[cursor..<(cursor + 640)]))
        cursor += 320
    }
    return StreamingFrameDrain(frames: frames, buffer: Array(buffer.dropFirst(cursor)))
}
