#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
source_file="$here/../../Sources/ReuseStreaming/Pipeline/StreamingFrameOperations.swift"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

verifier=${LEMMASWIFT:-lemmaswift}
dafny_bin=${LEMMASWIFT_DAFNY:-dafny}
generated="$scratch/StreamingFrameOperations.dfy"
cp "$here"/{FrameMath,ReferenceFrames,FrameBuffer,BufferedWindows,DrainOutput,Partition}.dfy "$scratch/"
proofs=("$scratch/"*.dfy)
"$verifier" check "$source_file" --output "$generated"
"$dafny_bin" verify --verification-time-limit 30 "${proofs[@]}"
"$dafny_bin" audit "$generated" "${proofs[@]}" | tee "$scratch/audit.txt"
grep -Fxq 'Dafny auditor completed with 0 findings' "$scratch/audit.txt"

check_fault() {
    local name=$1 original=$2 replacement=$3 diagnostic=$4
    local mutant="$scratch/$name"
    awk -v original="$original" -v replacement="$replacement" '
        $0 == original { print replacement; count++; next }
        { print }
        END { if (count != 1) exit 1 }
    ' "$source_file" > "$mutant.swift"
    "$verifier" gen "$mutant.swift" --output "$mutant.dfy"
    if "$dafny_bin" verify --verification-time-limit 30 "$mutant.dfy" > "$mutant.log" 2>&1; then
        echo "Dafny accepted the $name defect." >&2
        exit 1
    fi
    if ! grep -Fq "$diagnostic" "$mutant.log" ||
       ! grep -Eq '^Dafny program verifier finished with [0-9]+ verified, [1-9][0-9]* errors?$' "$mutant.log"; then
        cat "$mutant.log" >&2
        exit 1
    fi
    echo "Dafny rejected the $name defect."
}

check_fault repeated_endpoint \
    '        result.append(recent[count - 1 - index])' \
    '        result.append(recent[count - index])' \
    'loop invariant violation'
check_fault overflowing_frame_count \
    '    1 + total / 320 + (total % 320 == 0 ? 0 : 1)' \
    '    1 + (total + 319) / 320' \
    'assertion might not hold'
