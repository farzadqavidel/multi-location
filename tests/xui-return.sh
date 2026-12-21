#!/usr/bin/env bash
# Check 3x-ui returns to the main menu without an extra read.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export TA_BASE_DIR="$TMP/etc" TA_DATA_DIR="$TMP/data" TERM=xterm
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
xui_manage() { echo 'SIMULATED XUI RETURN'; }
printf '8\n0\n' | main > "$TMP/out"
grep -q 'SIMULATED XUI RETURN' "$TMP/out"
[ "$(grep -c 'N O D E - A P P' "$TMP/out")" -eq 2 ]
! grep -q 'Press Enter' "$TMP/out"
echo '3x-ui immediate main menu return test PASS'
