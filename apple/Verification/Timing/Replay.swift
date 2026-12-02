import Foundation
import ReuseStreaming

struct TimingError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct Replay {
    private(set) var samples: [Float] = []
    private(set) var frameMilliseconds: [Double] = []
    private(set) var wallSeconds: Double = 0

    private mutating func append(_ output: [Float], from engine: StreamingEnhancer) {
        samples += output
        frameMilliseconds += engine.lastFrameMilliseconds
    }

    static func run(_ source: [Float], engine: StreamingEnhancer, chunkSizes: [Int]) throws -> Replay {
        var result = Replay()
        result.samples.reserveCapacity(source.count)
        let hop = StreamingEnhancer.hopSamples
        let expectedFrames = 1 + (source.count + hop - 1) / hop
        result.frameMilliseconds.reserveCapacity(expectedFrames)
        let start = uptime()
        var cursor = 0
        var chunk = 0
        while cursor < source.count {
            let end = min(cursor + chunkSizes[chunk % chunkSizes.count], source.count)
            result.append(try engine.push(Array(source[cursor..<end])), from: engine)
            cursor = end
            chunk += 1
        }
        result.append(try engine.finish(), from: engine)
        result.wallSeconds = uptime() - start
        guard result.samples.count == source.count, result.samples.allSatisfy(\.isFinite) else {
            throw TimingError(message: "Unexpected audio length or nonfinite output.")
        }
        guard result.frameMilliseconds.count == expectedFrames,
              result.frameMilliseconds.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw TimingError(message: "Unexpected frame count or invalid timings.")
        }
        return result
    }
}

func uptime() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

func matchesBitwise(_ first: [Float], _ second: [Float]) -> Bool {
    first.count == second.count && zip(first, second).allSatisfy { $0.bitPattern == $1.bitPattern }
}

func maximumDifference(_ first: [Float], _ second: [Float]) -> Double {
    zip(first, second).map { Double(abs($0 - $1)) }.max() ?? 0
}

func thermalState() -> String {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal: return "nominal"
    case .fair: return "fair"
    case .serious: return "serious"
    case .critical: return "critical"
    @unknown default: return "unknown"
    }
}
