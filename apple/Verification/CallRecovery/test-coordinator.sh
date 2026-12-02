#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
apple=$(cd "$here/../.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

# Build the shipping coordinator with its injected inference engine. The public
# convenience initializer is the only coordinator file that requires MLX.
mkdir -p "$scratch/Sources/ReuseStreaming" "$scratch/Tests/ReuseStreamingTests"
for source in "$apple"/Sources/ReuseStreaming/Realtime*.swift; do
    case "${source##*/}" in
        RealtimeStreamingEnhancer+Adapter.swift) continue ;;
    esac
    cp "$source" "$scratch/Sources/ReuseStreaming/"
done
cp "$apple"/Tests/ReuseStreamingTests/Realtime*Tests.swift "$scratch/Tests/ReuseStreamingTests/"
cat > "$scratch/Package.swift" <<'SWIFT'
// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "RealtimeCoordinatorTests",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "ReuseStreaming"),
        .testTarget(name: "ReuseStreamingTests", dependencies: ["ReuseStreaming"])
    ])
SWIFT

swift test --package-path "$scratch"
