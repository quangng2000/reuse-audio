import XCTest
@testable import ReuseStreaming

extension RealtimeStreamingTests {
    func testOverflowRetainsNewestHopAcrossSubmissionBoundary() throws {
        let engine = RealtimeTestEngine()
        let stream = try makeStream(engine, delay: 0, capacity: 400)
        let end = UInt64.max - 320
        let start = end - 430
        try stream.submit(block(start, count: 300))
        try stream.submit(block(start + 300, count: 130))

        XCTAssertEqual(stream.pendingSampleCount, 320)
        XCTAssertEqual(stream.statistics.discardedInputSamples, 110)
        XCTAssertEqual(stream.statistics.overflowResets, 1)
        let retainedStart = end - 320
        XCTAssertNil(try stream.processNext { self.position(retainedStart) })
        XCTAssertEqual(engine.previous, block(retainedStart).samples)

        try stream.submit(block(end))
        let output = try XCTUnwrap(stream.processNext { self.position(retainedStart) })
        XCTAssertEqual(output.startSample, retainedStart)
        XCTAssertEqual(output.samples, block(retainedStart).samples.map { $0 * 0.5 })
    }

    func testDeadlineRecoveryKeepsHopExactlyWhileItsFinalSampleIsTimely() throws {
        let end = UInt64.max
        for timelySamples: UInt64 in [1, 0] {
            let engine = RealtimeTestEngine()
            let stream = try makeStream(engine, delay: 0, capacity: 640)
            try stream.submit(block(end - 640, count: 640))

            let playback = end - timelySamples
            XCTAssertNil(try stream.processNext { self.position(playback) })
            XCTAssertEqual(stream.pendingSampleCount, 0)
            XCTAssertEqual(stream.statistics.deadlineResets, 1)
            if timelySamples == 1 {
                XCTAssertEqual(engine.pushCount, 1)
                XCTAssertEqual(engine.previous, block(end - 320).samples)
                XCTAssertEqual(stream.statistics.discardedInputSamples, 320)
            } else {
                XCTAssertEqual(engine.pushCount, 0)
                XCTAssertEqual(stream.statistics.discardedInputSamples, 640)
            }
        }
    }
}
