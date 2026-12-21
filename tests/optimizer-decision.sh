#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
old='{"latency":[100,110,120],"throughput":[1000,1100,1200]}'
fast='{"latency":[95,100,105],"throughput":[1500,1600,1700]}'
slow='{"latency":[100,110,120],"throughput":[1100,1150,1200]}'
optimizer_is_better "$old" "$fast" >/dev/null
if optimizer_is_better "$old" "$slow" >/dev/null; then echo 'insignificant gain should fail' >&2; exit 1; fi
if optimizer_is_better "$old" '{"latency":[1],"throughput":[1]}' >/dev/null; then echo 'insufficient samples should fail' >&2; exit 1; fi
echo 'Optimizer comparison tests PASS'
