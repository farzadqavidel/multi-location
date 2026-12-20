#!/usr/bin/env bash
# Test-ha-ye tor-automate (bedoone tor, bedoone root, bedoone shabake).
# shellcheck disable=SC2034  # variable-ha dar shesh-e sourced estefade mishavand
# Ejra: bash tests/run-tests.sh
set -uo pipefail
# shellcheck disable=SC2034  # variable-ha dar shesh-e sourced estefade mishavand

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(dirname "$HERE")
# shellcheck source=/dev/null
source "$ROOT/tor-automate.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

BASE_DIR="$TMP/etc"
DATA_DIR="$TMP/data"
STATE_DIR="$BASE_DIR/state"
CACHE_DIR="$BASE_DIR/cache"
SETTINGS_FILE="$BASE_DIR/settings.conf"
mkdir -p "$STATE_DIR" "$CACHE_DIR" "$DATA_DIR"

PASS=0; FAIL=0
ok_case()   { PASS=$((PASS+1)); printf '  \033[1;32m✔\033[0m %s\n' "$1"; }
bad_case()  { FAIL=$((FAIL+1)); printf '  \033[1;31m✘\033[0m %s\n    got : %.160s\n    want: %s\n' "$1" "$2" "$3"; }
assert_eq()       { [ "$1" = "$2" ] && ok_case "$3" || bad_case "$3" "$1" "$2"; }
assert_ne()       { [ "$1" != "$2" ] && ok_case "$3" || bad_case "$3" "$1" "!= $2"; }
assert_contains() { case "$1" in *"$2"*) ok_case "$3" ;; *) bad_case "$3" "$1" "*$2*" ;; esac; }
assert_absent()   { case "$1" in *"$2"*) bad_case "$3" "$1" "no *$2*" ;; *) ok_case "$3" ;; esac; }
assert_gt()       { [ "$1" -gt "$2" ] && ok_case "$3" || bad_case "$3" "$1" "> $2"; }

FIX="$HERE/fixtures"
POOL_NL="$FIX/onionoo_nl.json"
SFS_LISTED=$(cat "$FIX/sfs_listed.json")
SFS_CLEAN=$(cat "$FIX/sfs_clean.json")

echo "── 1. torrc / exit line ───────────────────────────────────────────────"
TORRC=$(render_torrc 9080 'ExitNodes $ABC' '127.0.0.1' /var/lib/tor/x)
assert_contains "$TORRC" "SocksPort 127.0.0.1:9080 IsolateSOCKSAuth" "SocksPort loopback + isolation"
assert_contains "$TORRC" 'ExitNodes $ABC' "exit line dakhel-e torrc"
assert_contains "$TORRC" "StrictNodes 1" "StrictNodes 1"
assert_contains "$TORRC" "ClientUseIPv6 0" "IPv6 baste (jelo-giri az leak)"
assert_contains "$TORRC" "MaxCircuitDirtiness" "circuit dirness tanzim shode"

assert_eq "$(exit_line_for_fps 'AAAA')" 'ExitNodes $AAAA' "yek fingerprint"
assert_eq "$(exit_line_for_fps 'AAAA,BBBB')" 'ExitNodes $AAAA,$BBBB' "do fingerprint"
assert_eq "$(exit_line_for_fps '')" 'ExitNodes ' "khali"

echo "── 2. relay pool (Onionoo) ────────────────────────────────────────────"
ROWS=$(pool_rows "$POOL_NL")
assert_eq "$(wc -l <<< "$ROWS")" "12" "12 relay az fixture"
assert_eq "$(awk -F'\t' '{print NF}' <<< "$ROWS" | sort -u)" "6" "6 sotoon dar har radif"
assert_eq "$(relay_fp_for_ip "$POOL_NL" 45.66.35.42)" "00D7DD264C9506D876B69ABD3785E3E5D05B4530" "IP -> fingerprint"

BADEXIT_JSON='{"relays":[{"fingerprint":"AAAA","nickname":"BAD","or_addresses":["9.9.9.9:443"],"exit_addresses":["9.9.9.9"],"flags":["Running","Exit","BadExit"],"consensus_weight":999,"last_restarted":"2025-01-01 00:00:00"},{"fingerprint":"BBBB","nickname":"GOOD","or_addresses":["8.8.8.8:443"],"flags":["Running","Exit","Fast"],"consensus_weight":10,"last_restarted":"2025-01-01 00:00:00"}]}'
echo "$BADEXIT_JSON" > "$TMP/badexit.json"
ROWS2=$(pool_rows "$TMP/badexit.json")
assert_absent "$ROWS2" "AAAA" "relay-e BadExit hazf mishavad"
assert_contains "$ROWS2" "8.8.8.8" "or_addresses fallback baraye exit IP"
assert_eq "$(relay_fp_for_ip "$TMP/badexit.json" 8.8.8.8)" "BBBB" "IP az or_addresses -> fingerprint"
UP=$(pool_rows "$TMP/badexit.json" | awk -F'\t' '$1 == "BBBB" { print $5 }')
assert_gt "${UP:-0}" "1000" "uptime az tarikh-e 'YYYY-MM-DD HH:MM:SS' dorost parse mishavad"

