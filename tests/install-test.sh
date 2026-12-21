#!/usr/bin/env bash
# Isolated installer tests; no root, package installation or network required.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export NODE_APP_BIN_DIR="$TMP/bin" NODE_APP_CRON_DIR="$TMP/cron"
export TA_BASE_DIR="$TMP/etc" TA_DATA_DIR="$TMP/data"
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
check_root() { :; }
apt-get() { [ "${FAIL_APT:-0}" != 1 ]; }
mkdir -p "$TA_BASE_DIR/state" "$NODE_APP_CRON_DIR"
printf 'PIN_MODE="fixed"\n' > "$TA_BASE_DIR/settings.conf"
printf 'original pin\n' > "$TA_BASE_DIR/state/node_US_9082.json"
printf 'old cron\n' > "$NODE_APP_CRON_DIR/tor_automate_heal"
install_engine
[ -x "$NODE_APP_BIN_DIR/node-app" ]
cmp "$ROOT/bash.sh" "$NODE_APP_BIN_DIR/node-app"
[ "$(cat "$TA_BASE_DIR/state/node_US_9082.json")" = 'original pin' ]
[ "$(cat "$TA_BASE_DIR/settings.conf")" = 'PIN_MODE="fixed"' ]
[ ! -e "$NODE_APP_CRON_DIR/tor_automate_heal" ]
grep -Fq "$NODE_APP_BIN_DIR/node-app --auto-heal" "$NODE_APP_CRON_DIR/node_app_heal"
grep -q 'node-app --doctor' <<< "$("$NODE_APP_BIN_DIR/node-app" --help)"
printf '0\n' | TERM=xterm "$NODE_APP_BIN_DIR/node-app" > "$TMP/menu"
grep -q 'NODE\|N O D E' "$TMP/menu"
# A failed package operation must not replace the installed executable.
printf 'sentinel\n' > "$NODE_APP_BIN_DIR/node-app"
export FAIL_APT=1
if install_engine; then echo 'Expected apt failure' >&2; exit 1; fi
[ "$(cat "$NODE_APP_BIN_DIR/node-app")" = sentinel ]
unset FAIL_APT
rm -f "$NODE_APP_CRON_DIR/node_app_heal"
install_engine
[ ! -e "$NODE_APP_CRON_DIR/node_app_heal" ]
echo 'Installer tests PASS'
