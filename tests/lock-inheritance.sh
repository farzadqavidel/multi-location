#!/usr/bin/env bash
# A child that outlives node-app must not retain its operation lock.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
TMP=$(mktemp -d)
cleanup() {
    [ ! -s "$TMP/pid" ] || kill "$(cat "$TMP/pid")" 2>/dev/null || true
    rm -rf "$TMP"
}
trap cleanup EXIT
BASE_DIR="$TMP/etc"; mkdir -p "$BASE_DIR"
printf 'placeholder\n' > "$(node_conf US 9082)"
stop_node() { :; }
tor_user() { echo nobody; }
sudo() { echo "$BASHPID" > "$TMP/pid"; exec sleep 10; }
exec 9>"$TMP/operation.lock"
flock -n 9
start_node US 9082
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$TMP/pid" ] && break; sleep 0.1; done
[ -s "$TMP/pid" ]
exec 9>&-
exec 8>"$TMP/operation.lock"
flock -n 8 || { echo 'Child inherited operation lock' >&2; exit 1; }
echo 'Tor lock inheritance test PASS'
