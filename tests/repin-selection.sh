#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export TA_BASE_DIR="$TMP/etc" TA_DATA_DIR="$TMP/data" NODE_APP_LOCK_FILE="$TMP/node.lock"
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
mkdir -p "$BASE_DIR" "$STATE_DIR"
for spec in TR:9081 US:9082 FR:9083 CA:9087; do
    IFS=: read -r code port <<< "$spec"
    printf 'config-%s\n' "$code" > "$(node_conf "$code" "$port")"
    printf '{"exit_ip":"192.0.2.%s"}\n' "$((port-9080))" > "$(node_state "$code" "$port")"
done
pin_node() {
    printf '%s\n' "$1" >> "$TMP/calls"
    printf 'changed-%s\n' "$1" > "$(node_conf "$1" "$3")"
}
reset_nodes() {
    rm -f "$TMP/calls"
    for spec in TR:9081 US:9082 FR:9083 CA:9087; do
        IFS=: read -r code port <<< "$spec"
        printf 'config-%s\n' "$code" > "$(node_conf "$code" "$port")"
    done
}
# Explicit selection, duplicate entries, and mixed ID/country format.
repin_selected_menu <<< $'03,CA,03\nyes\n' > "$TMP/out" 2>&1
[ "$(tr '\n' ' ' < "$TMP/calls")" = 'US CA ' ]
[ "$(cat "$(node_conf FR 9083)")" = config-FR ]
[ "$(cat "$(node_conf TR 9081)")" = config-TR ]
grep -q 'RE-PIN (IP may change' "$TMP/out"
grep -q 'KEEP (not re-pinned' "$TMP/out"
grep -q '\[04\] FR' "$TMP/out"
reset_nodes
repin_selected_menu <<< $'ALL,!FR,!03\nYeS\n' > "$TMP/out" 2>&1
[ "$(tr '\n' ' ' < "$TMP/calls")" = 'TR CA ' ]
[ "$(cat "$(node_conf FR 9083)")" = config-FR ]
[ "$(cat "$(node_conf US 9082)")" = config-US ]
reset_nodes
repin_selected_menu <<< $'US,FR\nNO\n' > "$TMP/out" 2>&1
[ ! -e "$TMP/calls" ]; grep -q 'Cancelled; no nodes were changed' "$TMP/out"
repin_selected_menu <<< $'0\n' > "$TMP/out" 2>&1
[ ! -e "$TMP/calls" ]
for invalid in 'US,ZZ' 'ALL,!NL' 'ALL,US' '!FR' 'US,,CA'; do
    if repin_selected_menu <<< "$invalid" > "$TMP/out" 2>&1; then
        echo "Invalid selection was accepted: $invalid" >&2; exit 1
    fi
    [ ! -e "$TMP/calls" ]
done
repin_selected_menu <<< $'ALL,!TR,!US,!FR,!CA\n' > "$TMP/out" 2>&1
[ ! -e "$TMP/calls" ]; grep -q 'No nodes selected' "$TMP/out"
# A changed selected config causes a fail-closed preflight before any pin.
reset_nodes
run_locked() {
    printf 'external change\n' > "$(node_conf US 9082)"
    ( "$@" )
}
if repin_selected_menu <<< $'TR,US\nYES\n' > "$TMP/out" 2>&1; then
    echo 'Changed config unexpectedly accepted' >&2; exit 1
fi
[ ! -e "$TMP/calls" ]; grep -q 'changed since confirmation' "$TMP/out"
[ "$(cat "$(node_conf TR 9081)")" = config-TR ]
echo 'Selected re-pin, exclusions, cancellation and stale-state safety: PASS'
