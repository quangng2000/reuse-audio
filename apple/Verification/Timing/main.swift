import CryptoKit
import Foundation
import Metal
import ReuseAudio
import ReuseStreaming

struct Variant {
    let name: String
    let layers: Int
    let optimized: Bool
    let optimization: StreamingOptimization

    func measure(_ source: [Float], model: URL, order: Int) throws -> (Replay, [String: Any]) {
        let loadStarted = uptime()
        let engine = try StreamingEnhancer(modelURL: model, layers: layers,
                                           optimized: optimized, optimization: optimization)
        let warmStarted = uptime()
        try engine.warmUp()
        let warmed = uptime()
        let before = thermalState()
        let replay = try Replay.run(source, engine: engine, chunkSizes: [StreamingEnhancer.hopSamples])
        let duration = Double(source.count) / Double(StreamingEnhancer.sampleRate)
        return (replay, [
            "order": order, "variant": name, "load_seconds": warmStarted - loadStarted,
            "warmup_seconds": warmed - warmStarted, "wall_seconds": replay.wallSeconds,
            "real_time_factor": replay.wallSeconds / duration, "raw_frame_ms": replay.frameMilliseconds,
            "thermal_before": before, "thermal_after": thermalState()
        ])
    }
}

func digest(_ bytes: Data) -> String {
    SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
}

func run() throws {
    let args = CommandLine.arguments
    guard args.count == 4 else {
        throw TimingError(message: "Usage: ReuseCaseStudyTiming INPUT.wav MODEL.safetensors REPORT.json")
    }
    let input = URL(fileURLWithPath: args[1])
    let model = URL(fileURLWithPath: args[2])
    let source = try AudioFileIO.read(input)
    let variants = [
        Variant(name: "4-standard", layers: 4, optimized: true, optimization: .standard),
        Variant(name: "4-unoptimized", layers: 4, optimized: false, optimization: .standard),
        Variant(name: "8-standard", layers: 8, optimized: true, optimization: .standard),
        Variant(name: "8-specialized", layers: 8, optimized: true, optimization: .specializedMetal)
    ]
    var outputs: [String: [Float]] = [:]
    var trials: [[String: Any]] = []
    for (index, variant) in (variants + variants.reversed()).enumerated() {
        let (replay, trial) = try variant.measure(source, model: model, order: index)
        if let previous = outputs[variant.name], !matchesBitwise(replay.samples, previous) {
            throw TimingError(message: "Waveform changed between \(variant.name) trials.")
        }
        outputs[variant.name] = replay.samples
        trials.append(trial)
    }
    try writeReport(input: input, model: model, report: URL(fileURLWithPath: args[3]),
                    source: source, outputs: outputs, trials: trials)
}

func writeReport(input: URL, model: URL, report: URL, source: [Float],
                 outputs: [String: [Float]], trials: [[String: Any]]) throws {
    let engine = try StreamingEnhancer(modelURL: model)
    try engine.warmUp()
    let chunks = [197, 1, 641, 37, 997]
    let irregular = try Replay.run(source, engine: engine, chunkSizes: chunks)
    guard let four = outputs["4-standard"], matchesBitwise(irregular.samples, four),
          let unoptimizedFour = outputs["4-unoptimized"], let eight = outputs["8-standard"],
          let optimizedEight = outputs["8-specialized"] else {
        throw TimingError(message: "Expected all timing variants and bit-identical output for irregular chunks.")
    }
    let sampleRate = StreamingEnhancer.sampleRate
    let result: [String: Any] = [
        "backend": "MLX / Metal", "gpu": MTLCreateSystemDefaultDevice()?.name ?? "unknown",
        "precision": "float32", "lookahead_frames": 0,
        "operating_system": ProcessInfo.processInfo.operatingSystemVersionString,
        "low_power_mode": ProcessInfo.processInfo.isLowPowerModeEnabled,
        "input_sha256": try digest(Data(contentsOf: input)),
        "model_sha256": try digest(Data(contentsOf: model, options: .mappedIfSafe)),
        "output_pcm_sha256": outputs.mapValues { $0.withUnsafeBytes { digest(Data($0)) } },
        "timed_chunk_size": StreamingEnhancer.hopSamples, "parity_chunk_sizes": chunks,
        "sample_rate": sampleRate, "samples": source.count, "duration_seconds": Double(source.count) / Double(sampleRate),
        "odd_chunk_pattern_matches_default_bitwise": true, "all_outputs_finite_and_original_length": true,
        "four_variant_max_absolute_sample_difference": maximumDifference(four, unoptimizedFour),
        "eight_variant_max_absolute_sample_difference": maximumDifference(eight, optimizedEight), "trials": trials
    ]
    let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: report, options: .atomic)
}

do {
    try run()
} catch {
    fputs("\(error.localizedDescription)\n", stderr)
    exit(1)
}
