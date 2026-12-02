#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
production="$here/../../Sources/ReuseStreaming"
verifier=${LEMMASWIFT:-lemmaswift}
dafny_bin=${LEMMASWIFT_DAFNY:-dafny}
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

proofs="$scratch/Verification/RealtimeBacklog"
mkdir -p "$proofs" "$scratch/Sources/ReuseStreaming"
cp "$production/RealtimeCallClock.swift" "$production/RealtimeBacklog.swift" "$scratch/Sources/ReuseStreaming/"
cp "$here/lemmaswift.toml" "$here/Backlog.dfy" "$proofs/"

"$verifier" check --config "$proofs/lemmaswift.toml"
"$dafny_bin" audit "$proofs/dfyconfig.toml" | tee "$scratch/audit.txt"
grep -Fxq 'Dafny auditor completed with 0 findings' "$scratch/audit.txt"

# At the deadline of the last retained sample, only that sample is still
# eligible. Faulty code that treats equality as expiration drops the hop early.
swift_source="$scratch/Sources/ReuseStreaming/RealtimeBacklog.swift"
sed 's/if realtimeExpiredCount(newestStart, prefix, 320) == 320 {/if realtimeExpiredCount(newestStart, prefix, 320) >= 319 {/' \
    "$swift_source" > "$scratch/mutant.swift"
if cmp -s "$swift_source" "$scratch/mutant.swift"; then
    echo 'Expected to mutate the final-sample deadline check.' >&2
    exit 1
fi
mv "$scratch/mutant.swift" "$swift_source"
if "$verifier" check --config "$proofs/lemmaswift.toml" > "$scratch/rejection.txt" 2>&1; then
    echo 'The proof accepted a hop discarded one sample too early.' >&2
    exit 1
fi
if ! grep -Eq 'RealtimeBacklog[.]dfy\([0-9]+,[0-9]+\): Error: a postcondition could not be proved' "$scratch/rejection.txt"; then
    cat "$scratch/rejection.txt" >&2
    exit 1
fi
echo 'Dafny rejected discarding a hop while its final sample is still timely.'
