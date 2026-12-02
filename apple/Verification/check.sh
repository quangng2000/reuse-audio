#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)

for study in ConvolutionTiles StreamingFrames StreamingSession CallRecovery RealtimeBacklog; do
    echo "Checking $study"
    bash "$here/$study/check.sh"
done
bash "$here/CallRecovery/test-coordinator.sh"
