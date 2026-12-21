#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export TA_BASE_DIR="$TMP/etc" TA_DATA_DIR="$TMP/data" NODE_APP_LOCK_FILE="$TMP/lock"
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
mkdir -p "$BASE_DIR"
for spec in TR:9081 US:9082 FR:9083 FI:9091 CA:9087; do
    IFS=: read -r code port <<< "$spec"
    printf 'existing %s\n' "$code" > "$(node_conf "$code" "$port")"
done
pin_node() { printf '%s\n' "$1" >> "$TMP/created"; printf 'new %s\n' "$1" > "$(node_conf "$1" "$3")"; }
sleep() { :; }
check_root() { :; }
bulk_add_nodes <<< $'3\n' > "$TMP/out" 2>&1
[ "$(cat "$TMP/created" | tr '\n' ' ')" = 'ES NL CH LU GB ' ]
grep -q 'Existing (skip): TR US FR CA FI' "$TMP/out"
grep -q 'Missing (to add): ES NL CH LU GB' "$TMP/out"
for spec in TR:9081 US:9082 FR:9083 FI:9091 CA:9087; do
    IFS=: read -r code port <<< "$spec"
    [ "$(cat "$(node_conf "$code" "$port")")" = "existing $code" ]
done
# A second invocation skips all ten nodes.
rm "$TMP/created"
exec 8>"$NODE_APP_LOCK_FILE"; flock -n 8
bulk_add_nodes <<< $'3\n' > "$TMP/out2" 2>&1
exec 8>&-
[ ! -e "$TMP/created" ]
grep -q 'Missing (to add): none' "$TMP/out2"
grep -q 'nothing to add' "$TMP/out2"
echo 'Main countries: missing-only deployment and preservation test PASS'
