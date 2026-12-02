#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
source_file="$here/../../Sources/ReuseStreaming/RealtimeCallPolicy.swift"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
verifier=${LEMMASWIFT:-lemmaswift}
dafny_bin=${LEMMASWIFT_DAFNY:-dafny}

"$verifier" check "$source_file" --output "$scratch/RealtimeCallPolicy.dfy"
theorems=()
for proof in "$here"/*.dfy; do
    target="$scratch/${proof##*/}"
    cp "$proof" "$target"
    theorems+=("$target")
done
"$dafny_bin" verify --verification-time-limit 30 "${theorems[@]}"
"$dafny_bin" audit "$scratch/RealtimeCallPolicy.dfy" "${theorems[@]}" | tee "$scratch/audit.txt"
grep -Fxq 'Dafny auditor completed with 0 findings' "$scratch/audit.txt"

# Change one implementation line, preserving every contract. Translation and
# typechecking must succeed before a postcondition failure counts as a rejection.
check_mutation() {
    local name=$1 original=$2 replacement=$3
    awk -v original="$original" -v replacement="$replacement" '
        $0 == original { print replacement; matches++; next }
        { print }
        END { if (matches != 1) exit 1 }
    ' "$source_file" > "$scratch/$name.swift" || {
        echo "Expected exactly one source line for the $name mutation." >&2
        exit 1
    }
    "$verifier" gen "$scratch/$name.swift" --output "$scratch/$name.dfy"
    if "$dafny_bin" verify --verification-time-limit 30 "$scratch/$name.dfy" > "$scratch/$name.log" 2>&1; then
        echo "Verification accepted the $name mutation." >&2
        exit 1
    fi
    if ! grep -Fq 'Error: a postcondition could not be proved' "$scratch/$name.log" ||
       ! grep -Eq '^Dafny program verifier finished with [0-9]+ verified, [1-9][0-9]* errors?$' "$scratch/$name.log"; then
        cat "$scratch/$name.log" >&2
        exit 1
    fi
    echo "Dafny rejected the $name mutation."
}

check_mutation PublishStaleAudio \
    '    if observation != .keep || !hasOrigin { return outputCount }' \
    '    if !hasOrigin { return outputCount }'
check_mutation DropHealthyAudio '    return expired' '    return outputCount'
check_mutation KeepOldQueue '        samples = []' '        // Leave the old samples queued.'
