#!/usr/bin/env bash
# E2E-e shabih-sazi shode: pipeline-e vaghe'i (pin_node / verify / auto-heal) ejra mishavad
# shellcheck disable=SC2034  # PIN_MODE/POOL_TTL dar shesh-e sourced estefade mishavand
# vali `tor`, `curl`, `sudo`, `pgrep`, `pkill` jaygozin shode-and (tests/sim/bin).
# Hadaf: esbat-e inke node IP-e sabet migirad, va auto-heal vaghti relay bemiraad
# daghighan yek pin-e jadid mizand — bedoone niaz be root ya tor-e vaghe'i.
set -uo pipefail
# shellcheck disable=SC2034  # PIN_MODE/POOL_TTL dar shesh-e sourced estefade mishavand

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(dirname "$HERE")
SIM="$HERE/sim"
TMP=$(mktemp -d)
export SIM_DIR="$TMP/sim"
mkdir -p "$SIM_DIR/sfs" "$SIM_DIR/dead"
cp "$SIM/pool.tsv" "$SIM_DIR/pool.tsv"
cp "$SIM"/sfs/*.json "$SIM_DIR/sfs/"
export PATH="$SIM/bin:$PATH"

# torrc-ha bayad bedoone root neveshte beshavand
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
BASE_DIR="$TMP/etc"; DATA_DIR="$TMP/data"; STATE_DIR="$BASE_DIR/state"; CACHE_DIR="$BASE_DIR/cache"
mkdir -p "$BASE_DIR" "$DATA_DIR/DE_9080" "$STATE_DIR" "$CACHE_DIR"
POOL_TTL=0

# Deterministic isolated speed benchmarks for this fully simulated Tor test.
fake_measure_exit_speed() {
    case "$3" in
        84.200.1.5) echo '{"latency":[100,110,120],"throughput":[3000,3100,3200]}' ;;
        185.220.100.242) echo '{"latency":[100,110,120],"throughput":[2000,2100,2200]}' ;;
        *) return 1 ;;
    esac
}
export -f fake_measure_exit_speed
dnsbl_hit() { return 1; }
measure_exit_speed() { fake_measure_exit_speed "$@"; }

cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

PASS=0; FAIL=0
ok_case()  { PASS=$((PASS+1)); printf '  \033[1;32m✔\033[0m %s\n' "$1"; }
bad_case() { FAIL=$((FAIL+1)); printf '  \033[1;31m✘\033[0m %s\n    got : %s\n    want: %s\n' "$1" "$2" "$3"; }
assert_eq()       { [ "$1" = "$2" ] && ok_case "$3" || bad_case "$3" "$1" "$2"; }
assert_contains() { case "$1" in *"$2"*) ok_case "$3" ;; *) bad_case "$3" "$1" "*$2*" ;; esac; }
assert_file()     { [ -f "$1" ] && ok_case "$2" || bad_case "$2" "missing" "$1"; }

CONF="$BASE_DIR/node_DE_9080.conf"

echo "── E2E 1: nasb-e node ba IP-e sabet ───────────────────────────────────"
OUT=$(pin_node DE Germany 9080 2>&1)
RC=$?
assert_eq "$RC" "0" "pin_node movafagh bood"
assert_file "$CONF" "torrc sakhte shod"
TORRC=$(cat "$CONF")
assert_contains "$TORRC" "ExitNodes \$" "exit bar asas-e fingerprint pin shod"
assert_contains "$TORRC" "StrictNodes 1" "StrictNodes 1"
assert_contains "$TORRC" "SocksPort 127.0.0.1:9080" "SocksPort rooye loopback"
assert_contains "$OUT" "84.200.1.5" "exit-e pak (risk=0) entekhab shod"
IP_FIXED=$(awk '/^ExitNodes/ {print}' "$CONF")
assert_contains "$IP_FIXED" '$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' "fingerprint-e CleanExit pin shod"
assert_eq "$(state_get DE 9080 exit_ip)" "84.200.1.5" "state: IP-e sabet"
assert_eq "$(cat "$DATA_DIR/DE_9080/last_ip.txt" 2>/dev/null)" "84.200.1.5" "last_ip.txt ham IP-e sabet"
assert_contains "$OUT" "Fixed IP verified" "verify-e 3-dar-khasti gozasht"

echo "── E2E 2: IP digar avaz nemishavad ────────────────────────────────────"
DISTINCT=""
for i in 1 2 3 4 5; do
    r=$(probe_through 9080) || continue
    DISTINCT+=" ${r% *}"
done
assert_eq "$(tr ' ' '\n' <<< "$DISTINCT" | sort -u | grep -c .)" "1" "5 darkhast = 1 IP (ghabl az in har darkhast IP avaz mishod)"
assert_eq "$(tr ' ' '\n' <<< "$DISTINCT" | grep -m1 .)" "84.200.1.5" "hamoon IP-e pin shode"

echo "── E2E 3: mode-e pool (2 relay) ───────────────────────────────────────"
PIN_MODE=pool; PIN_POOL_SIZE=2
pin_node DE Germany 9080 > /dev/null 2>&1
TORRC2=$(cat "$CONF")
FPS=$(sed -n 's/^ExitNodes //p' "$CONF" | tr ',' '\n' | wc -l)
assert_eq "$FPS" "2" "do fingerprint dar ExitNodes"
assert_contains "$TORRC2" '$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' "pin-e avval (pak-tarin)"
assert_contains "$TORRC2" '$9454F82D47EBA0CB0C2A4BFE7966181DBF108147' "pin-e dovom az /24-e digar (F3Netze)"
D2=""
for i in 1 2 3 4 5 6; do r=$(probe_through 9080) || continue; D2+=" ${r% *}"; done
C2=$(tr ' ' '\n' <<< "$D2" | sort -u | grep -c .)
assert_eq "$C2" "2" "IP-ha faghat az beyn-e 2 relay-e pin shode charkhesh mikonand (na 50 ta)"
PIN_MODE=fixed; PIN_POOL_SIZE=1

echo "── E2E 4: marg-e relay -> auto-heal pin-e jadid mizanad ───────────────"
pin_node DE Germany 9080 > /dev/null 2>&1
assert_eq "$(state_get DE 9080 exit_ip)" "84.200.1.5" "ghabl az marg: relay-e pak"
touch "$SIM_DIR/dead/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
HEAL=$( TA_BASE_DIR="$BASE_DIR" TA_DATA_DIR="$DATA_DIR" TA_STATE_DIR="$STATE_DIR" TA_CACHE_DIR="$CACHE_DIR" \
        SIM_DIR="$SIM_DIR" PATH="$SIM/bin:$PATH" bash -c 'source "$1"; dnsbl_hit() { return 1; }; measure_exit_speed() { fake_measure_exit_speed "$@"; }; main --auto-heal' _ "$ROOT/bash.sh" 2>&1 )
NEW_IP=$(state_get DE 9080 exit_ip)
NEW_LINE=$(sed -n 's/^ExitNodes //p' "$CONF")
assert_eq "$NEW_IP" "185.220.100.242" "auto-heal behtarin relay-e zende ra pin kard"
assert_contains "$NEW_LINE" '9454F82D47EBA0CB0C2A4BFE7966181DBF108147' "torrc ba fingerprint-e jadid neveshte shod"
case "$NEW_LINE" in
    *AAAAAAAA*) bad_case "pin-e morde hazf shod" "$NEW_LINE" "bedoone AAAA" ;;
    *) ok_case "pin-e morde hazf shod" ;;
esac
assert_contains "$HEAL" "zende nist" "auto-heal elat ra gozaresh kard"

echo "── E2E 5: salamat pas az heals ────────────────────────────────────────"
R=$(probe_through 9080)
assert_eq "${R% *}" "185.220.100.242" "node ba pin-e jadid javab midahad"
HEAL2=$( TA_BASE_DIR="$BASE_DIR" TA_DATA_DIR="$DATA_DIR" TA_STATE_DIR="$STATE_DIR" TA_CACHE_DIR="$CACHE_DIR" \
         SIM_DIR="$SIM_DIR" PATH="$SIM/bin:$PATH" bash -c 'source "$1"; dnsbl_hit() { return 1; }; measure_exit_speed() { fake_measure_exit_speed "$@"; }; main --auto-heal' _ "$ROOT/bash.sh" 2>&1 )
assert_eq "$HEAL2" "" "heal-e dovom hich kari nemikonad (salem ast)"

echo "── E2E 6: unpin (bargasht be halat-e keshvari) ────────────────────────"
unpin_node DE 9080 > /dev/null 2>&1
assert_contains "$(cat "$CONF")" 'ExitNodes {de}' "torrc be {de} bargasht"
[ -f "$(node_state DE 9080)" ] && bad_case "state-e pin hazf shod" "exists" "removed" || ok_case "state-e pin hazf shod"

echo
echo "── E2E 7: doctor — hamin moshkel-e check-host/ipleak ──────────────────"
# node-e bi-pin (mesl-e V4.5): bayad CHURNING bashad va chand IP bedahad
write_torrc DE 9080 "ExitNodes {de}"
start_node DE 9080
wait_socks 9080 20 > /dev/null
DOC1=$(cmd_doctor 2>&1)
assert_contains "$DOC1" "CHURNING" "node-e bi-pin = CHURNING (IP tab-e circuit avaz mishavad)"
M1=$(distinct_probes 9080 6)
COUNT1=$(tr ' ' '\n' <<< "$M1" | grep -c .)
if [ "$COUNT1" -ge 2 ]; then ok_case "doctor chand IP-e motafavet did ($COUNT1)"; else bad_case "doctor chand IP did" "$M1" ">=2 IP"; fi
assert_contains "$DOC1" "F3Netze" "esm-e relay-e har IP neshan dade mishavad"

# ba'd az pin: bayad FIXED bashad
pin_node DE Germany 9080 > /dev/null 2>&1
DOC2=$(cmd_doctor 2>&1)
assert_contains "$DOC2" "FIXED" "ba'd az pin = FIXED"
M2=$(distinct_probes 9080 6)
assert_eq "$(tr ' ' '\n' <<< "$M2" | grep -c .)" "1" "doctor ham faghat yek IP mibinad"
V=$(cmd_verify DE 2>&1)
assert_contains "$V" "FIXED" "--verify ham FIXED midahad"
printf '══════════════════════════════════════════════════════════════════════\n'
printf '  E2E PASS: \033[1;32m%d\033[0m   FAIL: \033[1;31m%d\033[0m\n' "$PASS" "$FAIL"

printf '══════════════════════════════════════════════════════════════════════\n'
[ "$FAIL" -eq 0 ] || exit 1
