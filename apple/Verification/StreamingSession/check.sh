#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
source_dir="$here/../../Sources/ReuseStreaming/Pipeline"
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT
proofs="$temporary/Verification/StreamingSession"
pipeline="$temporary/Sources/ReuseStreaming/Pipeline"
verifier=${LEMMASWIFT:-lemmaswift}
dafny_bin=${LEMMASWIFT_DAFNY:-dafny}

mkdir -p "$proofs" "$pipeline"
cp "$here"/{lemmaswift.toml,FinishOutput.dfy} "$proofs/"
cp "$source_dir"/{StreamingFrameOperations,StreamingSessionOutput}.swift "$pipeline/"
"$verifier" check --config "$proofs/lemmaswift.toml"
"$dafny_bin" audit "$proofs/dfyconfig.toml" | tee "$temporary/audit.txt"
grep -Fxq 'Dafny auditor completed with 0 findings' "$temporary/audit.txt"

# A one-sample truncation must fail the shipping code's output contract.
mutant="$pipeline/StreamingSessionOutput.swift"
sed 's/let retained = Array(output.prefix(limit))/let retained = Array(output.prefix(max(0, limit - 1)))/' "$mutant" > "$temporary/mutant.swift"
mv "$temporary/mutant.swift" "$mutant"
if "$verifier" check --config "$proofs/lemmaswift.toml" > "$temporary/mutation.log" 2>&1; then
    echo 'Verification accepted a finish that dropped an eligible sample.' >&2
    exit 1
fi
if ! grep -Eq 'StreamingSessionOutput[.]dfy\([0-9]+,[0-9]+\): Error: a postcondition could not be proved' "$temporary/mutation.log"; then
    cat "$temporary/mutation.log" >&2
    exit 1
fi
echo 'Dafny rejected truncating the retained output by one sample.'
