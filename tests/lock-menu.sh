#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
LOCK="$TMP/operation.lock"
cp "$ROOT/bash.sh" "$TMP/node-app"
# Hold the same lock as a background job; menu must still be accessible.
exec 8>"$LOCK"
flock -n 8
TERM=xterm NODE_APP_LOCK_FILE="$LOCK" bash "$TMP/node-app" 8>&- <<< '0' > "$TMP/menu" 2>&1
grep -q 'Fixed Exit IP Manager' "$TMP/menu"
# Competing mutation must not start.
if NODE_APP_LOCK_FILE="$LOCK" bash -c 'source "$1"; run_locked touch "$2"' _ "$ROOT/bash.sh" "$TMP/should-not-exist" 8>&- > "$TMP/conflict" 2>&1; then
    echo 'Concurrent mutation unexpectedly succeeded' >&2; exit 1
fi
[ ! -e "$TMP/should-not-exist" ]
grep -q 'menu remains accessible' "$TMP/conflict"
exec 8>&-
# A completed action releases its lock without waiting for the menu to close.
NODE_APP_LOCK_FILE="$LOCK" bash -c 'source "$1"; run_locked touch "$2"' _ "$ROOT/bash.sh" "$TMP/created"
[ -f "$TMP/created" ]
flock -n "$LOCK" true
echo 'Concurrent menu access and operation lock tests PASS'
