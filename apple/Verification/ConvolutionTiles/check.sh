#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
source_file="$here/../../Sources/ReuseAudio/ConvolutionTile.swift"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

verifier=${LEMMASWIFT:-lemmaswift}
dafny_bin=${LEMMASWIFT_DAFNY:-dafny}
"$verifier" check "$source_file" --output "$scratch/ConvolutionTile.dfy"
cp "$here/Partition.dfy" "$scratch/"
"$dafny_bin" verify --verification-time-limit 30 "$scratch/Partition.dfy"
"$dafny_bin" audit "$scratch/ConvolutionTile.dfy" "$scratch/Partition.dfy" | tee "$scratch/audit.txt"
grep -Fxq 'Dafny auditor completed with 0 findings' "$scratch/audit.txt"

swiftc "$source_file" "$here/NativeCheck.swift" -o "$scratch/check-tiles"
"$scratch/check-tiles"

# The last output uses row 100, so claiming its exclusive end can be 100 is false.
cp "$source_file" "$scratch/Tail.swift"
cat >> "$scratch/Tail.swift" <<'SWIFT'

//@ verify
//@ ensures \result <= 100
func incorrectTailEnd() -> Int {
    let count = ConvolutionTile.outputCount(inputRows: 101, receptive: 5, stride: 1)
    let tail = ConvolutionTile.next(outputStart: 96, outputCount: count, inputRows: 101, receptive: 5, stride: 1)
    return tail.inputEnd
}
SWIFT
"$verifier" gen "$scratch/Tail.swift" --output "$scratch/Tail.dfy"
if "$dafny_bin" verify --filter-symbol incorrectTailEnd --verification-time-limit 30 \
    "$scratch/Tail.dfy" > "$scratch/negative.txt" 2>&1; then
    echo "The verifier accepted an incorrect last-tile bound." >&2
    exit 1
fi
if ! grep -Fq 'a postcondition could not be proved' "$scratch/negative.txt"; then
    cat "$scratch/negative.txt" >&2
    exit 1
fi
echo "Dafny rejected the one-row-short bound on the last tile."
