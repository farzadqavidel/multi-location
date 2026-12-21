#!/usr/bin/env bash
# Ejra-ye hame-ye test-ha: bash tests/all.sh
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
rc=0
bash "$HERE/run-tests.sh" || rc=1
echo
bash "$HERE/sim-e2e.sh" || rc=1
echo
bash "$HERE/install-test.sh" || rc=1
echo
bash "$HERE/xui-plan.sh" || rc=1
exit "$rc"
