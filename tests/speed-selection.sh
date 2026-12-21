#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
eval "$(declare -f measure_exit_speed | sed '1s/measure_exit_speed/real_measure_exit_speed/')"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
A=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
B=BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB
C=CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC
D=DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
# Slow candidate has better metadata; fastest must win on median download speed.
ranked=$(printf '100\t1.1.1.1\t%s\t10\t50\tSlow\t80000\t100\t1.1.1\n90\t2.2.2.2\t%s\t10\t100\tFast\t50000\t100\t2.2.2\n80\t3.3.3.3\t%s\t99\t60\tRisky\t80000\t100\t3.3.3\n70\t4.4.4.4\t%s\t20\t80\tFail\t50000\t100\t4.4.4\n' "$A" "$B" "$C" "$D")
measure_exit_speed() {
    echo "$3" >> "$TMP/tested"
    case "$3" in
        1.1.1.1) echo '{"latency":[50,60,70],"throughput":[1000,1100,1200]}' ;;
        2.2.2.2) echo '{"latency":[90,100,110],"throughput":[4000,4100,4200]}' ;;
        *) return 1 ;;
    esac
}
selected=$(rank_exits_by_speed US "$ranked" 1)
[ "$(head -n1 <<< "$selected" | cut -f2)" = 2.2.2.2 ]
[ "$(wc -l <<< "$selected")" -eq 2 ]
! grep -q '3.3.3.3' "$TMP/tested"
grep -q '4.4.4.4' "$TMP/tested"
if rank_exits_by_speed US "$ranked" 3 > "$TMP/out"; then echo 'Expected insufficient measured exits' >&2; exit 1; fi
[ ! -s "$TMP/out" ]
measure_exit_speed() { echo '{"latency":[0,10,20],"throughput":[1,2,3]}'; }
if rank_exits_by_speed US "$ranked" 1 > "$TMP/out"; then echo 'Invalid metrics accepted' >&2; exit 1; fi
[ ! -s "$TMP/out" ]
echo 'Speed-based candidate ranking and failed-test safety: PASS'
# Isolated candidate measurement must verify the expected IP before/after
# downloading three full-sized samples, and clean up even after a failure.
optimizer_free_port() { echo 39999; }
optimizer_temp_start() { echo "$3" >> "$TMP/starts"; }
optimizer_temp_stop() { echo stopped >> "$TMP/stops"; }
optimizer_verify_three() { echo "$2" >> "$TMP/verified"; }
optimizer_metrics() { echo "$2" >> "$TMP/sizes"; echo '{"latency":[10,11,12],"throughput":[100,200,300]}'; }
real_measure_exit_speed US "$A" 1.1.1.1 > "$TMP/metric-result"
[ "$(cat "$TMP/sizes")" = 1048576 ]
[ "$(wc -l < "$TMP/verified")" -eq 2 ]
[ "$(cat "$TMP/stops")" = stopped ]
grep -Fq "ExitNodes \$$A" "$TMP/starts"
optimizer_metrics() { return 1; }
if real_measure_exit_speed US "$A" 1.1.1.1 > /dev/null; then echo 'Benchmark failure accepted' >&2; exit 1; fi
[ "$(wc -l < "$TMP/stops")" -eq 2 ]
echo 'Isolated candidate verification, sample size and cleanup: PASS'
