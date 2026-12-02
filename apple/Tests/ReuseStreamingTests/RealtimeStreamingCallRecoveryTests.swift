import XCTest
@testable import ReuseStreaming

extension RealtimeStreamingTests {
    func testInFlightPlaybackJumpToUInt64MaxDiscardsOneCompletedHop() throws {
        let engine = RealtimeTestEngine()
        let stream = try makeStream(engine, delay: 0)
        var clock = position()
        try stream.submit(block(0))
        XCTAssertNil(try stream.processNext { clock })

        try stream.submit(block(320))
        engine.onPush = { clock = self.position(.max) }
        XCTAssertNil(try stream.processNext { clock })
        XCTAssertEqual(engine.pushCount, 2)
        XCTAssertEqual(stream.statistics.processedHops, 2)
        XCTAssertEqual(stream.statistics.discardedOutputSamples, 320)
    }

    func testTwoFreshHopsRecoverAfterInFlightSwitchAcrossSignedBoundary() throws {
        let engine = RealtimeTestEngine()
        let stream = try makeStream(engine, delay: 640)
        let start = UInt64.max - 640
        try switchDuringOldPush(stream, engine: engine, start: start)

        let first = taggedHop(start, generation: .max, sample: 0.75)
        try stream.submit(first)
        try stream.submit(taggedHop(640, generation: UInt64(Int64.max), sample: -1))
        XCTAssertEqual(stream.pendingSampleCount, 320)
        XCTAssertNil(try stream.processNext { self.position(start + 320, generation: .max) })
        XCTAssertEqual(engine.resetCount, 2)
        try stream.submit(taggedHop(start + 320, generation: .max, sample: 0.25))
        let restored = try XCTUnwrap(stream.processNext { self.position(.max, generation: .max) })
        XCTAssertEqual(restored.generation, .max)
        XCTAssertEqual(restored.startSample, start)
        XCTAssertEqual(restored.samples, first.samples.map { $0 * 0.5 })
    }

    private func switchDuringOldPush(_ stream: RealtimeStreamingEnhancer, engine: RealtimeTestEngine,
                                     start: UInt64) throws {
        let old = UInt64(Int64.max)
        // Both timelines are still within the playout delay when the call changes.
        var clock = position(start - 320, generation: old)
        try stream.submit(taggedHop(start - 320, generation: old, sample: -0.75))
        XCTAssertNil(try stream.processNext { clock })
        try stream.submit(taggedHop(start, generation: old, sample: -0.25))
        try stream.submit(taggedHop(start + 320, generation: old, sample: -0.5))
        XCTAssertEqual(stream.pendingSampleCount, 640)
        engine.onPush = { clock = self.position(start, generation: .max) }
        XCTAssertNil(try stream.processNext { clock })
        engine.onPush = nil
        XCTAssertEqual(stream.pendingSampleCount, 0)
        XCTAssertEqual(stream.statistics.discardedOutputSamples, 320)
    }

    private func taggedHop(_ start: UInt64, generation: UInt64, sample: Float) -> RealtimeAudioBlock {
        RealtimeAudioBlock(samples: Array(repeating: sample, count: 320), startSample: start, generation: generation)
    }
}
