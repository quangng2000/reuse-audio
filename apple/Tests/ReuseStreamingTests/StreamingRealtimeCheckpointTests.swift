import ReuseStreaming
import XCTest

final class StreamingRealtimeCheckpointTests: XCTestCase {
    func testNewCallMatchesFreshCheckpointAfterOldInferenceCompletes() throws {
        let checkpoint = try StreamingMetalTestSupport.checkpoint()
        let configuration = try RealtimeStreamingConfiguration(playoutDelaySamples: 640)
        let oldGeneration = UInt64(Int64.max)
        let newGeneration = UInt64.max
        let newStart: UInt64 = 1_000

        let oldModel = try StreamingEnhancer(modelURL: checkpoint)
        try oldModel.warmUp()
        let stream = RealtimeStreamingEnhancer(enhancer: oldModel, configuration: configuration)
        try stream.submit(hop(0, generation: oldGeneration, offset: 0))
        XCTAssertNil(try stream.processNext { self.clock(0, generation: oldGeneration) })
        try stream.submit(hop(320, generation: oldGeneration, offset: 320))
        try stream.submit(hop(640, generation: oldGeneration, offset: 640))
        XCTAssertEqual(stream.pendingSampleCount, 640)

        // Observe A before the real GPU push and B at the post-inference clock read.
        var reads = 0
        XCTAssertNil(try stream.processNext {
            reads += 1
            return self.clock(0, generation: reads == 1 ? oldGeneration : newGeneration)
        })
        XCTAssertEqual(reads, 2)
        XCTAssertEqual(stream.pendingSampleCount, 0)
        XCTAssertEqual(stream.statistics.discardedOutputSamples, 320)
        try stream.submit(hop(960, generation: oldGeneration, offset: 960))
        XCTAssertEqual(stream.pendingSampleCount, 0)

        let actual = try firstBlock(from: stream, start: newStart, generation: newGeneration)
        XCTAssertEqual(actual.generation, newGeneration)
        XCTAssertEqual(actual.startSample, newStart)
        XCTAssertEqual(actual.samples.count, 320)
        XCTAssertTrue(actual.samples.allSatisfy(\.isFinite))
        XCTAssertEqual(stream.statistics.generationResets, 1)
        XCTAssertEqual(stream.statistics.modelResets, 2)

        let freshModel = try StreamingEnhancer(modelURL: checkpoint)
        try freshModel.warmUp()
        let fresh = RealtimeStreamingEnhancer(enhancer: freshModel, configuration: configuration)
        let expected = try firstBlock(from: fresh, start: newStart, generation: newGeneration)
        StreamingMetalTestSupport.assertExact(actual.samples, expected.samples)
    }

    private func firstBlock(from stream: RealtimeStreamingEnhancer, start: UInt64,
                            generation: UInt64) throws -> RealtimeAudioBlock {
        try stream.submit(hop(start, generation: generation, offset: 1201))
        XCTAssertNil(try stream.processNext { self.clock(start + 320, generation: generation) })
        try stream.submit(hop(start + 320, generation: generation, offset: 1521))
        return try XCTUnwrap(stream.processNext { self.clock(start + 640, generation: generation) })
    }

    private func hop(_ start: UInt64, generation: UInt64, offset: Int) -> RealtimeAudioBlock {
        RealtimeAudioBlock(samples: StreamingMetalTestSupport.signal(320, offset: offset),
                           startSample: start, generation: generation)
    }

    private func clock(_ next: UInt64, generation: UInt64) -> RealtimePlaybackPosition {
        RealtimePlaybackPosition(nextSample: next, generation: generation)
    }
}