echo "── 3. risk / score ────────────────────────────────────────────────────"
assert_eq "$(rev_ip 1.2.3.4)" "4.3.2.1" "rev_ip baraye DNSBL"

# stub kardan-e manabe'-e shabake
curl_stub_sfs() { echo "$SFS_LISTED"; }
sfs_for_clean() { echo "$SFS_CLEAN"; }
dnsbl_none()    { return 1; }
dnsbl_hit_all() { return 0; }

curl() { "$@" > /dev/null 2>&1; }
sfs_switch() { :; }
redefine_curl() {
    # shellcheck disable=SC2317
    eval 'curl() { echo "$2" ; }'
}

# risk baraye IP-e torexit-listed (conf 98.53, torn 1, freq 302) => 29+10 = 39
R_LISTED=$( SFS_STUB="$SFS_LISTED"; curl() { printf '%s' "$SFS_STUB"; }; export -f curl 2>/dev/null; dnsbl_hit() { return 1; }; risk_of_ip 185.220.100.242 )
assert_eq "$R_LISTED" "39" "risk-e relay-e Tor-e list-shode = 39"
# risk baraye IP-e spam-listed (conf 84.75, torexit 0, freq 25) => 67
R_CLEAN=$( SFS_STUB="$SFS_CLEAN"; curl() { printf '%s' "$SFS_STUB"; }; dnsbl_hit() { return 1; }; risk_of_ip 31.25.11.143 )
assert_eq "$R_CLEAN" "67" "risk-e IP-e spam-listed = 67"
# risk-e nashnakhte
R_UNKNOWN=$( curl() { return 22; }; dnsbl_hit() { return 1; }; risk_of_ip 7.7.7.7 )
assert_eq "$R_UNKNOWN" "5" "risk-e nashnakhte = 5"
# DNSBL + jarime
R_DNSBL=$( SFS_STUB="$SFS_LISTED"; curl() { printf '%s' "$SFS_STUB"; }; dnsbl_hit() { return 0; }; risk_of_ip 185.220.100.242 )
assert_eq "$R_DNSBL" "64" "DNSBL +25 ezafe mikonad"

S_GOOD=$(score_exit 10 200 200000 1000)
S_BAD=$(score_exit 60 900 5000 1)
assert_gt "$S_GOOD" "$S_BAD" "score-e exit-e salem bishtar ast"
S_FAST=$(score_exit 30 100 50000 100)
S_SLOW=$(score_exit 30 900 50000 100)
assert_gt "$S_FAST" "$S_SLOW" "latency-e kamtar score-e bishtar"

echo "── 4. state (pin) ─────────────────────────────────────────────────────"
state_write "DE" 9080 "1.2.3.4" 25 88 'ExitNodes $AAAA' "AAAA,BBBB" "relayX"
assert_eq "$(state_get DE 9080 exit_ip)" "1.2.3.4" "exit_ip zakhire shod"
assert_eq "$(state_get DE 9080 fingerprints)" "AAAA,BBBB" "fingerprint-ha array shod"
assert_eq "$(state_get DE 9080 mode)" "$PIN_MODE" "mode zakhire shod"
assert_eq "$(state_get DE 9080 absent_key)" "" "kelid-e naboode khali barmigardad"
assert_eq "$(exit_line_for_fps "$(state_get DE 9080 fingerprints)")" \
          'ExitNodes $AAAA,$BBBB' "baz-sazi-e ExitNodes az state"

echo "── 5. sample / verify ─────────────────────────────────────────────────"
probe_script() {  # $1 = file ba radif-haye "ip latency"
    local f=$1 n
    n=$(cat "$f.count" 2>/dev/null || echo 0)
    sed -n "$((n + 1))p" "$f" 2>/dev/null || true
    echo $((n + 1)) > "$f.count"
}
printf '%s\n' "1.1.1.1 100" "1.1.1.1 110" "2.2.2.2 120" > "$TMP/seq1"
probe_through() { probe_script "$TMP/seq1"; }
SAMPLES=$(sample_exits 9080 3)
assert_eq "$(wc -l <<< "$SAMPLES")" "2" "sample-ha dedupe mishavand"

