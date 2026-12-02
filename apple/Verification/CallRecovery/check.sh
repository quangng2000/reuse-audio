#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
production="$here/../../Sources/ReuseStreaming"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
verifier=${LEMMASWIFT:-lemmaswift}
dafny_bin=${LEMMASWIFT_DAFNY:-dafny}

# Keep generated proofs and the manifest in scratch. The positive run reads
# the shipping Swift files through the same relative paths as the checked-in config.
proofs="$scratch/Verification/CallRecovery"
sources="$scratch/Sources/ReuseStreaming"
mkdir -p "$proofs" "$scratch/Sources"
ln -s "$production" "$sources"
config="$proofs/lemmaswift.toml"
cp "$here/lemmaswift.toml" "$here"/{FreshIngress,CompleteHop,CallRecovery,PlaybackDeadline}.dfy "$proofs/"
"$verifier" check --config "$config"
"$dafny_bin" audit "$proofs/dfyconfig.toml" | tee "$scratch/audit.txt"
grep -Fxq 'Dafny auditor completed with 0 findings' "$scratch/audit.txt"

# Apply each mutation to a fresh copy of its original file. The other source
# and every theorem still participate in the same checked module.
unlink "$sources"
mkdir "$sources"
cp "$production"/{RealtimeCallPolicy,RealtimeCallClock,RealtimeOutput}.swift "$sources/"
require_postcondition_failure() {
    local file=$1 name=$2
    if "$verifier" check --config "$config" > "$scratch/mutation.log" 2>&1; then
        echo "Verification accepted the $name mutation." >&2
        exit 1
    fi
    if ! grep -Eq "${file}[.]dfy\([0-9]+,[0-9]+\): Error: a postcondition could not be proved" "$scratch/mutation.log" ||
       ! grep -Eq '^Dafny program verifier finished with [0-9]+ verified, [1-9][0-9]* errors?$' "$scratch/mutation.log"; then
        cat "$scratch/mutation.log" >&2
        exit 1
    fi
    echo "Dafny rejected the $name mutation."
}

check_mutation() {
    local file=$1 name=$2 original=$3 replacement=$4
    awk -v original="$original" -v replacement="$replacement" '
        $0 == original { print replacement; matches++; next }
        { print }
        END { if (matches != 1) exit 1 }
    ' "$production/$file.swift" > "$sources/$file.swift" || {
        echo "Expected exactly one source line for the $name mutation." >&2
        exit 1
    }
    require_postcondition_failure "$file" "$name"
    cp "$production/$file.swift" "$sources/$file.swift"
}

check_mutation RealtimeOutput PublishStaleAudio \
    '    guard observation == .keep, let origin else { return RealtimeOutput(samples: [], start: nil) }' \
    '    guard let origin else { return RealtimeOutput(samples: [], start: nil) }'
check_mutation RealtimeOutput DropHealthyAudio \
    '    guard expired < output.count else { return RealtimeOutput(samples: [], start: nil) }' \
    '    guard expired != 0 && expired < output.count else { return RealtimeOutput(samples: [], start: nil) }'
check_mutation RealtimeCallPolicy KeepOldQueue '        samples = []' '        // Leave the old samples queued.'
check_mutation RealtimeCallPolicy AcceptOlderGeneration \
    '    if incoming < active { return .ignore }' '    if incoming < active { return .keep }'
check_mutation RealtimeCallClock PublishWrappedEnd \
    '    if overflow { return nil }' '    if overflow { return end }'
check_mutation RealtimeCallClock ExpireDuringDelay \
    '    return playback > offset ? playback - offset : 0' '    return playback > offset ? playback - offset : playback'
check_mutation RealtimeCallClock DropEntirePartialHop \
    '    return age >= UInt64(count) ? count : Int(age)' '    return count'
