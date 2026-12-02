# LemmaSwift pain points in RE-USE Audio

## Call recovery

**Proved.** When the worker sees call B while finishing A’s inference, it discards A’s result and queued audio. Late A packets cannot reactivate A. After a successful reset and two timely, contiguous 320-sample inputs from B, the worker returns B’s first rendered block with its original timestamp. [Swift worker](https://github.com/quangng2000/reuse-audio/blob/1dafc11fc057d0453300a5d8863ec558e1d6387b/apple/Sources/ReuseStreaming/RealtimeStreamingEnhancer%2BProcessing.swift#L9-L64)

**Pain point.** `brownfield-ios` checks the Swift `UInt64` call-ID comparisons and sample-clock arithmetic directly. We still mirror callback order in Dafny. Moving a clock read in Swift can leave the proof green. Recovery also assumes the renderer returns the expected sample counts. [LemmaSwift’s brownfield design](https://github.com/midspiral/LemmaSwift/blob/40046d877f0357615e356dfcc13d4670429c19bc/Docs/DESIGN_BROWNFIELD_IOS.md)

## Convolution tiling

**Proved.** Every output row is visited once and reads the same input rows as untiled convolution, including the final partial tile. [Swift tiling loop](https://github.com/quangng2000/reuse-audio/blob/1dafc11fc057d0453300a5d8863ec558e1d6387b/apple/Sources/ReuseAudio/ModelConvolution.swift#L38-L51)

**Pain point.** Two short Swift methods needed eleven arithmetic hints to prove slice bounds for arbitrary positive strides. The proof covers row indexing. GPU output values remain unverified.
