#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
BASE_DIR="$TMP/etc"; DATA_DIR="$TMP/data"; STATE_DIR="$BASE_DIR/state"
mkdir -p "$BASE_DIR" "$STATE_DIR" "$DATA_DIR"
conf=$(node_conf US 9082); state=$(node_state US 9082)
write_torrc() { printf 'temporary config\n' > "$(node_conf "$1" "$2")"; }
start_node() { :; }
stop_node() { :; }
wait_socks() { :; }
choose_best_exit() { printf '100\t1.1.1.1\tAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\t1\t10\tR\t100\t20\t1.1.1\n'; }
rank_exits_by_speed() { return 1; }
printf 'original config\n' > "$conf"; printf 'original state\n' > "$state"
if pin_node US USA 9082; then echo 'Failed benchmark accepted' >&2; exit 1; fi
[ "$(cat "$conf")" = 'original config' ] && [ "$(cat "$state")" = 'original state' ]
rm "$conf" "$state"
if pin_node US USA 9082; then echo 'Failed benchmark accepted for new node' >&2; exit 1; fi
[ ! -e "$conf" ] && [ ! -e "$state" ]
echo 'Failed speed search rolls back existing nodes and removes incomplete new configuration: PASS'
