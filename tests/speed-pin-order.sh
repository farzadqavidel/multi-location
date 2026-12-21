#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
BASE_DIR="$TMP/etc"; DATA_DIR="$TMP/data"; STATE_DIR="$BASE_DIR/state"
mkdir -p "$BASE_DIR" "$DATA_DIR" "$STATE_DIR"
A=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
B=BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB
write_torrc() { printf '%s\n' "$3" > "$(node_conf "$1" "$2")"; }
start_node() { :; }
stop_node() { :; }
wait_socks() { :; }
choose_best_exit() {
    printf '100\t1.1.1.1\t%s\t10\t50\tSlow\t80000\t100\t1.1.1\n' "$A"
    printf '90\t2.2.2.2\t%s\t10\t100\tFast\t50000\t100\t2.2.2\n' "$B"
}
measure_exit_speed() {
    if [ "$3" = 1.1.1.1 ]; then
        echo '{"latency":[50,60,70],"throughput":[1000,1100,1200]}'
    else
        echo '{"latency":[90,100,110],"throughput":[4000,4100,4200]}'
    fi
}
verify_fixed() { [ "$2" = 2.2.2.2 ]; }
pin_node US 'United States' 9082 > "$TMP/out" 2>&1
[ "$(state_get US 9082 exit_ip)" = 2.2.2.2 ]
grep -Fq "ExitNodes \$$B" "$(node_conf US 9082)"
echo 'Pin pipeline selects the fastest measured exit rather than highest preliminary score: PASS'
