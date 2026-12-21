#!/usr/bin/env bash
# shellcheck disable=SC2034 # variables used by sourced functions
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
BASE_DIR="$TMP/etc"; DATA_DIR="$TMP/data"; STATE_DIR="$BASE_DIR/state"
mkdir -p "$BASE_DIR" "$STATE_DIR"
conf=$(node_conf US 9082); state=$(node_state US 9082)
printf 'original config\n' > "$conf"; printf 'original state\n' > "$state"
start_node() { :; }
pin_node_impl() { printf 'broken config\n' > "$conf"; printf 'broken state\n' > "$state"; return 1; }
if pin_node US 'United States' 9082; then exit 1; fi
[ "$(cat "$conf")" = 'original config' ]
[ "$(cat "$state")" = 'original state' ]
# A failed fresh installation must not leave a rotating torrc behind.
rm -f "$conf" "$state"
stop_node() { :; }
if pin_node US 'United States' 9082; then exit 1; fi
[ ! -e "$conf" ] && [ ! -e "$state" ]
echo 'Pin failure rollback tests PASS'