probe_through() { echo "5.5.5.5 200"; }
verify_fixed 9080 5.5.5.5 && V_SAME=yes || V_SAME=no
assert_eq "$V_SAME" "yes" "verify: IP-e sabet ta'id"
probe_through() { echo "$((6 + RANDOM % 2)).6.6.6 200"; }
verify_fixed 9080 5.5.5.5 && V_DIFF=yes || V_DIFF=no
assert_eq "$V_DIFF" "no" "verify: IP-e motaghayer rad mishavad"

echo "── 6. choose_best_exit ────────────────────────────────────────────────"
# probe: 3 exit az fixture, yeki /24-e motafavet
printf '%s\n' "192.42.116.43 300" "192.42.116.66 310" "45.66.35.42 200" > "$TMP/seq2"
probe_through() { probe_script "$TMP/seq2"; }
risk_of_ip() { case "$1" in 45.66.35.42) echo 20 ;; *) echo 30 ;; esac; }
onionoo_file() { echo "$POOL_NL"; }
pool_fetch() { echo "$POOL_NL"; }
RANKED=$(choose_best_exit NL 9094 3 2>/dev/null)
BEST_IP=$(head -n 1 <<< "$RANKED" | cut -f2)
assert_eq "$BEST_IP" "45.66.35.42" "behtarin exit entekhab shod (risk-e kamtar)"
assert_eq "$(head -n 1 <<< "$RANKED" | cut -f3)" "00D7DD264C9506D876B69ABD3785E3E5D05B4530" "fingerprint-e hamin IP"
assert_eq "$(wc -l <<< "$RANKED")" "3" "hame-ye exit-ha rank shodand"

# tanavvo'-e /24: do IP-e ham-/24 nabayad har do pin beshavand
RANKED2='41	1.2.3.10	FP_A	30	100	relayA	50000	100	1.2.3
40	1.2.3.11	FP_B	30	100	relayB	50000	100	1.2.3
36	9.9.9.10	FP_C	30	100	relayC	20000	100	9.9.9'
PICKS2=$(select_pins "$RANKED2" 2)
assert_eq "$(cut -d'|' -f2 <<< "$PICKS2" | paste -sd, -)" "FP_A,FP_C" "pin-e 2: do /24-e motafavet"
assert_eq "$(select_pins "$RANKED2" 1 | cut -d'|' -f2)" "FP_A" "pin-e 1: behtarin score"
PICKS3=$(select_pins "$RANKED2" 3)
assert_eq "$(wc -l <<< "$PICKS3")" "3" "pin-e 3: ba baghiye por mishavad"
assert_eq "$(select_pins "$RANKED2" 2 | cut -d'|' -f3 | paste -sd, -)" "1.2.3.10,9.9.9.10" "IP-ha hamrah-e fingerprint"

echo "── 7. hazf-e panel integration ────────────────────────────────────────"
SRC=$(cat "$ROOT/tor-automate.sh")
assert_absent "$SRC" "api/admin/token" "API-e login-e panel hazf shod"
assert_absent "$SRC" "api/hosts" "API-e hosts hazf shod"
assert_absent "$SRC" "panel_batch_create" "tabe'-e panel_batch_create hazf shod"
assert_absent "$SRC" "PANEL_CONF" "cache-e panel hazf shod"
assert_absent "$SRC" "cores" "API-e cores hazf shod"
assert_absent "$SRC" "clone_inbound_json" "dastkari-e inbounds hazf shod"
assert_absent "$SRC" "Authorization: Bearer" "auth-e panel hazf shod"
assert_absent "$SRC" "curl -X PUT" "upload-e core be panel hazf shod"
assert_contains "$SRC" "purge_legacy_panel_files" "pak-kardan-e baghimande-ha-ye ghadimi vojud darad"

echo "── 8. sakht-e menu / jadval ───────────────────────────────────────────"
assert_eq "${#NODES[@]}" "50" "50 keshvar"
assert_eq "${#ORDER[@]}" "50" "50 index"
PORTS=$(for i in "${ORDER[@]}"; do IFS=':' read -r _ _ p <<< "${NODES[$i]}"; echo "$p"; done | sort -u | wc -l)
assert_eq "$PORTS" "50" "port-ha yekta hastand"
assert_eq "$(for i in "${ORDER[@]}"; do IFS=':' read -r c _ _ <<< "${NODES[$i]}"; echo -n "${c} "; done | wc -w)" "50" "har node code-e keshvar darad"

