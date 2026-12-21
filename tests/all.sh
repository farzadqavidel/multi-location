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
bash "$HERE/optimizer-decision.sh" || rc=1
echo
python3 "$HERE/test_xui_manager.py" || rc=1
echo
bash "$HERE/optimizer-test.sh" || rc=1
echo
bash "$HERE/pin-rollback.sh" || rc=1
echo
bash "$HERE/lock-inheritance.sh" || rc=1
echo
bash "$HERE/lock-menu.sh" || rc=1
echo
python3 "$HERE/test_secret_tty.py" || rc=1
echo
python3 "$HERE/test_native_terminal.py" || rc=1
echo
bash "$HERE/xui-return.sh" || rc=1
echo
bash "$HERE/bulk-existing.sh" || rc=1
echo
python3 "$HERE/test_wait_lock.py" || rc=1
echo
python3 "$HERE/test_lock_manager.py" || rc=1
echo
bash "$HERE/wait-socks-timeout.sh" || rc=1
echo
bash "$HERE/speed-selection.sh" || rc=1
echo
bash "$HERE/speed-pin-rollback.sh" || rc=1
echo
bash "$HERE/speed-pin-order.sh" || rc=1
echo
bash "$HERE/repin-selection.sh" || rc=1
exit "$rc"
