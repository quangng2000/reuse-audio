#!/usr/bin/env bash
set -euo pipefail

if (( $# > 1 )); then
    echo "Usage: bash apple/Verification/Timing/run.sh [output-directory]" >&2
    exit 2
fi
if [[ $(uname -m) != arm64 || $(uname -s) != Darwin ]]; then
    echo "The GPU timing run requires native Apple Silicon and Xcode." >&2
    exit 1
fi

here=$(cd "$(dirname "$0")" && pwd -P)
project=$(cd "$here/../../.." && pwd -P)
destination=${1:-${TMPDIR:-/tmp}}
mkdir -p "$destination"
destination=$(cd "$destination" && pwd -P)
scratch=$(mktemp -d "$destination/reuse-timing.XXXXXX")
echo "Timing output directory $scratch"

checkpoint=${REUSE_STREAMING_CHECKPOINT:-}
if [[ -z "$checkpoint" && -f "$project/models/realtime-reuse.safetensors" ]]; then
    checkpoint="$project/models/realtime-reuse.safetensors"
fi
if [[ -z "$checkpoint" ]]; then
    checkpoint="$scratch/realtime-reuse.safetensors"
    python3 "$project/apple/scripts/prepare_streaming_model.py" --output "$checkpoint"
elif [[ ! -r "$checkpoint" || ! -f "$checkpoint" ]]; then
    echo "Cannot read checkpoint $checkpoint" >&2
    exit 1
fi
# Resolve relative checkpoint paths before entering the project for the build.
checkpoint="$(cd "$(dirname "$checkpoint")" && pwd -P)/$(basename "$checkpoint")"
python3 "$here/signal.py" "$scratch/signal.wav"

if ! (cd "$project" && xcodebuild build -scheme ReuseStreamingCLI -configuration Release \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$scratch/Build" -clonedSourcePackagesDirPath "$scratch/SourcePackages" \
    ARCHS=arm64 CODE_SIGNING_ALLOWED=NO >"$scratch/build-streaming.log" 2>&1); then
    tail -n 50 "$scratch/build-streaming.log" >&2
    exit 1
fi

products="$scratch/Build/Build/Products/Release"
checkouts="$scratch/SourcePackages/checkouts"
objects=()
for module in ReuseAudio ReuseStreaming Cmlx MLX MLXFFT _NumericsShims RealModule ComplexModule Numerics; do
    objects+=("$products/$module.o")
done

# Link the measurement harness against the same products as the shipping CLI.
xcrun --sdk macosx swiftc -O -target arm64-apple-macos14.0 -I "$products" \
    -I "$checkouts/mlx-swift/Source/Cmlx/include" \
    -I "$checkouts/swift-numerics/Sources/_NumericsShims/include" \
    "$here/Replay.swift" "$here/main.swift" "${objects[@]}" \
    -framework Metal -framework Accelerate -lc++ -o "$products/ReuseCaseStudyTiming"
"$products/ReuseCaseStudyTiming" "$scratch/signal.wav" "$checkpoint" "$scratch/timing.json"
"$products/ReuseStreamingCLI" --model "$checkpoint" --input "$scratch/signal.wav" \
    --output "$scratch/default-cli.wav" --layers 4 --benchmark
echo "Raw measurements saved to $scratch/timing.json and $scratch/default-cli.json"
