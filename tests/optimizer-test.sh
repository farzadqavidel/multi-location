#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
BASE_DIR="$TMP/etc"; DATA_DIR="$TMP/data"; STATE_DIR="$BASE_DIR/state"; CACHE_DIR="$BASE_DIR/cache"
mkdir -p "$BASE_DIR" "$STATE_DIR" "$DATA_DIR/US_9082" "$CACHE_DIR"
OLD=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
NEW=BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB
conf=$(node_conf US 9082)
reset_node() {
    printf 'SocksPort 127.0.0.1:9082\nExitNodes $%s\nStrictNodes 1\n' "$OLD" > "$conf"
    PIN_MODE=fixed state_write US 9082 1.1.1.1 10 50 "ExitNodes \$$OLD" "$OLD" old
}
optimizer_temp_start() { :; }
optimizer_temp_stop() { :; }
optimizer_free_port() { echo 39999; }
pool_fetch() { echo fake; }
sample_exits() { printf '1.1.1.1\t100\n2.2.2.2\t80\n'; }
relay_fp_for_ip() { echo "$NEW"; }
risk_of_ip() { echo 10; }
relay_meta() { printf '%s\tNewRelay\t2.2.2.2\t10000\t100\tRunning,Exit\n' "$NEW"; }
optimizer_metrics() {
    if [ "$1" = 9082 ]; then
        echo '{"latency":[100,110,120],"throughput":[1000,1100,1200]}'
    elif [ "${SLOW:-0}" = 1 ]; then
        echo '{"latency":[100,110,120],"throughput":[1000,1100,1200]}'
    else
        echo '{"latency":[90,95,100],"throughput":[1500,1600,1700]}'
    fi
}
probe_through() {
    if [ "$1" = 39999 ]; then echo '2.2.2.2 90'; return; fi
    if grep -Fq "$NEW" "$conf"; then
        [ "${FAIL_NEW:-0}" = 1 ] && return 1
        echo '2.2.2.2 90'
    else echo '1.1.1.1 100'; fi
}
write_torrc() { printf 'SocksPort 127.0.0.1:9082\n%s\nStrictNodes 1\n' "$3" > "$conf"; }
start_node() { :; }
wait_socks() { :; }
reset_node
optimize_one US 'United States' 9082
[ "$(state_get US 9082 exit_ip)" = 2.2.2.2 ]
grep -Fq "$NEW" "$conf"
reset_node
SLOW=1 optimize_one US 'United States' 9082
[ "$(state_get US 9082 exit_ip)" = 1.1.1.1 ]
grep -Fq "$OLD" "$conf"
reset_node
if FAIL_NEW=1 optimize_one US 'United States' 9082; then echo 'failed candidate should roll back' >&2; exit 1; fi
[ "$(state_get US 9082 exit_ip)" = 1.1.1.1 ]
grep -Fq "$OLD" "$conf"
echo 'Optimizer simulated success, no-improvement and rollback tests PASS'