echo "── 8b. doctor: hokm-e vaziyat-e exit ─────────────────────────────────"
assert_eq "$(classify_exit_state '$FP1' '1.1.1.1' '1.1.1.1')" "FIXED" "pin + yek IP + match state = FIXED"
assert_eq "$(classify_exit_state '$FP1' '' '1.1.1.1')" "FIXED" "pin + yek IP bedoone state = FIXED"
assert_eq "$(classify_exit_state '{sg}' '1.1.1.1' '1.1.1.1 2.2.2.2')" "CHURNING" "bi-pin = CHURNING"
assert_eq "$(classify_exit_state '{sg}' '1.1.1.1' '1.1.1.1')" "CHURNING" "bi-pin hatta ba yek IP = CHURNING"
assert_eq "$(classify_exit_state '$FP1' '1.1.1.1' '1.1.1.1 2.2.2.2')" "MISMATCH" "pin + chand IP = MISMATCH"
assert_eq "$(classify_exit_state '$FP1' '9.9.9.9' '1.1.1.1')" "MISMATCH" "pin + IP-e digar az state = MISMATCH"
assert_eq "$(classify_exit_state '$FP1' '1.1.1.1' '')" "BROKEN" "bedoone javab = BROKEN"
assert_eq "$(classify_exit_state '{sg}' '' '  ')" "BROKEN" "fasele-ha = BROKEN"

printf '%s\n' "7.7.7.7 10" "7.7.7.7 12" "8.8.8.8 15" > "$TMP/seq4"
probe_through() { probe_script "$TMP/seq4"; }
assert_eq "$(distinct_probes 9080 3)" "7.7.7.7 8.8.8.8" "distinct_probes IP-haye yekta midahad"


echo "── 8c. wiring-e 3x-ui (--xui) ─────────────────────────────────────────"
BASE_REAL="$BASE_DIR"; BASE_DIR="$TMP/xui"; mkdir -p "$BASE_DIR"
printf 'SocksPort 127.0.0.1:9088\nExitNodes $ABC\n' > "$BASE_DIR/node_SG_9088.conf"
printf 'SocksPort 127.0.0.1:9101\nExitNodes {au}\n' > "$BASE_DIR/node_AU_9101.conf"
probe_through() { echo "9.9.9.9 30"; }
XUI=$(cmd_xui 2>/dev/null)
assert_contains "$XUI" '"address": "127.0.0.1"' "outbound address = 127.0.0.1"
assert_contains "$XUI" '"port": 9088' "port-e SG joda az address"
assert_contains "$XUI" '"tag": "SG-socks"' "tag-e outbound"
assert_contains "$XUI" '"outboundTag": "SG-socks"' "routing rule be hamin outbound"
assert_contains "$XUI" 'inbound-SG' "placeholder-e inbound tag"
assert_contains "$XUI" '9.9.9.9' "probe-e socks port neshan dade mishavad"
# JSON-e chap shode bayad mo'tabar bashe
OB=$(printf '%s\n' "$XUI" | awk '/^\[$/{f=1} f{print} f && /^\]$/{exit}')
printf '%s' "$OB" | jq -e '.[0].settings.servers[0].address == "127.0.0.1"' > /dev/null 2>&1 \
    && ok_case "JSON-e outbound-ha mo'tebar ast" || bad_case "JSON-e outbound-ha" "invalid" "valid JSON"
BASE_DIR="$BASE_REAL"

echo "── 9. CLI ─────────────────────────────────────────────────────────────"
VERIF=$(bash "$ROOT/tor-automate.sh" --verify SG 2>&1)
assert_contains "$VERIF" "root" "--verify bedoone root error-e vazeh midahad"
HELP=$(bash "$ROOT/tor-automate.sh" --help)
assert_contains "$HELP" "--pin" "--help kar mikonad"
assert_contains "$HELP" "--doctor" "--help doctor ra neshan midahad"
STATUS=$(BASE_DIR="$TMP/etc" bash "$ROOT/tor-automate.sh" --status 2>&1)
assert_contains "$STATUS" "Fixed IP" "--status jadval midahad"
HEAL=$( TA_BASE_DIR="$TMP/etc" TA_DATA_DIR="$TMP/data" TA_STATE_DIR="$TMP/etc/state" bash "$ROOT/tor-automate.sh" --auto-heal 2>&1 )
assert_eq "$?" "0" "--auto-heal bedoone node crash nemikonad"
assert_eq "$HEAL" "" "--auto-heal bedoone node chizi chap nemikonad"
BADPIN=$(bash "$ROOT/tor-automate.sh" --pin XX 2>&1)
assert_contains "$BADPIN" "poshtibani nemishavad" "--pin ba code-e eshtebah error midahad"

echo
printf '══════════════════════════════════════════════════════════════════════\n'
printf '  PASS: \033[1;32m%d\033[0m   FAIL: \033[1;31m%d\033[0m\n' "$PASS" "$FAIL"
printf '══════════════════════════════════════════════════════════════════════\n'
[ "$FAIL" -eq 0 ] || exit 1
