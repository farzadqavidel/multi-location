#!/usr/bin/env bash
# MIT License
#
# Copyright (c) 2026 petrovveaceslav43-pixel
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
#
# node-app (Fixed-Exit Edition)
#
# Taghirat-e asli nesbat be V4.5:
#   - Legacy panel integration was removed; the optional 3x-ui manager is defined below.
#   - Har node dige IP-e "shansi" nemigirad: yek relay-e Tor-e movaf-egh entekhab,
#     test, va ba fingerprint PIN mishavad (ExitNodes $FP + StrictNodes 1) ta IP sabet bemoonad.
#   - Entekhab-e relay ba "quality score" ast: risk (stopforumspam / DNSBL) + flags-e Tor
#     (Fast/Stable, BadExit) + consensus weight + bandwidth + first_seen + latency/throughput.
#   - Discovery yeksan-e isolated Tor ast; probes-e sabok rooye hamin Tor reuse mishavad
#     va deep-test faghat baraye finalist-ha-ye mahduad ejra mishavad.
#   - Auto-heal dige kur-kurane restart nemikonad; aval state-e pin ra check mikonad.

# ================= COLORS =================
RED='\033[1;31m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
BLUE='\033[1;34m'
MAGENTA='\033[1;35m'
CYAN='\033[1;36m'
WHITE='\033[1;37m'
NC='\033[0m'

# ================= UNIFIED UI (matches main menu) =================
# Every screen uses these helpers so styling stays consistent with the main
# menu: MAGENTA box header (draw_header), CYAN [n] » choices, BLUE separators.
UI_SEP='──────────────────────────────────────────────────────────────────────'
ui_sep()   { echo -e "${BLUE}${UI_SEP}${NC}"; }
ui_title() { echo -e "${CYAN}» $*${NC}"; }
ui_choice(){ local n=$1; shift; printf "  ${CYAN}[%s]${NC} ${WHITE}»${NC} %s\n" "$n" "$*"; }
ui_status(){ printf "   ${WHITE}%s:${NC} ${CYAN}%s${NC}\n" "$1" "$2"; }
ui_note()  { echo -e "${YELLOW}$*${NC}"; }
ui_prompt(){ printf "${WHITE}%s${NC} " "$*"; }
# ================= PATHS =================
# ghabele taghir ba env baraye test-ha (TA_*):
BASE_DIR="${TA_BASE_DIR:-/etc/tor/t_sin_nodes}"
DATA_DIR="${TA_DATA_DIR:-/var/lib/tor/t_sin_nodes}"
STATE_DIR="${TA_STATE_DIR:-$BASE_DIR/state}"
CACHE_DIR="${TA_CACHE_DIR:-$BASE_DIR/cache}"
SETTINGS_FILE="${TA_SETTINGS_FILE:-$BASE_DIR/settings.conf}"

# ================= TUNABLES (ghabele taghir az menu 9) =================
# SOCKS_BIND: 127.0.0.1 = amn-tarin (faghat khode server). Age core-e panel rooye
# server-e digar ast, inja IP-e an server ra bezarid va firewall ra mahdud konid.
SOCKS_BIND="${SOCKS_BIND:-127.0.0.1}"
PIN_MODE="${PIN_MODE:-fixed}"          # fixed = yek relay-e sabet | pool = chand relay
PIN_POOL_SIZE="${PIN_POOL_SIZE:-1}"    # dar mode-e fixed = 1, dar mode-e pool = 2..4
SPEED_SEARCH_CANDIDATES="${SPEED_SEARCH_CANDIDATES:-2}"  # Deep-test finalists (1..6; small fallback window)
PROBE_SAMPLES="${PROBE_SAMPLES:-12}"   # Maximum initial probes; stops early with enough unique IPs
LIGHTWEIGHT_PROBES="${LIGHTWEIGHT_PROBES:-5}" # Probes on one reused Tor before deep tests
PROBE_STOP_UNIQUE="${PROBE_STOP_UNIQUE:-2}" # Stop sampling after this many distinct observed IPs
PROBE_STALL_LIMIT="${PROBE_STALL_LIMIT:-3}" # Stop after this many probes with no new distinct IP
RISK_MAX="${RISK_MAX:-50}"             # had-e ghabool-e risk (0..100, kamtar = behtar)
CANDIDATES="${CANDIDATES:-40}"         # chand relay az Onionoo barresi beshavad
MAX_CIRCUIT_DIRTINESS="${MAX_CIRCUIT_DIRTINESS:-43200}"
PROBE_TIMEOUT="${PROBE_TIMEOUT:-20}"
ONIONOO="${ONIONOO:-https://onionoo.torproject.org/details}"
SFS_API="${SFS_API:-https://api.stopforumspam.com/api}"
IPECHO="${IPECHO:-https://api.ipify.org}"
POOL_TTL="${POOL_TTL:-3600}"

# Format: "CountryCode : CountryName : TorPort"
declare -A NODES=(
    [01]="DE:Germany:9080" [02]="TR:Turkey:9081" [03]="US:United States:9082"
    [04]="FR:France:9083" [05]="AT:Austria:9084" [06]="BE:Belgium:9085"
    [07]="RO:Romania:9086" [08]="CA:Canada:9087" [09]="SG:Singapore:9088"
    [10]="JP:Japan:9089" [11]="IE:Ireland:9090" [12]="FI:Finland:9091"
    [13]="ES:Spain:9092" [14]="PL:Poland:9093" [15]="NL:Netherlands:9094"
    [16]="IT:Italy:9095" [17]="CH:Switzerland:9096" [18]="SE:Sweden:9097"
    [19]="NO:Norway:9098" [20]="DK:Denmark:9099" [21]="IS:Iceland:9100"
    [22]="AU:Australia:9101" [23]="IN:India:9102" [24]="HK:Hong Kong:9103"
    [25]="UA:Ukraine:9104" [26]="CZ:Czech Republic:9105" [27]="KR:South Korea:9106"
    [28]="ZA:South Africa:9107" [29]="MX:Mexico:9108" [30]="MY:Malaysia:9109"
    [31]="AZ:Azerbaijan:9110" [32]="CY:Cyprus:9111" [33]="GR:Greece:9112"
    [34]="PT:Portugal:9113" [35]="HU:Hungary:9114" [36]="LU:Luxembourg:9115"
    [37]="GB:United Kingdom:9116" [38]="AR:Argentina:9117" [39]="TW:Taiwan:9118"
    [40]="BG:Bulgaria:9119" [41]="IL:Israel:9120" [42]="MD:Moldova:9121"
    [43]="RU:Russia:9122" [44]="CL:Chile:9123" [45]="CR:Costa Rica:9124"
    [46]="VN:Vietnam:9125" [47]="ID:Indonesia:9126" [48]="SC:Seychelles:9127"
    [49]="HR:Croatia:9128" [50]="TN:Tunisia:9129"
)

declare -A EMOJIS=(
    [DE]="🇩🇪" [TR]="🇹🇷" [US]="🇺🇸" [FR]="🇫🇷" [AT]="🇦🇹" [BE]="🇧🇪"
    [RO]="🇷🇴" [CA]="🇨🇦" [SG]="🇸🇬" [JP]="🇯🇵" [IE]="🇮🇪" [FI]="🇫🇮"
    [ES]="🇪🇸" [PL]="🇵🇱" [NL]="🇳🇱" [IT]="🇮🇹" [CH]="🇨🇭" [SE]="🇸🇪"
    [NO]="🇳🇴" [DK]="🇩🇰" [IS]="🇮🇸" [AU]="🇦🇺" [IN]="🇮🇳" [HK]="🇭🇰"
    [UA]="🇺🇦" [CZ]="🇨🇿" [KR]="🇰🇷" [ZA]="🇿🇦" [MX]="🇲🇽" [MY]="🇲🇾"
    [AZ]="🇦🇿" [CY]="🇨🇾" [GR]="🇬🇷" [PT]="🇵🇹" [HU]="🇭🇺" [LU]="🇱🇺"
    [GB]="🇬🇧" [AR]="🇦🇷" [TW]="🇹🇼" [BG]="🇧🇬" [IL]="🇮🇱" [MD]="🇲🇩"
    [RU]="🇷🇺" [CL]="🇨🇱" [CR]="🇨🇷" [VN]="🇻🇳" [ID]="🇮🇩" [SC]="🇸🇨"
    [HR]="🇭🇷" [TN]="🇹🇳"
)

ORDER=()
for _i in $(seq -w 1 50); do ORDER+=("$_i"); done

# ================= SMALL HELPERS =================
log()  { echo -e "${CYAN}[*]${NC} $*" >&2; }
ok()   { echo -e "${GREEN}[+]${NC} $*" >&2; }
warn() { echo -e "${YELLOW}[!]${NC} $*" >&2; }
err()  { echo -e "${RED}[-]${NC} $*" >&2; }

have() { command -v "$1" > /dev/null 2>&1; }

check_root() {
    if [ "${EUID}" -ne 0 ]; then
        err "Error: Please run as root (sudo)."
        exit 1
    fi
}

tor_user() {
    if id -u debian-tor > /dev/null 2>&1; then echo "debian-tor"
    elif id -u tor > /dev/null 2>&1; then echo "tor"
    else echo "$(id -un)"; fi
}

node_conf()    { echo "$BASE_DIR/node_${1}_${2}.conf"; }
node_datadir() { echo "$DATA_DIR/${1}_${2}"; }
node_ipfile()  { echo "$DATA_DIR/${1}_${2}/last_ip.txt"; }
node_state()   { echo "$STATE_DIR/node_${1}_${2}.json"; }

load_settings() {
    [ -f "$SETTINGS_FILE" ] || return 0
    # shellcheck disable=SC1090
    source "$SETTINGS_FILE" 2>/dev/null || true
    [[ "$PIN_POOL_SIZE" =~ ^[0-9]+$ ]] || PIN_POOL_SIZE=1
    [ "$PIN_POOL_SIZE" -gt 4 ] && PIN_POOL_SIZE=4
    [[ "$RISK_MAX" =~ ^[0-9]+$ ]] || RISK_MAX=50
    [ "$RISK_MAX" -gt 100 ] && RISK_MAX=100
    [[ "$PROBE_SAMPLES" =~ ^[1-9][0-9]*$ ]] || PROBE_SAMPLES=12
    [[ "$PROBE_STOP_UNIQUE" =~ ^[1-9][0-9]*$ ]] || PROBE_STOP_UNIQUE=2
    [[ "$PROBE_STALL_LIMIT" =~ ^[1-9][0-9]*$ ]] || PROBE_STALL_LIMIT=3
    [[ "$CANDIDATES" =~ ^[1-9][0-9]*$ ]] || CANDIDATES=40
    [ "$CANDIDATES" -gt 200 ] && CANDIDATES=200
    [[ "$SPEED_SEARCH_CANDIDATES" =~ ^[1-6]$ ]] || SPEED_SEARCH_CANDIDATES=2
    [[ "$LIGHTWEIGHT_PROBES" =~ ^[1-9][0-9]*$ ]] || LIGHTWEIGHT_PROBES=5
    [ "$PIN_MODE" = "pool" ] && [ "$PIN_POOL_SIZE" -lt 2 ] && PIN_POOL_SIZE=2
    [ "$PIN_MODE" = "fixed" ] && PIN_POOL_SIZE=1
    return 0
}

save_settings() {
    mkdir -p "$BASE_DIR"
    {
        echo "SOCKS_BIND=\"$SOCKS_BIND\""
        echo "PIN_MODE=\"$PIN_MODE\""
        echo "PIN_POOL_SIZE=$PIN_POOL_SIZE"
        echo "RISK_MAX=$RISK_MAX"
        echo "PROBE_SAMPLES=$PROBE_SAMPLES"
        echo "PROBE_STOP_UNIQUE=$PROBE_STOP_UNIQUE"
        echo "PROBE_STALL_LIMIT=$PROBE_STALL_LIMIT"
        echo "CANDIDATES=$CANDIDATES"
        echo "SPEED_SEARCH_CANDIDATES=$SPEED_SEARCH_CANDIDATES"
        echo "LIGHTWEIGHT_PROBES=$LIGHTWEIGHT_PROBES"
        echo "MAX_CIRCUIT_DIRTINESS=$MAX_CIRCUIT_DIRTINESS"
    } > "$SETTINGS_FILE"
    chmod 600 "$SETTINGS_FILE"
}

# ================= ONIONOO / RELAY POOL =================
# Pool-e exit-ha-ye yek keshvar ra migirad va cache mikonad (jq lazem ast).
pool_fetch() {
    local code=${1^^}
    local cache="$CACHE_DIR/pool_${code}.json" stamp="$CACHE_DIR/pool_${code}.stamp"
    local cache_version=3 stamp_value='' stamp_ts=0 age=0
    mkdir -p "$CACHE_DIR"
    if [ -s "$cache" ] && [ -f "$stamp" ]; then
        stamp_value=$(cat "$stamp" 2>/dev/null)
        stamp_ts=${stamp_value##* }
        [[ "$stamp_ts" =~ ^[0-9]+$ ]] || stamp_ts=0
        age=$(( $(date +%s) - stamp_ts ))
        # Versioned stamps prevent an old, unfiltered pool from being used.
        if [ "${stamp_value%% *}" = "$cache_version" ] && [ "$age" -lt "$POOL_TTL" ]; then
            echo "$cache"; return 0
        fi
    fi
    local url="${ONIONOO}?type=relay&country=${code,,}&running=true&flag=Exit&order=-consensus_weight"
    url="${url}&fields=nickname,fingerprint,or_addresses,exit_addresses,flags,running,consensus_weight,first_seen,last_restarted,observed_bandwidth,advertised_bandwidth,bandwidth_rate"
    if curl -fsS --max-time 40 "$url" -o "$cache.tmp" 2>/dev/null && jq -e '.relays | type == "array"' "$cache.tmp" > /dev/null 2>&1; then
        mv "$cache.tmp" "$cache"
        printf '%s %s\n' "$cache_version" "$(date +%s)" > "$stamp"
        echo "$cache"
        return 0
    fi
    rm -f "$cache.tmp"
    # Only a cache written by this version is safe for the quality pipeline.
    if [ -s "$cache" ] && [ "${stamp_value%% *}" = "$cache_version" ]; then
        warn "Onionoo javab nadad; cache-e ghadimi estefade shod."
        echo "$cache"; return 0
    fi
    return 1
}

# Eligible pool rows, sorted by consensus weight; TSV columns:
# fingerprint nickname exit_ip cw uptime_h flags bandwidth_kbps first_seen_age_h
pool_rows() {
    local file=$1
    jq -r '
        def ip4:
            ((.exit_addresses // []) | map(select(type == "string") | select(test("^[0-9.]+$"))) | .[0])
            // (((.or_addresses // []) | map(select(type == "string")) | .[0]) // "" | sub(":[0-9]+$"; ""))
            // "";
        def uptime_h:
            (try ((now - ((.last_restarted | sub(" "; "T")) + "Z" | fromdateiso8601)) / 3600 | floor) catch 0);
        def age_h:
            (try ((now - ((.first_seen | sub(" "; "T")) + "Z" | fromdateiso8601)) / 3600 | floor) catch 0);
        def bandwidth_kbps:
            # Onionoo details reports bytes/sec at the relay top level.
            # Keep a nested-object fallback for older cached/test documents.
            if .observed_bandwidth != null then (.observed_bandwidth / 1024 | floor)
            elif .advertised_bandwidth != null then (.advertised_bandwidth / 1024 | floor)
            elif .bandwidth_rate != null then (.bandwidth_rate / 1024 | floor)
            else (.bandwidth.observed // .bandwidth.total // .bandwidth.self // 0)
            end;
        .relays
        | map(
            select(.running == true or (.running == null and ((.flags // []) | index("Running") != null)))
            | select((.flags // []) | index("BadExit") == null)
            | select((.flags // []) | index("Fast") != null)
            | select((.flags // []) | index("Stable") != null)
          )
        | sort_by(.consensus_weight // 0) | reverse
        | .[]
        | [ .fingerprint, .nickname, (. | ip4), (.consensus_weight // 0 | tostring),
            (. | uptime_h | tostring), ((.flags // []) | join(",")),
            (. | bandwidth_kbps | tostring), (. | age_h | tostring) ]
        | @tsv
    ' "$file" 2>/dev/null
}

# IP-e khoroji ra be fingerprint tabdil mikonad (az pool-e hamin keshvar).
relay_fp_for_ip() {
    local file=$1 want=$2
    jq -r --arg ip "$want" '
        .relays[]
        | select(.running == true or (.running == null and ((.flags // []) | index("Running") != null)))
        | select((.flags // []) | index("BadExit") == null)
        | select((.flags // []) | index("Fast") != null)
        | select((.flags // []) | index("Stable") != null)
        | select(((.exit_addresses // []) | index($ip)) or (((.or_addresses // []) | join(" ")) | contains($ip + ":")))
        | .fingerprint' "$file" 2>/dev/null | head -n 1
}

relay_meta() {
    local file=$1 fp=$2
    pool_rows "$file" | awk -F'\t' -v fp="$fp" '$1 == fp { print; exit }'
}

# Aya relay hanuz zende ast? (baraye auto-heal-e pin)
relay_alive() {
    local fp=$1 resp
    resp=$(curl -fsS --max-time 25 "${ONIONOO}?type=relay&search=${fp}&fields=fingerprint,running,flags,exit_addresses" 2>/dev/null) || return 2
    jq -e '(.relays | type) == "array"' <<< "$resp" > /dev/null 2>&1 || return 2
    jq -e --arg fp "$fp" '
        (.relays // []) | map(select(.fingerprint == $fp)) | .[0]
        | (.running == true) and ((.flags // []) | index("BadExit") | not)
    ' <<< "$resp" > /dev/null 2>&1
}

# ================= REPUTATION / QUALITY =================
rev_ip() {
    local IFS=. o
    read -r -a o <<< "$1"
    echo "${o[3]}.${o[2]}.${o[1]}.${o[0]}"
}

dnsbl_hit() {
    local q=$1
    if have getent; then getent hosts "$q" > /dev/null 2>&1 && return 0; return 1; fi
    if have host; then host -W 3 "$q" > /dev/null 2>&1 && return 0; return 1; fi
    return 1
}

# risk: 0..100 (kamtar = behtar). Manba'-ha: stopforumspam + DNSBL-e spamcop.
# NOTE: api.ipapi.is dar tier-e majani "abuser_score" nemidahad; V4.5 hamoon ra parse
# mikard va hamishe "Clean" migereft. Inja az SFS estefade mishavad ke majani ast.
risk_of_ip() {
    local ip=$1 risk=0 json appears conf freq torexit
    json=$(curl -fsS --max-time 10 "${SFS_API}?ip=${ip}&f=json" 2>/dev/null)
    if [ -n "$json" ] && jq -e '.ip' <<< "$json" > /dev/null 2>&1; then
        appears=$(jq -r '.ip.appears // 0' <<< "$json")
        conf=$(jq -r '.ip.confidence // 0' <<< "$json")
        freq=$(jq -r '.ip.frequency // 0' <<< "$json")
        torexit=$(jq -r '.ip.torexit // 0' <<< "$json")
        conf=${conf%.*}
        [ -z "$conf" ] && conf=0
        if [ "$appears" = "1" ]; then
            if [ "$torexit" = "1" ]; then
                # ghabele entezar ast ke yek Tor exit dar SFS bashe -> jarime-ye kam
                risk=$(( risk + conf * 30 / 100 ))
            else
                risk=$(( risk + conf * 80 / 100 ))
            fi
            [ "${freq:-0}" -gt 200 ] && risk=$(( risk + 10 ))
        fi
    else
        risk=$(( risk + 5 ))   # manba'-e risk javab nadad -> ehtiyat
    fi
    if dnsbl_hit "$(rev_ip "$ip").bl.spamcop.net"; then risk=$(( risk + 25 )); fi
    [ "$risk" -gt 100 ] && risk=100
    echo "$risk"
}

# score: bishtar = behtar. Risk and measured latency dominate; consensus
# weight, observed bandwidth, first-seen age and measured throughput break ties.
# Optional arguments keep the original four-argument callers compatible.
score_exit() {
    local risk=${1:-100} latency_ms=${2:-500} cw=${3:-0} uptime_h=${4:-0}
    local bandwidth_kbps=${5:-0} age_h=${6:-$uptime_h} throughput_bps=${7:-0}
    local score stable_h cw_score bw_score stable_score latency_score throughput_score
    [[ "$risk" =~ ^[0-9]+$ ]] || risk=100
    [[ "$latency_ms" =~ ^[0-9]+$ ]] || latency_ms=500
    [[ "$cw" =~ ^[0-9]+$ ]] || cw=0
    [[ "$uptime_h" =~ ^-?[0-9]+$ ]] || uptime_h=0
    [[ "$age_h" =~ ^-?[0-9]+$ ]] || age_h=$uptime_h
    bandwidth_kbps=${bandwidth_kbps%.*}; throughput_bps=${throughput_bps%.*}
    [[ "$bandwidth_kbps" =~ ^[0-9]+$ ]] || bandwidth_kbps=0
    [[ "$throughput_bps" =~ ^[0-9]+$ ]] || throughput_bps=0
    [ "$uptime_h" -lt 0 ] && uptime_h=0
    [ "$age_h" -lt 0 ] && age_h=0
    stable_h=$age_h; [ "$uptime_h" -gt "$stable_h" ] && stable_h=$uptime_h

    cw_score=$((cw / 8000)); [ "$cw_score" -gt 25 ] && cw_score=25
    bw_score=$((bandwidth_kbps / 100)); [ "$bw_score" -gt 20 ] && bw_score=20
    stable_score=0
    [ "$stable_h" -gt 24 ] && stable_score=$((stable_score + 5))
    [ "$stable_h" -gt 72 ] && stable_score=$((stable_score + 5))
    [ "$stable_h" -gt 720 ] && stable_score=$((stable_score + 5))
    latency_score=$((latency_ms / 10)); [ "$latency_score" -gt 60 ] && latency_score=60
    throughput_score=$((throughput_bps / 131072)); [ "$throughput_score" -gt 20 ] && throughput_score=20
    score=$((70 - risk + cw_score + bw_score + stable_score - latency_score + throughput_score))
    [ "$score" -gt 160 ] && score=160
    echo "$score"
}

# ================= TOR INSTANCE CONTROL =================
node_alive() { pgrep -f "node_${1}_${2}.conf" > /dev/null 2>&1; }

stop_node() {
    local code=$1 port=$2 i
    pkill -f "node_${code}_${port}.conf" 2>/dev/null || true
    for i in $(seq 1 20); do
        node_alive "$code" "$port" || return 0
        sleep 0.3
    done
    pkill -9 -f "node_${code}_${port}.conf" 2>/dev/null || true
    sleep 0.5
    return 0
}

render_torrc() {
    local port=$1 exitline=$2 bind=$3 datadir=$4
    local logfile=${5:-$datadir/notices.log}
    cat <<EOF
SocksPort $bind:$port IsolateSOCKSAuth
DataDirectory $datadir
$exitline
StrictNodes 1
MaxCircuitDirtiness $MAX_CIRCUIT_DIRTINESS
ClientUseIPv4 1
ClientUseIPv6 0
Log notice file $logfile
RunAsDaemon 1
EOF
}

# bind-e ghadimi ra negah midarad ta setup-e mojood nashekanad
node_bind() {
    local code=$1 port=$2 conf
    conf=$(node_conf "$code" "$port")
    if [ -f "$conf" ]; then
        local b
        b=$(awk -v p=":$port" '/^SocksPort/ && index($0, p) { print $2; exit }' "$conf")
        b=${b%":$port"}
        [ -n "$b" ] && { echo "$b"; return 0; }
    fi
    echo "$SOCKS_BIND"
}

write_torrc() {
    local code=$1 port=$2 exitline=$3 conf datadir bind
    conf=$(node_conf "$code" "$port")
    datadir=$(node_datadir "$code" "$port")
    bind=$(node_bind "$code" "$port")
    mkdir -p "$datadir" "$BASE_DIR"
    render_torrc "$port" "$exitline" "$bind" "$datadir" > "$conf"
    chown -R "$(tor_user):$(tor_user)" "$datadir" 2>/dev/null || true
    chown "$(tor_user):$(tor_user)" "$conf" 2>/dev/null || true
    chmod 600 "$conf" 2>/dev/null || true
}

start_node() {
    local code=$1 port=$2 conf
    conf=$(node_conf "$code" "$port")
    [ -f "$conf" ] || return 1
    stop_node "$code" "$port"
    # Tor can outlive this command; never let it inherit the operation lock.
    sudo -u "$(tor_user)" tor -f "$conf" 9>&- > /dev/null 2>&1 &
    return 0
}

# Yek darkhast az tarigh-e SOCKS-e hamin node. Har bar credential-e random
# (IsolateSOCKSAuth) -> circuit-e jadid. Khoroji: "ip latency_ms"
probe_through() {
    local port=$1 cred t0 t1 ip ms
    cred="u${RANDOM}${RANDOM}:p${RANDOM}"
    t0=$(date +%s%N)
    ip=$(curl -s --max-time "$PROBE_TIMEOUT" -x "socks5h://${cred}@127.0.0.1:${port}" "$IPECHO" 2>/dev/null | tr -d '\0\r\n ')
    t1=$(date +%s%N)
    [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    ms=$(( (t1 - t0) / 1000000 ))
    echo "$ip $ms"
}

# Bound total wall-clock waiting time, not merely the number of probes. A
# single SOCKS request can itself take up to PROBE_TIMEOUT seconds.
wait_socks() (
    local port=$1 timeout=${2:-90} remaining probe_limit last=-10
    SECONDS=0
    [[ "$timeout" =~ ^[1-9][0-9]*$ ]] || return 1
    while [ "$SECONDS" -lt "$timeout" ]; do
        remaining=$((timeout - SECONDS))
        probe_limit=${PROBE_TIMEOUT:-20}
        [[ "$probe_limit" =~ ^[1-9][0-9]*$ ]] || probe_limit=20
        [ "$probe_limit" -le "$remaining" ] || probe_limit=$remaining
        if [ -t 2 ] && [ $((SECONDS - last)) -ge 10 ]; then
            log "Waiting for Tor on port $port ($SECONDS/$timeout seconds)..."
            last=$SECONDS
        fi
        PROBE_TIMEOUT=$probe_limit probe_through "$port" > /dev/null 2>&1 && return 0
        [ "$SECONDS" -ge "$timeout" ] && break
        sleep 1
    done
    return 1
)

# One lightweight route probe: the body identifies the exit and curl reports
# time to first byte, rather than the time needed to download a response body.
probe_route_latency() {
    local port=$1 cred response ip metric ms
    cred="u${RANDOM}${RANDOM}:p${RANDOM}"
    response=$(curl -sS --max-time "$PROBE_TIMEOUT" --connect-timeout 10 \
        --socks5-hostname "127.0.0.1:$port" --proxy-user "$cred" \
        -w $'\n%{time_starttransfer}' "$IPECHO" 2>/dev/null) || return 1
    metric=${response##*$'\n'}
    ip=${response%$'\n'*}
    ip=$(tr -d '\0\r\n ' <<< "$ip")
    [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    [[ "$metric" =~ ^[0-9]+([.][0-9]+)?$ ]] || return 1
    ms=$(awk -v x="$metric" 'BEGIN { printf "%.0f", x * 1000 }')
    [ "$ms" -gt 0 ] || ms=1
    printf '%s\t%s\n' "$ip" "$ms"
}

# ================= EXIT SELECTION =================
# Raw observations are kept separate so the ranker can take a median per exit.
sample_exit_observations() {
    local port=$1 n=${2:-10} i unique observations observation
    local last_unique=0 stale=0
    [[ "$n" =~ ^[1-9][0-9]*$ ]] || return 1
    observations=$(mktemp) || return 1
    # Reference-style early exit: keep sampling until enough distinct exits
    # are observed. A bounded stall limit also covers countries with one exit.
    local wanted=${PROBE_STOP_UNIQUE:-2} stall_limit=${PROBE_STALL_LIMIT:-3}
    [[ "$wanted" =~ ^[1-9][0-9]*$ ]] || wanted=2
    [[ "$stall_limit" =~ ^[1-9][0-9]*$ ]] || stall_limit=3
    [ "$wanted" -le "$n" ] || wanted=$n
    for i in $(seq 1 "$n"); do
        observation=$(probe_route_latency "$port" 2>/dev/null) || observation=''
        if [ -n "$observation" ]; then
            printf '%s\n' "$observation" >> "$observations"
        fi
        unique=$(awk -F'\t' '!seen[$1]++ {n++} END {print n+0}' "$observations")
        if [ "$unique" -gt "$last_unique" ]; then
            last_unique=$unique
            stale=0
        elif [ -n "$observation" ]; then
            stale=$((stale + 1))
        fi
        [ "$unique" -ge "$wanted" ] && break
        [ "$stale" -lt "$stall_limit" ] || break
    done
    cat "$observations"
    rm -f "$observations"
}

# chand exit-e vaghe'i sample mikonad: "ip<TAB>latency_ms" (unique IPs)
sample_exits() {
    sample_exit_observations "$1" "${2:-10}" | awk -F'\t' '!seen[$1]++'
}

state_write() {
    local code=$1 port=$2 ip=$3 risk=$4 score=$5 line=$6 fps=$7 nick=$8
    mkdir -p "$STATE_DIR"
    jq -n --arg code "$code" --argjson port "$port" --arg ip "$ip" --argjson risk "$risk" \
          --argjson score "$score" --arg exitline "$line" --arg fps "$fps" --arg nick "$nick" \
          --arg mode "$PIN_MODE" --arg ts "$(date -Is)" \
          '{code:$code, port:$port, exit_ip:$ip, risk:$risk, score:$score, exit_line:$exitline,
            fingerprints:($fps | split(",") | map(select(length>0))), nickname:$nick,
            mode:$mode, pinned_at:$ts}' > "$(node_state "$code" "$port")"
}

state_get() {
    local code=$1 port=$2 key=$3 file
    file=$(node_state "$code" "$port")
    [ -s "$file" ] || return 1
    jq -r --arg k "$key" '
        if (.[$k] | type) == "array" then (.[$k] | join(",")) else (.[$k] // empty) end
    ' "$file" 2>/dev/null
}

# Entekhab-e behtarin relay baraye yek keshvar:
# 1) sample-e exit-ha-ye vaghe'i  2) map kardan IP -> fingerprint
# 3) risk + score  4) entekhab-e behtarin (ba /24-e motafavet)
choose_best_exit() {
    local code=$1 port=$2 n=${3:-$PROBE_SAMPLES} pool ip lat fp table risk_max=${RISK_MAX:-50}
    [[ "$risk_max" =~ ^[0-9]+$ ]] || risk_max=50
    pool=$(pool_fetch "$code") || { err "Relay pool for $code not found."; return 1; }

    log "Sampling ${n} eligible exits for ${code} ..."
    table=$(mktemp) || return 1
    local samples
    samples=$(sample_exits "$port" "$n")
    if [ -z "$samples" ]; then
        rm -f "$table"
        err "No exits responded; the network may be blocked."
        return 1
    fi

    while IFS=$'\t' read -r ip lat; do
        [ -n "$ip" ] || continue
        # Only relays from the filtered pool are eligible. In particular, do
        # not turn an Onionoo geo mismatch into an unverified pin.
        fp=$(relay_fp_for_ip "$pool" "$ip")
        [[ "$fp" =~ ^[A-Fa-f0-9]{40}$ ]] || continue
        local meta cw up bw age risk score nick net24
        meta=$(relay_meta "$pool" "$fp")
        [ -n "$meta" ] || continue
        cw=$(cut -f4 <<< "$meta"); up=$(cut -f5 <<< "$meta")
        nick=$(cut -f2 <<< "$meta"); bw=$(cut -f7 <<< "$meta"); age=$(cut -f8 <<< "$meta")
        cw=${cw:-0}; up=${up:-0}; bw=${bw:-0}; age=${age:-0}; nick=${nick:-unknown}
        risk=$(risk_of_ip "$ip")
        [[ "$risk" =~ ^[0-9]+$ ]] || continue
        [ "$risk" -le "$risk_max" ] || continue
        score=$(score_exit "$risk" "$lat" "$cw" "$up" "$bw" "$age")
        net24=$(cut -d. -f1-3 <<< "$ip")
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$score" "$ip" "$fp" "$risk" "$lat" "$nick" "$cw" "$up" "$net24" >> "$table"
    done <<< "$samples"

    # Sparse countries and pool mode can yield too few unique exits. Add a
    # bounded number of pool candidates (with an estimated latency) so the
    # deep-test fallback has something to verify; normal samples do not pay
    # for extra reputation lookups.
    local required=${PIN_POOL_SIZE:-1} count avg_lat target max_candidates sample_budget
    local pool_fp pool_nick pool_ip pool_cw pool_up pool_flags pool_bw pool_age pool_risk pool_score pool_net24
    [[ "$required" =~ ^[1-4]$ ]] || required=1
    count=$(wc -l < "$table")
    target=$((required + 2))
    sample_budget=${PROBE_SAMPLES:-12}
    [[ "$sample_budget" =~ ^[1-9][0-9]*$ ]] || sample_budget=12
    [ "$target" -le "$sample_budget" ] || target=$sample_budget
    [ "$target" -ge "$required" ] || target=$required
    max_candidates=${CANDIDATES:-40}
    [[ "$max_candidates" =~ ^[1-9][0-9]*$ ]] || max_candidates=40
    [ "$target" -le "$max_candidates" ] || target=$max_candidates
    if [ "$count" -lt "$target" ]; then
        avg_lat=$(awk -F'\t' '{sum += $2; n++} END {if (n) printf "%.0f", sum/n; else print 500}' <<< "$samples")
        [[ "$avg_lat" =~ ^[1-9][0-9]*$ ]] || avg_lat=500
        while IFS=$'\t' read -r pool_fp pool_nick pool_ip pool_cw pool_up pool_flags pool_bw pool_age; do
            [ "$count" -ge "$target" ] && break
            [[ "$pool_fp" =~ ^[A-Fa-f0-9]{40}$ && "$pool_ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
            if awk -F'\t' -v fp="$pool_fp" -v ip="$pool_ip" \
                '$3 == fp || $2 == ip {found=1} END {exit !found}' "$table"; then
                continue
            fi
            pool_risk=$(risk_of_ip "$pool_ip")
            [[ "$pool_risk" =~ ^[0-9]+$ ]] || continue
            [ "$pool_risk" -le "$risk_max" ] || continue
            pool_score=$(score_exit "$pool_risk" "$avg_lat" "$pool_cw" "$pool_up" "$pool_bw" "$pool_age")
            pool_net24=$(cut -d. -f1-3 <<< "$pool_ip")
            printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
                "$pool_score" "$pool_ip" "$pool_fp" "$pool_risk" "$avg_lat" "${pool_nick:-unknown}" \
                "${pool_cw:-0}" "${pool_up:-0}" "$pool_net24" >> "$table"
            count=$((count + 1))
        done < <(pool_rows "$pool")
    fi

    if [ ! -s "$table" ]; then
        rm -f "$table"
        err "No Fast/Stable exit could be mapped to a verified fingerprint."
        return 1
    fi

    # Higher quality first; duplicate /24s receive a penalty before selection.
    local ranked
    ranked=$(sort -t $'\t' -k1,1nr -k5,5n "$table" | awk -F'\t' 'BEGIN { OFS = "\t" }
        { if (seen[$9]++) $1 = $1 - 15; print }' | sort -t $'\t' -k1,1nr -k5,5n)
    rm -f "$table"
    echo "$ranked"
}

# Entekhab-e n fingerprint az jadval-e rank shode, ta had-e emkan az /24-haye
# motafavet (yek /24-e takrari = noghte-e shekast-e moshtarak).
# Khoroji: "net24|fingerprint|ip|nickname" dar har khat
select_pins() {
    local ranked=$1 size=${2:-1} pass risk_max=${RISK_MAX:-50}
    local -a picked=() nets24=() nets16=() seen=()
    local score ip fp risk lat nick cw up net24 net16 p dup hit
    [[ "$size" =~ ^[1-4]$ ]] || size=1
    [[ "$risk_max" =~ ^[0-9]+$ ]] || risk_max=50

    # Pass 0 prefers different /24 and /16 networks, pass 1 relaxes only /16,
    # and pass 2 fills a pool without repeating a fingerprint.
    for pass in 0 1 2; do
        [ "${#picked[@]}" -ge "$size" ] && break
        while IFS=$'\t' read -r score ip fp risk lat nick cw up net24; do
            [ -n "${fp:-}" ] && [ -n "${ip:-}" ] || continue
            [[ "$fp" =~ ^[A-Fa-f0-9]{40}$ && "$risk" =~ ^[0-9]+$ ]] || continue
            [ "$risk" -le "$risk_max" ] || continue
            [ -n "$net24" ] || net24=$(cut -d. -f1-3 <<< "$ip")
            net16=$(cut -d. -f1-2 <<< "$ip")
            hit=0
            for p in "${seen[@]}"; do [ "$p" = "$fp" ] && { hit=1; break; }; done
            [ "$hit" -eq 1 ] && continue
            dup=0
            if [ "$pass" -le 1 ]; then
                for p in "${nets24[@]}"; do [ "$p" = "$net24" ] && { dup=1; break; }; done
            fi
            [ "$dup" -eq 1 ] && continue
            if [ "$pass" -eq 0 ]; then
                for p in "${nets16[@]}"; do [ "$p" = "$net16" ] && { dup=1; break; }; done
            fi
            [ "$dup" -eq 1 ] && continue
            picked+=("${net24}|${fp}|${ip}|${nick}")
            nets24+=("$net24"); nets16+=("$net16"); seen+=("$fp")
            [ "${#picked[@]}" -ge "$size" ] && break
        done <<< "$ranked"
    done

    [ "${#picked[@]}" -eq "$size" ] || return 1
    printf '%s\n' "${picked[@]}"
    return 0
}

# ================= PIN / APPLY =================
exit_line_for_fps() {
    local fps=$1 out="" fp
    IFS=',' read -ra _fps <<< "$fps"
    for fp in "${_fps[@]}"; do
        [ -z "$fp" ] && continue
        out+="${out:+,}\$${fp}"
    done
    echo "ExitNodes $out"
}

# Build a bounded, diversity-aware ExitNodes list for the discovery Tor. This
# keeps BadExit and non-Fast/Stable relays out of the sampling pool itself.
discovery_exit_line() {
    local code=$1 pool rows max fps
    pool=$(pool_fetch "$code") || return 1
    rows=$(pool_rows "$pool" | awk -F'\t' 'length($1) == 40 && $1 ~ /^[A-Fa-f0-9]+$/')
    [ -n "$rows" ] || return 1
    max=${CANDIDATES:-40}
    [[ "$max" =~ ^[1-9][0-9]*$ ]] || max=40
    [ "$max" -gt 200 ] && max=200
    fps=$(awk -F'\t' -v max="$max" '
        { fp[NR]=$1; split($3, a, /\./); net24[NR]=a[1] "." a[2] "." a[3]; net16[NR]=a[1] "." a[2] }
        END {
            count=0
            # First prefer distinct /24 and /16 networks.
            for (i=1; i<=NR && count<max; i++) {
                if ((net24[i] in selected24) || (net16[i] in selected16)) continue
                print fp[i]; used[i]=1; selected24[net24[i]]=1; selected16[net16[i]]=1; count++
            }
            # Then fill with distinct /24s, relaxing /16 only if necessary.
            for (i=1; i<=NR && count<max; i++) {
                if (used[i] || (net24[i] in selected24)) continue
                print fp[i]; used[i]=1; selected24[net24[i]]=1; count++
            }
            # Last resort: fill without repeating a fingerprint.
            for (i=1; i<=NR && count<max; i++) {
                if (used[i]) continue
                print fp[i]; used[i]=1; count++
            }
        }
    ' <<< "$rows" | paste -sd, -)
    [ -n "$fps" ] || return 1
    exit_line_for_fps "$fps"
}

verify_fixed() {
    local port=$1 expected=$2 i res ip distinct successes=0
    distinct=""
    for i in 1 2 3; do
        res=$(probe_through "$port" 2>/dev/null) || { warn "Verification request $i did not respond."; continue; }
        ip=${res% *}
        successes=$((successes + 1))
        case " $distinct " in *" $ip "*) ;; *) distinct+=" $ip" ;; esac
    done
    distinct=${distinct# }
    [ "$successes" -eq 3 ] || return 1
    [ -z "$distinct" ] && return 1
    [ "$(wc -w <<< "$distinct")" -eq 1 ] && [ "$distinct" = "$expected" ]
}

# pin_node: isolated discovery -> bounded deep tests -> pin -> verify -> state
pin_node_impl() (
    local code=$1 name=$2 port=$3 fps ip risk score nick ranked best line chosen best_fp
    local conf datadir tmp probeport discovery_line discovery_data
    conf=$(node_conf "$code" "$port"); datadir=$(node_datadir "$code" "$port")
    mkdir -p "$datadir" "$BASE_DIR" || return 1
    discovery_data="$CACHE_DIR/discovery_${code}"
    mkdir -p "$discovery_data" || return 1
    tmp=$(mktemp -d) || return 1
    probeport=$(optimizer_free_port) || { rm -rf "$tmp"; return 1; }
    trap 'if optimizer_temp_stop "$tmp"; then rm -rf "$tmp"; else warn "Temporary Tor files retained at $tmp"; fi' EXIT

    discovery_line=$(discovery_exit_line "$code") || {
        err "$code: no eligible Fast/Stable relays for isolated discovery."
        return 1
    }
    log "Bootstrapping one isolated discovery Tor for ${code} - ${name} ..."
    optimizer_temp_start_discovery "$tmp" "$probeport" "$code" "$discovery_line" "$discovery_data" || {
        err "$code: isolated Tor bootstrap failed after country-based fallback; no live node was changed."
        return 1
    }
    ranked=$(choose_best_exit "$code" "$probeport") || return 1
    [ -z "$ranked" ] && return 1
    log "$code: deep-testing only the bounded finalist list..."
    ranked=$(rank_exits_by_speed "$code" "$ranked" "$PIN_POOL_SIZE" "$probeport") || {
        err "$code: no verified speed-tested exit available; no new pin was applied."
        return 1
    }
    optimizer_temp_stop "$tmp" || return 1
    rm -rf "$tmp"
    trap - EXIT

    # print kardan-e jadval-e top-6
    echo -e "    ${WHITE}exit IP           fingerprint   risk  lat    cw       relay${NC}"
    head -n 6 <<< "$ranked" | awk -F'\t' '{
        printf "    %-16s %-13s %-5s %-6s %-8s %s\n", $2, substr($3,1,12), $4, $5"ms", $7, $6 }'

    chosen=$(select_pins "$ranked" "$PIN_POOL_SIZE") || { err "Pin selection failed."; return 1; }
    best=$(head -n 1 <<< "$chosen")
    ip=${best##*|}          # ip akhar-e sotoon nist; joda-sazi payin
    ip=$(cut -d'|' -f3 <<< "$best")
    best_fp=$(cut -d'|' -f2 <<< "$best")
    fps=$(cut -d'|' -f2 <<< "$chosen" | paste -sd, -)
    nick=$(cut -d'|' -f4 <<< "$best")
    risk=$(awk -F'\t' -v ip="$ip" -v fp="$best_fp" '$2 == ip && $3 == fp { print $4; exit }' <<< "$ranked")
    score=$(awk -F'\t' -v ip="$ip" -v fp="$best_fp" '$2 == ip && $3 == fp { print $1; exit }' <<< "$ranked")
    [[ "$risk" =~ ^[0-9]+$ && "$score" =~ ^-?[0-9]+$ ]] || {
        err "$code: candidate metadata is incomplete; no pin was applied."
        return 1
    }

    [[ "$RISK_MAX" =~ ^[0-9]+$ ]] || RISK_MAX=50
    if [ "$risk" -gt "$RISK_MAX" ]; then
        err "Best candidate risk=${risk} exceeds limit=${RISK_MAX}; no pin was applied."
        return 1
    fi

    line=$(exit_line_for_fps "$fps")
    write_torrc "$code" "$port" "$line" || return 1
    start_node "$code" "$port" || return 1
    if ! wait_socks "$port" 120; then
        err "Pinned Tor exit did not become usable within 120 seconds; check: ${datadir}/notices.log"
        return 1
    fi

    if verify_fixed "$port" "$ip"; then
        ok "Fixed IP verified: ${ip}  (${nick})"
    else
        warn "Fixed IP verification failed; check tor-geoipdb and the selected relay."
        warn "Check: apt-get install -y tor-geoipdb"
        [ "$PIN_MODE" = fixed ] && return 1
    fi

    state_write "$code" "$port" "$ip" "$risk" "$score" "$line" "$fps" "$nick" || return 1
    echo "$ip" > "$(node_ipfile "$code" "$port")" 2>/dev/null || true
    echo "$line" > "$datadir/exit_line.txt" 2>/dev/null || true
    return 0
)


# Discovery is isolated. Keep the previous config/state and restore it if the
# final startup, verification or state save fails.
pin_node() {
    local code=$1 name=$2 port=$3 conf state backup rc=0
    conf=$(node_conf "$code" "$port"); state=$(node_state "$code" "$port")
    backup=$(mktemp -d) || return 1
    [ ! -f "$conf" ] || cp -p "$conf" "$backup/config" || { rm -rf "$backup"; return 1; }
    [ ! -f "$state" ] || cp -p "$state" "$backup/state" || { rm -rf "$backup"; return 1; }
    pin_node_impl "$code" "$name" "$port" || rc=$?
    if [ "$rc" -ne 0 ]; then
        if [ -f "$backup/config" ]; then
            cp -p "$backup/config" "$conf" || { err "Restore failed; backup: $backup"; return 1; }
            if [ -f "$backup/state" ]; then
                cp -p "$backup/state" "$state" || { err "State restore failed; backup: $backup"; return 1; }
            else rm -f "$state"; fi
            start_node "$code" "$port" || warn "$code: restored config but restart failed"
            warn "$code: previous torrc and state restored after failed pin."
        else
            stop_node "$code" "$port"
            rm -f "$conf"
            if [ -f "$backup/state" ]; then cp -p "$backup/state" "$state" || return 1; else rm -f "$state"; fi
        fi
    fi
    rm -rf "$backup"
    return "$rc"
}

unpin_node() {
    local code=$1 port=$2
    write_torrc "$code" "$port" "ExitNodes {${code,,}}"
    start_node "$code" "$port"
    rm -f "$(node_state "$code" "$port")"
    ok "${code} returned to country-based routing (rotating IP)."
}

# ================= BACKGROUND CRON JOB =================
background_auto_heal() {
    load_settings
    local idx details code name port conf ipf state_ip cur res changed=0
    for idx in "${ORDER[@]}"; do
        details="${NODES[$idx]}"
        IFS=':' read -r code name port <<< "$details"
        conf=$(node_conf "$code" "$port")
        [ -f "$conf" ] || continue
        ipf=$(node_ipfile "$code" "$port")

        state_ip=$(state_get "$code" "$port" exit_ip)
        local fps; fps=$(state_get "$code" "$port" fingerprints)

        if ! node_alive "$code" "$port"; then
            start_node "$code" "$port"
            wait_socks "$port" 90 || { warn "$code bala nayamad"; continue; }
        fi

        res=$(probe_through "$port" 2>/dev/null) || res=""
        cur=${res% *}
        if [ -n "$cur" ]; then
            echo "$cur" > "$ipf" 2>/dev/null || true
        fi

        if [ -n "$fps" ] && [ -n "$state_ip" ] && [ "$cur" = "$state_ip" ]; then
            continue     # hame chiz salem ast
        fi

        if [ -n "$fps" ]; then
            local fp relay_status=0
            fp=$(cut -d, -f1 <<< "$fps")
            relay_alive "$fp" || relay_status=$?
            if [ "$relay_status" -eq 2 ]; then
                warn "$code: relay status unknown (Onionoo unreachable); retaining pin."
                continue
            elif [ "$relay_status" -ne 0 ]; then
                warn "relay-e pin shode ($fp) digar zende nist -> pin-e jadid"
                PIN_MODE=${PIN_MODE:-fixed}
                pin_node "$code" "$name" "$port" > /dev/null 2>&1 || warn "pin-e jadid baraye $code shekast khord"
                changed=1
            else
                stop_node "$code" "$port"; start_node "$code" "$port"
                wait_socks "$port" 90 || true
                res=$(probe_through "$port" 2>/dev/null) || res=""
                cur=${res% *}
                if [ -n "$cur" ] && [ "$cur" = "$state_ip" ]; then
                    ok "$code: ba hamoon pin bargasht ($cur)"
                elif [ -z "$cur" ]; then
                    warn "$code: probe failed; retaining pin and retrying later."
                else
                    warn "$code: IP ba pin nemikhanad -> pin-e jadid"
                    pin_node "$code" "$name" "$port" > /dev/null 2>&1 || warn "pin-e jadid baraye $code shekast khord"
                    changed=1
                fi
            fi
        else
            # node-e bi-pin (az V4.5 mande): fault-e pin ham bezan
            local line; line=$(grep -m1 '^ExitNodes' "$conf" 2>/dev/null || true)
            if [[ "$line" == 'ExitNodes {'* ]]; then
                pin_node "$code" "$name" "$port" > /dev/null 2>&1 || true
                changed=1
            fi
        fi
    done
    [ "$changed" -eq 1 ] && ok "auto-heal tamam shod."
    exit 0
}

# ================= UI FUNCTIONS =================
draw_header() {
    echo -e "${MAGENTA}╔════════════════════════════════════════════════════════╗${NC}"
    echo -e "${MAGENTA}║${CYAN}                  N O D E - A P P                       ${MAGENTA}║${NC}"
    echo -e "${MAGENTA}║${YELLOW}                   FIXED EXIT IP                        ${MAGENTA}║${NC}"
    echo -e "${MAGENTA}╚════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

draw_progress_frame() {
    local text=$1 percent=${2:-0} j filled
    [[ "$percent" =~ ^[0-9]+$ ]] || percent=0
    [ "$percent" -le 100 ] || percent=100
    filled=$((percent * 20 / 100))
    printf "\r${CYAN}[*] %-40s ${MAGENTA}[${GREEN}" "$text"
    for ((j=1; j<=20; j++)); do
        if [ "$j" -le "$filled" ]; then printf "█"; else printf " "; fi
    done
    printf "${MAGENTA}] ${YELLOW}%3d%%${NC}\033[K" "$percent"
}

bootstrap_percent() {
    local logfile=$1
    [ -s "$logfile" ] || { echo 0; return 0; }
    awk '
        /Bootstrapped [0-9]+%/ {
            line=$0
            sub(/^.*Bootstrapped /, "", line)
            sub(/%.*$/, "", line)
            if (line ~ /^[0-9]+$/) value=line
        }
        END { print (value == "" ? 0 : value) }
    ' "$logfile"
}

# Interactive temporary-Tor startup uses the reference-style bar, but the
# percentage comes from Tor's own bootstrap log rather than a fake timer.
wait_socks_with_progress() (
    local port=$1 timeout=${2:-90} logfile=$3 remaining probe_limit percent=0
    SECONDS=0
    [[ "$timeout" =~ ^[1-9][0-9]*$ ]] || return 1
    [ -n "$logfile" ] || logfile=/dev/null
    while [ "$SECONDS" -lt "$timeout" ]; do
        percent=$(bootstrap_percent "$logfile")
        draw_progress_frame "Bootstrapping Tor connection" "$percent"
        remaining=$((timeout - SECONDS))
        probe_limit=3
        [ "$probe_limit" -le "$remaining" ] || probe_limit=$remaining
        [ "$probe_limit" -ge 1 ] || break
        if PROBE_TIMEOUT=$probe_limit probe_through "$port" > /dev/null 2>&1; then
            draw_progress_frame "Bootstrapping Tor connection" 100
            echo ""
            return 0
        fi
        sleep 1
    done
    percent=$(bootstrap_percent "$logfile")
    draw_progress_frame "Bootstrapping Tor connection" "$percent"
    echo ""
    return 1
)

draw_progress() {
    local text=$1 percent=${2:-} i
    if [ -n "$percent" ]; then
        draw_progress_frame "$text" "$percent"
        echo ""
        return 0
    fi
    # Compatibility animation for callers that only want the visual effect.
    for ((i=1; i<=20; i++)); do
        draw_progress_frame "$text" "$((i * 5))"
        sleep 0.05
    done
    echo ""
}

list_locations() {
    echo ""
    ui_title "Available Locations"
    ui_sep
    local CIRCLE_ON="${GREEN}●${NC}" CIRCLE_OFF="${WHITE}○${NC}"
    local i; local idx1 idx2 code1 name1 port1 stat1 code2 name2 port2 stat2 col2_str
    for ((i=1; i<=25; i++)); do
        idx1=$(printf "%02d" "$i"); idx2=$(printf "%02d" $((i+25)))
        IFS=':' read -r code1 name1 port1 <<< "${NODES[$idx1]}"
        stat1="$CIRCLE_OFF"
        [ -f "$(node_conf "$code1" "$port1")" ] && stat1="$CIRCLE_ON"
        col2_str=""
        if [[ -n "${NODES[$idx2]}" ]]; then
            IFS=':' read -r code2 name2 port2 <<< "${NODES[$idx2]}"
            stat2="$CIRCLE_OFF"
            [ -f "$(node_conf "$code2" "$port2")" ] && stat2="$CIRCLE_ON"
            col2_str=$(printf "${CYAN}[%s]${NC} %b %-16s" "$idx2" "$stat2" "$name2")
        fi
        printf "  ${CYAN}[%s]${NC} %b %-16s    %b\n" "$idx1" "$stat1" "$name1" "$col2_str"
    done
    ui_sep
    echo -e "  ${RED}[00]${NC} ${WHITE}»${NC} Back to main menu\n"
}

install_engine() {
    check_root
    local source_file=${BASH_SOURCE[0]} bin_dir=${NODE_APP_BIN_DIR:-/usr/local/bin}
    local cron_dir=${NODE_APP_CRON_DIR:-/etc/cron.d} tmp cron_tmp
    [ -f "$source_file" ] && [ -r "$source_file" ] || { err "Run installation from a downloaded bash.sh file."; return 1; }
    have apt-get || { err "apt-get not found; Debian/Ubuntu is required."; return 1; }
    log "Installing dependencies (existing nodes and settings will be preserved)..."
    apt-get update -qq || { err "apt update failed"; return 1; }
    apt-get install -y tor tor-geoipdb curl jq nano openssl unzip zip cron python3 || { err "Dependency installation failed"; return 1; }
    mkdir -p "$BASE_DIR" "$DATA_DIR" "$STATE_DIR" "$CACHE_DIR" "$bin_dir" "$cron_dir" || return 1
    chown -R "$(tor_user):$(tor_user)" "$DATA_DIR" 2>/dev/null || true
    [ -f "$SETTINGS_FILE" ] || save_settings || return 1
    # Copy atomically; works even when re-installing from the installed command.
    tmp=$(mktemp "$bin_dir/.node-app.XXXXXX") || return 1
    if ! cp "$source_file" "$tmp" || ! chmod 755 "$tmp" || ! mv -f "$tmp" "$bin_dir/node-app"; then
        rm -f "$tmp"; err "Could not install node-app"; return 1
    fi
    # Preserve an existing auto-heal choice, without running both cron jobs.
    if [ -f "$cron_dir/tor_automate_heal" ]; then
        cron_tmp=$(mktemp "$cron_dir/.node-app.XXXXXX") || return 1
        if ! printf '*/30 * * * * root %s/node-app --auto-heal > /dev/null 2>&1\n' "$bin_dir" > "$cron_tmp" || ! chmod 644 "$cron_tmp" || ! mv -f "$cron_tmp" "$cron_dir/node_app_heal"; then
            rm -f "$cron_tmp"; err "Cron migration failed; old cron retained."; return 1
        fi
        rm -f "$cron_dir/tor_automate_heal" || { err "Could not remove old cron; disable duplicate manually."; return 1; }
        warn "Existing auto-heal migrated; it may re-pin and change the exit IP."
    fi
    ok "node-app installed. Existing nodes and settings preserved."
}

purge_legacy_panel_files() {
    # ghabele V4.5: file-ha-ye panel-e khodkar
    local f
    for f in pasargad_panel.conf remote_core.json panel_hosts.json \
             final_core_to_upload.json final_hosts_to_upload.json \
             all_hosts_tmp.json payload_f_j.json; do
        [ -e "$BASE_DIR/$f" ] && rm -f "$BASE_DIR/$f" && log "hazf: $f"
    done
}

uninstall_engine() {
    check_root
    draw_header
    err "WARNING: This will completely remove Tor and all node configurations."
    read -r -p "Type YES to confirm: " confirm || return
    [ "${confirm,,}" = yes ] || { log "Cancelled; no changes made."; return; }
    local idx code port
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code _ port <<< "${NODES[$idx]}"
        stop_node "$code" "$port"
    done
    systemctl stop tor 2>/dev/null || true
    apt-get remove --purge -y tor tor-geoipdb
    apt-get autoremove -y
    rm -rf "$BASE_DIR" "$DATA_DIR"
    rm -f /etc/cron.d/tor_automate_heal /etc/cron.d/node_app_heal /etc/cron.d/node_app_optimize /usr/local/bin/node-app
    ok "Uninstallation complete."
    warn "Age V4.5 inbounds/outbounds/hosts dar panel sakhte bood, anha ra dastan pak konid."
    exit 0
}

add_single_node() {
    check_root
    draw_header
    ui_title "Option 4 - Add Location Node"
    list_locations
    read -r -p "Select location index: " loc_idx
    [ "$loc_idx" = "00" ] && return
    [ -z "$loc_idx" ] && return
    local p_idx; p_idx=$(printf "%02d" $((10#$loc_idx)) 2>/dev/null) || return
    if [[ -n "${NODES[$p_idx]}" ]]; then
        local code name port
        IFS=':' read -r code name port <<< "${NODES[$p_idx]}"
        if [ -f "$(node_conf "$code" "$port")" ]; then
            warn "Node $code - $name is already active."
            sleep 2
        else
            run_locked_wait add_one_checked "$code" "$name" "$port"
            read -r -p "Press Enter to return..."
        fi
    else
        err "Invalid index."
        sleep 2
    fi
}


add_one_checked() {
    local code=$1 name=$2 port=$3
    if [ -f "$(node_conf "$code" "$port")" ]; then warn "$code already exists."; return 1; fi
    pin_node "$code" "$name" "$port"
}

add_selected_nodes() {
    local -n _sel=$1
    local idx code name port failures=0
    for idx in "${_sel[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        if [ -f "$(node_conf "$code" "$port")" ]; then
            warn "$code - $name is already active. Skipping..."
            continue
        fi
        echo ""
        log "Processing ${code} - ${name} ..."
        pin_node "$code" "$name" "$port" || { warn "$code: pin failed"; failures=$((failures + 1)); }
        sleep 1
    done
    [ "$failures" -eq 0 ]
}

# This is a preview only; add_selected_nodes checks again after acquiring the lock.
show_deployment_plan() {
    local -n _plan=$1
    local idx code name port
    local -a existing=() pending=()
    for idx in "${_plan[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        if [ -f "$(node_conf "$code" "$port")" ]; then existing+=("$code"); else pending+=("$code"); fi
    done
    ui_status "Existing (skip)" "${existing[*]:-none}"
    ui_status "Missing (to add)" "${pending[*]:-none}"
    if [ "${#pending[@]}" -eq 0 ]; then
        ok "All selected countries already have node configurations; nothing to add."
        return 1
    fi
    echo "  [i] Status is checked again after the operation lock is acquired."
    return 0
}

bulk_add_nodes() {
    check_root
    draw_header
    ui_title "Option 5 - Bulk Add Nodes"
    ui_sep
    ui_choice 1 "Deploy All Supported Locations (Full World)"
    ui_choice 2 "Custom Batch Deployment (Comma separated selection)"
    ui_choice 3 "Deploy Main Countries (TR, US, FR, FI, ES, NL, GB, CA, LU, CH)"
    ui_choice 0 "Go Back"
    ui_sep
    echo ""
    local bulk_opt; read -r -p "Select deployment mode [0-3]: " bulk_opt

    case "$bulk_opt" in
        1)
            warn "Deploying ALL uninstalled nodes (har node yek pin-e jadid migirad)..."
            if run_locked_wait add_selected_nodes ORDER; then ok "Full deployment sequence complete!"; fi
            ;;
        2)
            list_locations
            ui_note "Example format: 1, 4, 15, 22 (ya code-e keshvar: DE, NL, US)"
            read -r -p "Enter indices or country codes: " custom_list
            [ -z "$custom_list" ] && return
            local -a wanted=() part p_idx i
            IFS=',' read -ra ADDR <<< "$custom_list"
            for part in "${ADDR[@]}"; do
                part=$(echo "$part" | tr -d ' ')
                [ -z "$part" ] && continue
                if [[ "$part" =~ ^[0-9]+$ ]]; then
                    p_idx=$(printf "%02d" "$((10#$part))" 2>/dev/null) || continue
                    [ -n "${NODES[$p_idx]}" ] && wanted+=("$p_idx")
                else
                    for i in "${ORDER[@]}"; do
                        local c; IFS=':' read -r c _ _ <<< "${NODES[$i]}"
                        [ "${c,,}" = "${part,,}" ] && wanted+=("$i")
                    done
                fi
            done
            if [ ${#wanted[@]} -eq 0 ]; then err "Hich index/code-e motabegi peida nashod."; sleep 2; return; fi
            if run_locked_wait add_selected_nodes wanted; then ok "Custom batch deployment complete!"; fi
            ;;
        3)
            # shellcheck disable=SC2034  # estefade az tarigh-e nameref dar add_selected_nodes
            local -a main_list=("02" "03" "04" "08" "12" "13" "15" "17" "36" "37")
            warn "Checking Main Countries (existing nodes will not be changed)..."
            if show_deployment_plan main_list; then
                if run_locked_wait add_selected_nodes main_list; then ok "Main Countries deployment complete!"; fi
            fi
            ;;
        *) return ;;
    esac
    read -r -p "Press Enter to return to main menu..."
}

view_active_nodes() {
    local idx code name port conf ipf state_ip fps pin_disp ip_disp state_disp state_color
    while true; do
        draw_header
        ui_title "Option 6 - Active Nodes Monitor"
        echo ""
        ui_sep
        printf " ${WHITE}%-6s %-4s %-18s %-8s %-8s %-15s %s${NC}\n" "Node" "CC" "Location" "Port" "Status" "Live IP" "Exit (pin)"
        ui_sep
        local found=0
        for idx in "${ORDER[@]}"; do
            IFS=':' read -r code name port <<< "${NODES[$idx]}"
            conf=$(node_conf "$code" "$port")
            [ -f "$conf" ] || continue
            found=1
            ipf=$(node_ipfile "$code" "$port")
            ip_disp="Waiting..."
            [ -s "$ipf" ] && ip_disp=$(cat "$ipf")
            fps=$(state_get "$code" "$port" fingerprints)
            if [ -n "$fps" ]; then
                local n; n=$(tr -cd ',' <<< "$fps" | wc -c)
                pin_disp="pin$((n+1)) $(cut -c1-6 <<< "$fps")"
            else
                pin_disp="rotating"
            fi
            state_disp="ONLINE"; state_color=$GREEN
            node_alive "$code" "$port" || { state_disp="OFFLINE"; state_color=$RED; }
            printf "  ${CYAN}[%s]${NC} ${WHITE}»${NC} ${WHITE}%-4s %-18s${NC} ${MAGENTA}%-8s${NC} ${state_color}%-8s${NC} ${CYAN}%-15s${NC} ${YELLOW}%s${NC}\n" \
                "$idx" "$code" "$name" "$port" "$state_disp" "$ip_disp" "$pin_disp"
        done
        if [ "$found" -eq 0 ]; then
            ui_note "No active nodes found in the system."
        fi
        ui_sep
        echo ""
        ui_status "Live Monitoring" "Active — refreshes every 3s. Press any key to return."
        local rc=0
        read -t 3 -n 1 -s key; rc=$?
        [ "$rc" -eq 0 ] && break          # kelid zade shod
        [ "$rc" -le 128 ] && break        # EOF ya error (na timeout)
    done
}

delete_one_node() {
    local code=$1 port=$2
    stop_node "$code" "$port"
    rm -f "$(node_conf "$code" "$port")" "$(node_state "$code" "$port")"
    rm -rf "$(node_datadir "$code" "$port")"
}

delete_selected_nodes() {
    local idx code port
    for idx in "$@"; do
        IFS=':' read -r code _ port <<< "${NODES[$idx]}"
        delete_one_node "$code" "$port" || return 1
    done
}

edit_delete_nodes() {
    local idx code name port
    draw_header
    ui_title "Option 7 - Edit or Delete Nodes"
    ui_sep
    local -a active_nodes=()
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        if [ -f "$(node_conf "$code" "$port")" ]; then
            active_nodes+=("$idx")
            printf "  ${CYAN}[%s]${NC} ${WHITE}»${NC} %s %-18s ${WHITE}TorPort:${CYAN} %s${NC}\n" "$idx" "${EMOJIS[$code]}" "$name" "$port"
        fi
    done
    if [ ${#active_nodes[@]} -eq 0 ]; then
        err "No active nodes to delete."; sleep 2; return
    fi
    ui_sep
    echo -e "  ${RED}[99]${NC} ${WHITE}»${NC} DELETE ALL NODES"
    ui_sep
    read -r -p "Select ID to stop/delete (0 = cancel): " del_sel
    [[ "$del_sel" == "0" || -z "$del_sel" ]] && return

    if [[ "$del_sel" == "99" ]]; then
        if run_locked delete_selected_nodes "${active_nodes[@]}"; then ok "All nodes removed."; fi
        sleep 2; return
    fi

    del_sel=$(printf "%02d" "$((10#$del_sel))" 2>/dev/null) || return
    if [[ -n "${NODES[$del_sel]}" ]]; then
        IFS=':' read -r code name port <<< "${NODES[$del_sel]}"
        if run_locked delete_one_node "$code" "$port"; then ok "Node removed."; fi
        sleep 2
    else
        err "Invalid index."; sleep 2
    fi
}

# ================= FIXED EXIT MANAGER (jaye panel-e ghadimi) =================
show_pins() {
    local idx code name port fps ip risk nick
    ui_sep
    printf " ${WHITE}%-4s %-4s %-16s %-9s %-16s %-10s %s${NC}\n" "ID" "CC" "Location" "Port" "Fixed IP" "Risk" "Relay"
    ui_sep
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        [ -f "$(node_conf "$code" "$port")" ] || continue
        ip=$(state_get "$code" "$port" exit_ip); fps=$(state_get "$code" "$port" fingerprints)
        risk=$(state_get "$code" "$port" risk); nick=$(state_get "$code" "$port" nickname)
        [ -z "$ip" ] && ip="(rotating)" && nick="-" && risk="-"
        printf " %-4s %-4s %-16s %-9s %-16s %-10s %s\n" "$idx" "$code" "$name" "$port" "$ip" "$risk" "$nick"
    done
    ui_sep
}

pick_node_interactive() {
    local idx code name port
    list_locations
    read -r -p "Select node index to re-pin: " sel
    [ -z "$sel" ] && return 1
    sel=$(printf "%02d" "$((10#$sel))" 2>/dev/null) || return 1
    [[ -z "${NODES[$sel]}" ]] && { err "Invalid index."; return 1; }
    IFS=':' read -r code name port <<< "${NODES[$sel]}"
    [ -f "$(node_conf "$code" "$port")" ] || { err "This node is not installed (use option 4 first)."; return 1; }
    PIN_CODE="$code"; PIN_NAME="$name"; PIN_PORT="$port"
    return 0
}

show_country_pool() {
    local code file rows
    read -r -p "Country code (e.g. DE): " code
    code=${code^^}
    [ ${#code} -ne 2 ] && { err "Country code must be two letters."; return; }
    file=$(pool_fetch "$code") || { err "Relay pool not found."; return; }
    rows=$(pool_rows "$file")
    if [ -z "$rows" ]; then err "No exit relays found for $code."; return; fi
    echo ""
    ui_title "Country Relay Pool - $code (Fast/Stable, by consensus weight)"
    ui_sep
    printf " ${WHITE}%-13s %-16s %-9s %-10s %-8s %s${NC}\n" "fingerprint" "exit IP" "cw" "bw kB/s" "age h" "relay"
    ui_sep
    head -n 12 <<< "$rows" | awk -F'\t' '{ printf " %-13s %-16s %-9s %-10s %-8s %s\n", substr($1,1,11), ($3==""?"-":$3), $4, $7, $8, $2 }'
    ui_sep
    local total; total=$(wc -l <<< "$rows")
    ui_note "$total eligible Fast/Stable exit relays for $code"
    echo ""
    read -r -p "Press Enter..."
}

exit_settings() {
    while true; do
        draw_header
        ui_title "Fixed Exit Settings"
        ui_sep
        ui_status "Mode" "$PIN_MODE (pool size: $PIN_POOL_SIZE)"
        ui_status "Risk limit" "$RISK_MAX (0..100; lower is stricter)"
        ui_status "Samples" "$PROBE_SAMPLES exits per selection"
        ui_status "Deep tests" "$SPEED_SEARCH_CANDIDATES finalists (small fallback window)"
        ui_status "Light probes" "$LIGHTWEIGHT_PROBES on reused Tor"
        ui_status "SOCKS bind" "$SOCKS_BIND"
        ui_status "Circuit age" "${MAX_CIRCUIT_DIRTINESS}s"
        ui_sep
        ui_choice 1 "Fixed mode (one fixed IP; recommended)"
        ui_choice 2 "Pool mode (IP rotates between selected relays)"
        ui_choice 3 "Change risk / samples / search settings"
        ui_choice 0 "Back"
        ui_sep
        local ch; read -r -p "Selected: " ch
        case "$ch" in
            1) PIN_MODE="fixed"; PIN_POOL_SIZE=1; save_settings; ok "mode = fixed" ;;
            2) PIN_MODE="pool"
               read -r -p "Pool size (2-4): " ps
               [[ "$ps" =~ ^[0-9]+$ ]] && [ "$ps" -ge 2 ] && [ "$ps" -le 4 ] && PIN_POOL_SIZE="$ps" || PIN_POOL_SIZE=2
               save_settings; ok "mode = pool ($PIN_POOL_SIZE)" ;;
            3)
               read -r -p "Risk limit [$RISK_MAX]: " rl
               [[ "$rl" =~ ^[0-9]+$ ]] && [ "$rl" -le 100 ] && RISK_MAX="$rl"
               read -r -p "Samples [$PROBE_SAMPLES]: " sm
               [[ "$sm" =~ ^[1-9][0-9]*$ ]] && PROBE_SAMPLES="$sm"
               read -r -p "Circuit age (s) [$MAX_CIRCUIT_DIRTINESS]: " ca
               [[ "$ca" =~ ^[0-9]+$ ]] && MAX_CIRCUIT_DIRTINESS="$ca"
               read -r -p "Deep-test finalists (1-6) [$SPEED_SEARCH_CANDIDATES]: " df
               [[ "$df" =~ ^[1-6]$ ]] && SPEED_SEARCH_CANDIDATES="$df"
               read -r -p "Lightweight probes [$LIGHTWEIGHT_PROBES]: " lp
               [[ "$lp" =~ ^[1-9][0-9]*$ ]] && LIGHTWEIGHT_PROBES="$lp"
               save_settings; ok "Settings saved" ;;
            0) return ;;
        esac
        sleep 1
    done
}

# Snapshot the selected node so a changed configuration is never silently
# overwritten after confirmation and before the operation lock is acquired.
repin_snapshot() {
    local code=$1 port=$2 conf state confhash statehash
    conf=$(node_conf "$code" "$port"); state=$(node_state "$code" "$port")
    [ -f "$conf" ] || return 1
    confhash=$(sha256sum "$conf") || return 1
    if [ -f "$state" ]; then statehash=$(sha256sum "$state") || return 1
    else statehash='(no state)'; fi
    printf '%s\n%s\n' "$confhash" "$statehash"
}

# Revalidate every selected node under the existing operation lock before any
# mutation. Unselected nodes are never passed to pin_node.
repin_selected_nodes() {
    local -n _repin_selected=$1 _repin_snapshots=$2
    local idx code name port now failures=0
    for idx in "${_repin_selected[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        now=$(repin_snapshot "$code" "$port") || { err "$code: node is missing; nothing was changed."; return 1; }
        if [ "$now" != "${_repin_snapshots[$idx]}" ]; then
            err "$code: configuration or pin changed since confirmation; nothing was changed."
            return 1
        fi
    done
    for idx in "${_repin_selected[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        log "Re-pinning selected node: $code - $name"
        pin_node "$code" "$name" "$port" || { warn "$code: pin failed; check the rollback result."; failures=$((failures + 1)); }
    done
    [ "$failures" -eq 0 ]
}

repin_selected_menu() {
    local idx code name port raw part value key found all=0 is_exclude confirm snap ip
    local -a active=() selected=() skipped=() parts=()
    local -A included=() excluded=() repin_expected=()
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        [ -f "$(node_conf "$code" "$port")" ] && active+=("$idx")
    done
    if [ "${#active[@]}" -eq 0 ]; then warn "No installed nodes to re-pin."; return 0; fi
    echo ""
    ui_title "Select Nodes to Re-pin"
    ui_note "Enter IDs or country codes: 02,FR,CA"
    ui_note "Or all except selected countries: ALL,!FR,!US"
    ui_note "Enter 0 to go back. Unselected nodes are not re-pinned."
    read -r -p "Select nodes: " raw || return 0
    raw=${raw//[[:space:]]/}
    raw=${raw^^}
    [ -n "$raw" ] && [ "$raw" != 0 ] || return 0
    IFS=',' read -ra parts <<< "$raw"
    for part in "${parts[@]}"; do
        [ -n "$part" ] || { err "Empty selection; nothing was changed."; return 1; }
        if [ "$part" = ALL ]; then all=1; continue; fi
        is_exclude=0
        if [[ "$part" == '!'* ]]; then is_exclude=1; part=${part#!}; fi
        key=''
        if [[ "$part" =~ ^[0-9]{1,2}$ ]]; then
            value=$(printf '%02d' "$((10#$part))") || return 1
            for idx in "${active[@]}"; do [ "$idx" != "$value" ] || key=$idx; done
        elif [[ "$part" =~ ^[A-Z]{2}$ ]]; then
            for idx in "${active[@]}"; do
                IFS=':' read -r code name port <<< "${NODES[$idx]}"
                [ "$code" != "$part" ] || key=$idx
            done
        fi
        if [ -z "$key" ]; then err "Unknown or uninstalled node: ${part:-?}; nothing was changed."; return 1; fi
        if [ "$is_exclude" -eq 1 ]; then excluded[$key]=1; else included[$key]=1; fi
    done
    if [ "$all" -eq 1 ] && [ "${#included[@]}" -gt 0 ]; then
        err "Use ALL only with exclusions, for example ALL,!FR. Nothing was changed."; return 1
    fi
    if [ "$all" -eq 0 ] && [ "${#excluded[@]}" -gt 0 ]; then
        err "Exclusions require ALL, for example ALL,!FR. Nothing was changed."; return 1
    fi
    for idx in "${active[@]}"; do
        found=0
        if [ "$all" -eq 1 ]; then [ -n "${excluded[$idx]:-}" ] || found=1
        else [ -z "${included[$idx]:-}" ] || found=1; fi
        if [ "$found" -eq 1 ]; then
            IFS=':' read -r code name port <<< "${NODES[$idx]}"
            snap=$(repin_snapshot "$code" "$port") || { err "$code: cannot read node; nothing was changed."; return 1; }
            # shellcheck disable=SC2034  # read via nameref under the operation lock
            repin_expected[$idx]=$snap
            selected+=("$idx")
        else skipped+=("$idx"); fi
    done
    if [ "${#selected[@]}" -eq 0 ]; then warn "No nodes selected; nothing was changed."; return 0; fi
    echo ""
    ui_title "Confirm Re-pin Selection"
    ui_note "RE-PIN (IP may change; node may briefly disconnect):"
    for idx in "${selected[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        ip=$(state_get "$code" "$port" exit_ip 2>/dev/null) || ip=''
        printf '  ${CYAN}[%s]${NC} ${WHITE}»${NC} %-3s %-18s current IP: %s\n' "$idx" "$code" "$name" "${ip:-(not pinned)}"
    done
    ui_note "KEEP (not re-pinned by this action):"
    if [ "${#skipped[@]}" -eq 0 ]; then echo "    None"; fi
    for idx in "${skipped[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        ip=$(state_get "$code" "$port" exit_ip 2>/dev/null) || ip=''
        printf '  ${CYAN}[%s]${NC} ${WHITE}»${NC} %-3s %-18s current IP: %s\n' "$idx" "$code" "$name" "${ip:-(not pinned)}"
    done
    warn "Selected nodes may get a different IP, even if the previous exit was faster."
    warn "Scheduled optimizer or auto-heal settings are unchanged and may later change other IPs."
    read -r -p "Type YES to re-pin only the selected nodes: " confirm || return 0
    if [ "${confirm,,}" != yes ]; then log "Cancelled; no nodes were changed."; return 0; fi
    if run_locked repin_selected_nodes selected repin_expected; then
        ok "Selected nodes processed. Skipped nodes were not changed by this action."
    else
        warn "Re-pin did not complete for all selected nodes; review the output."
        return 1
    fi
}

exit_manager() {
    check_root
    load_settings
    while true; do
        draw_header
        ui_title "Fixed Exit IP Manager"
        ui_sep
        show_pins
        ui_choice 1 "Re-pin One Node (same country)"
        ui_choice 2 "Re-pin Selected Nodes (or All Except...)"
        ui_choice 3 "View Country Relay Pool"
        ui_choice 4 "Change Settings (fixed / pool, risk, samples)"
        ui_choice 5 "Return One Node to Rotating Mode (unpin)"
        ui_choice 6 "Optimize speed now (may change fixed IPs)"
        ui_choice 7 "Enable speed optimizer every 6 hours"
        ui_choice 8 "Disable speed optimizer schedule"
        ui_choice 0 "Return to Main Menu"
        ui_sep
        local opt; read -r -p "Selected option: " opt
        case "$opt" in
            1)
                if pick_node_interactive; then
                    run_locked pin_node "$PIN_CODE" "$PIN_NAME" "$PIN_PORT"
                    read -r -p "Press Enter..."
                else
                    sleep 2
                fi ;;
            2)
                repin_selected_menu
                read -r -p "Press Enter..."
                ;;
            3) show_country_pool ;;
            4) run_locked exit_settings; load_settings ;;
            5)
                if pick_node_interactive; then
                    run_locked unpin_node "$PIN_CODE" "$PIN_PORT"; sleep 2
                fi ;;
            6) run_locked optimize_all; read -r -p "Press Enter..." ;;
            7)
                warn "This can automatically change fixed IPs and download test data."
                read -r -p "Type YES to enable: " confirm
                if [ "${confirm,,}" = yes ]; then
                    printf '%s\n' '15 */6 * * * root /usr/local/bin/node-app --optimize >> /var/log/node-app-optimize.log 2>&1' > /etc/cron.d/node_app_optimize
                    chmod 644 /etc/cron.d/node_app_optimize
                    ok "Optimizer scheduled; cron must be running."
                fi ;;
            8) rm -f /etc/cron.d/node_app_optimize; ok "Optimizer schedule disabled."; sleep 1 ;;
            0) return ;;
        esac
    done
}

# Median helpers for the isolated speed optimiser. A decision is never
# sufficient by itself to replace a pin: a successful live verification and
# rollback mechanism are also required.
optimizer_is_better() {
    local current=$1 candidate=$2
    jq -en --argjson a "$current" --argjson b "$candidate" '
      def med: sort | .[length / 2 | floor];
      def valid: type == "array" and length >= 3 and all(.[]; type == "number" and . > 0);
      if ($a.latency | valid | not) or ($b.latency | valid | not) or
         ($a.throughput | valid | not) or ($b.throughput | valid | not) then false
      else ($a.latency | med) as $al | ($b.latency | med) as $bl |
           ($a.throughput | med) as $at | ($b.throughput | med) as $bt |
           ($bt >= $at * 1.20 and $bl <= $al * 1.10) end'
}

# Embedded 3x-ui manager; credentials are never placed on command-line arguments.
xui_manage() {
    check_root
    have python3 && have jq && have openssl || { err "python3, jq, openssl required"; return 1; }
    local idx code name port nodes='[]'
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        nodes=$(jq -c --arg code "$code" --arg name "$name" --arg flag "${EMOJIS[$code]}" --argjson port "$port" '. + [{code:$code,name:$name,flag:$flag,port:$port}]' <<< "$nodes") || return 1
    done
    NODE_APP_BASE="$BASE_DIR" NODE_APP_STATE="$STATE_DIR" NODE_APP_NODES="$nodes" PYTHONIOENCODING=utf-8 python3 - <<'NODE_APP_XUI_PY'
import copy, fcntl, json, os, re, socket, ssl, stat, subprocess, sys, tempfile, termios, time, tty
from contextlib import contextmanager
import urllib.error, urllib.parse, urllib.request

class PanelError(Exception): pass

def color(code, text):
    if sys.stdout.isatty() and not os.environ.get('NO_COLOR') and os.environ.get('TERM') != 'dumb':
        return '\033[' + code + 'm' + text + '\033[0m'
    return text

def header(title, status=None):
    print('\n' + color('1;35', ' ╔════════════════════════════════════════════════════════╗'))
    print(color('1;35', ' ║') + color('1;36', '  ' + title[:54].ljust(54)) + color('1;35', '║'))
    if status is not None:
        api='CONNECTED' if status['api'] else 'FAILED'
        cert='VERIFIED' if status['certificate'] else 'NOT VERIFIED'
        plain='  Status: API ' + api + '  |  TLS: ' + cert
        styled=('  ' + color('1;36', 'Status:') + ' API '
                + color('1;32' if status['api'] else '1;31', api) + '  |  TLS: '
                + color('1;32' if status['certificate'] else '1;33', cert))
        print(color('1;35', ' ║') + styled + ' ' * max(0, 56-len(plain)) + color('1;35', '║'))
    print(color('1;35', ' ╚════════════════════════════════════════════════════════╝'))
    print()

def choice(label, text, style=None):
    # Keep option numbering and arrows identical in the shell and Python menus.
    print('  ' + color('1;36', '[' + label + ']') + color('1;37', ' »') + ' ' + text)

def separator():
    print(color('1;34', '  ' + '─' * 54))

def clean_input(raw):
    if '\ufffd' in raw or any(0xDC80 <= ord(ch) <= 0xDCFF for ch in raw):
        raise PanelError('Invalid UTF-8 terminal input; switch to an English keyboard and try again.')
    return raw.strip()


def read_secret(prompt):
    # API tokens are ASCII. Read from the terminal without echo and show one
    # asterisk per byte. Never fall back to visibly echoing a secret.
    if not sys.stdin.isatty(): raise PanelError('A terminal is required for secure token entry.')
    fd=sys.stdin.fileno()
    try:
        original=termios.tcgetattr(fd)
    except (termios.error, OSError) as exc:
        raise PanelError('Secure terminal input is unavailable.') from exc
    chars=bytearray(); bad=False
    try:
        tty.setcbreak(fd)
        print(prompt,end='',flush=True)
        while True:
            c=os.read(fd,1)
            if not c or c==b'\x04': raise EOFError('Token entry cancelled.')
            if c in (b'\n',b'\r'): break
            if c in (b'\x7f',b'\b'):
                if chars:
                    chars.pop()
                    print('\b \b',end='',flush=True)
                continue
            if c==b'\x03': raise KeyboardInterrupt
            if 32 <= c[0] <= 126:
                chars.extend(c)
                print('*',end='',flush=True)
            else:
                bad=True
    finally:
        termios.tcsetattr(fd,termios.TCSADRAIN,original)
        print('',flush=True)
    if bad:
        raise PanelError('The token must contain ASCII characters only; try again.')
    return chars.decode('ascii')

def obj(value):
    return json.loads(value) if isinstance(value, str) else value

def require(result):
    if not isinstance(result, dict) or result.get('success') is not True:
        raise PanelError('Panel rejected request: ' + str(result.get('msg', 'invalid response') if isinstance(result, dict) else 'invalid response'))
    return result.get('obj')

class Panel:
    def __init__(self, url, token):
        u = urllib.parse.urlsplit(url.strip())
        if u.scheme != 'https' or not u.hostname or u.username or u.password or u.query or u.fragment:
            raise PanelError('Use an HTTPS panel base URL, without /panel, credentials or query.')
        self.base = url.rstrip('/')
        if u.path.rstrip('/').endswith('/panel'):
            self.base = self.base[:-6].rstrip('/')
        self.domain = u.hostname
        self.token = token
        self.opener = urllib.request.build_opener(urllib.request.HTTPSHandler(context=ssl.create_default_context()), NoRedirect())
    def call(self, endpoint, data=None):
        url = self.base + '/panel/api/' + endpoint
        headers = {'Authorization': 'Bearer ' + self.token, 'Accept':'application/json', 'X-Requested-With':'XMLHttpRequest'}
        if data is not None:
            headers['Content-Type']='application/x-www-form-urlencoded'
            data = urllib.parse.urlencode(data).encode()
        request = urllib.request.Request(url, data=data, headers=headers)
        try:
            with self.opener.open(request, timeout=35) as response:
                raw = response.read(8*1024*1024+1)
                if len(raw) > 8*1024*1024: raise PanelError('Panel response too large')
                return require(json.loads(raw))
        except UnicodeDecodeError as exc:
            raise PanelError('Panel API returned invalid UTF-8 (' + endpoint + '); no changes were made.') from exc
        except urllib.error.HTTPError as exc:
            if exc.code in (401, 403):
                raise PanelError('Access denied (HTTP ' + str(exc.code) + '); check the API token and admin permissions.') from exc
            if exc.code == 404:
                raise PanelError('API not found (HTTP 404); check the URL, base path and panel version.') from exc
            raise PanelError('Panel API error (HTTP ' + str(exc.code) + ', ' + endpoint + ').') from exc
        except urllib.error.URLError as exc:
            if isinstance(exc.reason, ssl.SSLCertVerificationError):
                raise PanelError('Panel HTTPS certificate is invalid or does not match the domain.') from exc
            raise PanelError('Panel connection failed; check the domain, port and network.') from exc
        except (ValueError, OSError) as exc:
            raise PanelError('Panel API returned an unreadable response (' + endpoint + ').') from exc
    def inbounds(self):
        result = obj(self.call('inbounds/list'))
        if not isinstance(result, list): raise PanelError('Unsupported inbound API response')
        return result
    def template(self):
        wrapper = obj(self.call('xray/', {}))
        if not isinstance(wrapper,dict) or 'xraySetting' not in wrapper: raise PanelError('Unsupported Xray template API response')
        config = obj(wrapper['xraySetting'])
        if not isinstance(config,dict) or not isinstance(config.get('outbounds'),list) or not isinstance(config.get('routing',{}).get('rules'),list):
            raise PanelError('Unsupported Xray configuration shape')
        return config, wrapper.get('outboundTestUrl','')
    def save(self, config, testurl):
        self.call('xray/update', {'xraySetting':json.dumps(config,ensure_ascii=False), 'outboundTestUrl':testurl})
    def add(self, inbound):
        data = {k: json.dumps(v,ensure_ascii=False) if isinstance(v,(dict,list)) else str(v).lower() if isinstance(v,bool) else str(v) for k,v in inbound.items()}
        result = obj(self.call('inbounds/add',data))
        if not isinstance(result,dict) or not isinstance(result.get('id'),int): raise PanelError('Panel did not return the created inbound ID; inspect panel manually')
        return result
    def delete(self, ident): self.call('inbounds/del/'+str(ident), {})

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise PanelError('Panel redirected request; verify the base path. No token was forwarded.')

def check_cert(panel):
    files = obj(panel.call('server/getWebCertFiles'))
    if not isinstance(files,dict): raise PanelError('Certificate API is not supported')
    cert, key = files.get('webCertFile',''), files.get('webKeyFile','')
    if not cert or not key or not os.path.isfile(cert) or not os.path.isfile(key):
        raise PanelError('Panel certificate/key paths are missing or inaccessible on this server')
    def openssl(*args):
        try:
            result = subprocess.run(['openssl',*args],stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,check=False,timeout=10)
        except subprocess.TimeoutExpired as exc:
            raise PanelError('Certificate check timed out; panel key may be locked.') from exc
        if result.returncode: raise PanelError('TLS certificate or key validation failed')
        return result.stdout
    openssl('x509','-in',cert,'-noout','-checkend','86400','-checkhost',panel.domain)
    cp = openssl('x509','-in',cert,'-pubkey','-noout')
    kp = openssl('pkey','-in',key,'-pubout')
    if cp != kp: raise PanelError('Panel TLS key does not match certificate')
    return cert,key


def check_connection(panel, verbose=True):
    if verbose:
        header('CONNECTION CHECK')
        print('  ' + color('1;36', '[*]') + ' Checking HTTPS and API connection ...', flush=True)
    try:
        inbounds=panel.inbounds()
    except (PanelError, OSError, ValueError) as exc:
        if verbose: print('  ' + color('1;31', '[X]') + ' API connection failed.')
        raise PanelError('Connection failed: ' + str(exc)) from exc
    if verbose:
        print('  ' + color('1;32', '[+]') + ' HTTPS and API connection: SUCCESS')
        print('  ' + color('1;36', '[i]') + ' Panel: ' + panel.domain)
        print('  ' + color('1;36', '[i]') + ' Inbounds at time of check: ' + str(len(inbounds)))
        print('  ' + color('1;36', '[i]') + ' Write access was not tested; an admin token is required.')
    try:
        check_cert(panel)
    except (PanelError, OSError, ValueError) as exc:
        if verbose:
            print('  ' + color('1;33', '[!]') + ' Inbound TLS certificate verification failed: ' + str(exc))
            print('  ' + color('1;33', '[!]') + ' Check the panel certificate before creating inbounds.')
        return {'api':True, 'certificate':False}
    if verbose: print('  ' + color('1;32', '[+]') + ' Panel certificate and key for inbound TLS: VERIFIED')
    return {'api':True, 'certificate':True}

def broad(rule):
    keys=('inboundTag','domain','ip','port','sourcePort','source','user','protocol','attrs')
    return not any(rule.get(k) for k in keys)

def build(code, name, flag, socks, port, domain, cert, key):
    itag, otag = 'node-app-in-'+code, 'node-app-'+code
    inbound={'remark':flag+' '+name,'enable':True,'listen':'','port':port,'protocol':'vless','tag':itag,
             'settings':{'clients':[],'decryption':'none'},
             'streamSettings':{'network':'tcp','security':'tls','tcpSettings':{'header':{'type':'none'}},
                               'tlsSettings':{'serverName':domain,'minVersion':'1.2','maxVersion':'1.3',
                                              'cipherSuites':'','rejectUnknownSni':False,'disableSystemRoot':False,
                                              'enableSessionResumption':False,'alpn':['h2','http/1.1'],
                                              'settings':{'fingerprint':'chrome'},
                                              'certificates':[{'certificateFile':cert,'keyFile':key,
                                                               'ocspStapling':0,'oneTimeLoading':False,
                                                               'usage':'encipherment','buildChain':False}]}},
             'sniffing':{'enabled':False}}
    outbound={'tag':otag,'protocol':'socks','settings':{'servers':[{'address':'127.0.0.1','port':socks}]}}
    rule={'type':'field','inboundTag':[itag],'outboundTag':otag}
    return inbound,outbound,rule

def alloc_port(reserved):
    for port in range(20000,60000):
        if port in reserved: continue
        try:
            with socket.socket(socket.AF_INET,socket.SOCK_STREAM) as sock:
                sock.bind(('0.0.0.0',port))
            reserved.add(port)
            return port
        except OSError: continue
    raise PanelError('No free TCP port in 20000..59999')

def atomic(path, data):
    os.makedirs(os.path.dirname(path),mode=0o700,exist_ok=True)
    fd,tmp=tempfile.mkstemp(prefix='.node-app-',dir=os.path.dirname(path),text=True)
    try:
        with os.fdopen(fd,'w',encoding='utf-8') as f:
            os.fchmod(f.fileno(),0o600); json.dump(data,f,ensure_ascii=False,indent=2); f.flush(); os.fsync(f.fileno())
        os.replace(tmp,path)
    finally:
        if os.path.exists(tmp): os.unlink(tmp)


def credential_directory(root, create=False):
    folder=os.path.join(root, 'private')
    if create:
        try: os.mkdir(folder, 0o700)
        except FileExistsError: pass
    try: info=os.lstat(folder)
    except FileNotFoundError: return None
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.geteuid() or info.st_mode & 0o077:
        raise PanelError('Private directory must be a real directory owned by the current user with mode 700: ' + folder)
    return folder

def load_credentials(root):
    folder=credential_directory(root)
    if folder is None: return None
    path=os.path.join(folder, 'xui-credentials.json')
    try:
        fd=os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
    except FileNotFoundError: return None
    except OSError as exc: raise PanelError('Cannot safely open credentials file; symlinks are not allowed.') from exc
    try:
        info=os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.geteuid() or info.st_mode & 0o077 or info.st_nlink != 1 or info.st_size > 16384:
            raise PanelError('Unsafe credentials file owner or permissions; use mode 600.')
        with os.fdopen(fd,'r',encoding='utf-8') as f:
            fd=-1
            data=json.load(f)
    except (UnicodeDecodeError, ValueError) as exc:
        raise PanelError('Credentials file is corrupt; back it up. It was not overwritten.') from exc
    finally:
        if fd!=-1: os.close(fd)
    if not isinstance(data,dict) or not isinstance(data.get('url'),str) or not isinstance(data.get('token'),str):
        raise PanelError('Credentials file has an invalid format; no changes were made.')
    if not data['url'] or not data['token'] or len(data['token'])>4096 or any(ord(c)<33 or ord(c)>126 for c in data['token']):
        raise PanelError('Saved URL or token is invalid; no changes were made.')
    return data

def save_credentials(root, url, token):
    folder=credential_directory(root, create=True)
    # Refuse to overwrite a pre-existing unsafe or corrupt credential file.
    load_credentials(root)
    atomic(os.path.join(folder, 'xui-credentials.json'), {'url':url, 'token':token})

def delete_credentials(root):
    if load_credentials(root) is None: return False
    os.unlink(os.path.join(root, 'private', 'xui-credentials.json'))
    return True

def backup(root, config, inbounds):
    folder=os.path.join(root,'xui-backups'); os.makedirs(folder,mode=0o700,exist_ok=True)
    path=os.path.join(folder,time.strftime('%Y%m%d-%H%M%S')+'-'+str(time.time_ns())+'.json')
    atomic(path,{'xray':config,'inbounds':inbounds})
    print('  ' + color('1;36', '[backup]') + ' ' + path)

def fixed_nodes():
    base=os.environ['NODE_APP_BASE']; nodes=json.loads(os.environ['NODE_APP_NODES'])
    result={}
    for n in nodes:
        code=n['code']; port=n['port']; path=os.path.join(os.environ.get('NODE_APP_STATE',os.path.join(base,'state')),f'node_{code}_{port}.json'); conf=os.path.join(base,f'node_{code}_{port}.conf')
        try:
            with open(path, encoding='utf-8') as f: st=json.load(f)
            with open(conf, encoding='utf-8') as f: cfg=f.read()
            fps=st['fingerprints']; ip=st['exit_ip']
            if len(fps)!=1 or not re.fullmatch('[A-Fa-f0-9]{40}',fps[0]) or not ip: continue
            if not re.search(r'^ExitNodes\s+\$'+fps[0]+r'\s*$',cfg,re.M): continue
            if not re.search(r'^StrictNodes\s+1\s*$',cfg,re.M): continue
            try:
                with socket.create_connection(('127.0.0.1',port),timeout=1): pass
            except OSError: continue
            result[code]=n
        except (OSError, ValueError, KeyError, TypeError): continue
    return result

def stable_inbounds(items):
    # Traffic counters change continuously and are not configuration edits.
    keys=('id','tag','port','protocol','enable','settings','streamSettings')
    return sorted([{k:obj(i.get(k)) if k in ('settings','streamSettings') and i.get(k) is not None else i.get(k) for k in keys} for i in items], key=lambda i: i.get('id') or 0)

def get_choices(prompt, options):
    codes=sorted(options)
    header('SELECT COUNTRIES')
    if not codes:
        print('  [!] No countries are available to select.')
        return []
    for number, code in enumerate(codes, 1):
        item=options[code]
        name=item.get('name', code) if isinstance(item,dict) else code
        flag=item.get('flag', '') if isinstance(item,dict) else ''
        choice(str(number).zfill(2), (flag + ' ' if flag else '') + code + ' - ' + name, '1;36')
    separator()
    choice('99', 'All countries (ALL)', '1;33')
    choice('0', 'Back', '1;31')
    print('\n  Example: 1,3 or US,CA  |  ALL = all countries')
    raw=clean_input(input('  ' + prompt + ' [0 / 99 / codes]: ')).upper()
    if not raw or raw=='0': return []
    if raw in ('ALL','99'): return codes
    chosen=[]
    for part in re.split(r'[\s,،]+',raw):
        if not part: continue
        if part.isascii() and part.isdigit() and 1 <= int(part) <= len(codes):
            code=codes[int(part)-1]
        else:
            code=part
        if code not in options: raise PanelError('Invalid selection: ' + part + '; no changes were made.')
        if code not in chosen: chosen.append(code)
    return chosen

def load_state(path, panel):
    if not os.path.exists(path): return {'panel':panel.base,'countries':{}}
    try:
        with open(path, encoding='utf-8') as f: state=json.load(f)
    except UnicodeDecodeError as exc:
        raise PanelError('State file is not valid UTF-8: ' + path + '. Back up the file; do not delete it.') from exc
    if state.get('panel') != panel.base or not isinstance(state.get('countries'),dict):
        raise PanelError('State belongs to another panel or is invalid; no changes made')
    return state

def add_countries(panel, root, state, path, codes, nodes):
    codes=list(dict.fromkeys(codes))
    if not codes: return
    results={c:('not added','not processed') for c in codes}
    def report():
        header('ADD COUNTRIES REPORT')
        for code in codes:
            label,reason=results[code]
            print('  {}  |  {}{}'.format(code,label,('  |  '+reason) if reason else ''))
    try:
        ins=panel.inbounds(); config,testurl=panel.template()
        tags={x.get('tag') for x in ins}; outs={x.get('tag') for x in config['outbounds']}
        rules=config['routing']['rules']; new_codes=[]; stale={}
        for c in codes:
            itag='node-app-in-'+c; otag='node-app-'+c
            matched_in=[i for i in ins if i.get('tag')==itag]
            matched_out=[o for o in config['outbounds'] if o.get('tag')==otag]
            related=[r for r in rules if r.get('outboundTag')==otag or r.get('inboundTag')==itag or
                     (isinstance(r.get('inboundTag'),list) and itag in r['inboundTag'])]
            rec=state['countries'].get(c)
            if c in state['countries']:
                if not isinstance(rec,dict) or rec.get('phase')!='complete':
                    results[c]=('not added','incomplete saved state; inspect panel and backup'); continue
                exact=[r for r in related if r.get('inboundTag')==[itag] and r.get('outboundTag')==otag]
                if (rec.get('inboundTag')==itag and rec.get('outboundTag')==otag and len(matched_in)==1
                    and len(matched_out)==1 and len(exact)==1 and matched_in[0].get('id')==rec.get('id')
                    and matched_in[0].get('port')==rec.get('port')):
                    results[c]=('already exists','skipped without changes'); continue
                # Recreate only when all known managed objects and the recorded ID are absent.
                # An ID reused by another inbound or any remaining tag/rule is ambiguous.
                if (rec.get('inboundTag')==itag and rec.get('outboundTag')==otag
                    and not matched_in and not matched_out and not related
                    and not any(i.get('id')==rec.get('id') for i in ins)):
                    stale[c]=copy.deepcopy(rec); new_codes.append(c); continue
                results[c]=('not added','existing objects or saved state differ; review required'); continue
            if matched_in or matched_out or related:
                results[c]=('not added','conflicting unmanaged tag or route; review required'); continue
            new_codes.append(c)
        already=[c for c in codes if results[c][0]=='already exists']
        if already: print('  '+color('1;36','[i]')+' Already managed; skipping: '+', '.join(already))
        if not new_codes:
            print('  [i] No new countries can be added; existing settings are unchanged.'); return
        if any(broad(x) for x in rules):
            for c in new_codes: results[c]=('not added','broad routing rule may shadow new routes')
            return
        try: cert,key=check_cert(panel)
        except (PanelError,OSError,ValueError) as exc:
            for c in new_codes: results[c]=('not added','TLS certificate check failed: '+str(exc))
            return
        used={x.get('port') for x in ins if isinstance(x.get('port'),int)};plans=[]
        for c in new_codes:
            try:
                n=nodes[c]; p=alloc_port(used)
                plans.append((c,build(c,n['name'],n['flag'],n['port'],p,panel.domain,cert,key)))
                results[c]=('not added','awaiting confirmation')
            except (PanelError,OSError,ValueError,KeyError,TypeError) as exc:
                results[c]=('not added','planning failed: '+str(exc))
        if not plans: return
        header('CONFIRM ADD')
        for c,(ib,_,_) in plans:
            print('  '+color('1;32',c)+'  |  inbound: '+str(ib['port'])+'  ->  SOCKS: '+str(nodes[c]['port']))
            if c in stale: print('    [i] Old managed objects and ID are absent; recreate and replace stale state.')
        print('\n  [!] Xray may reload or restart; no clients will be created.')
        if clean_input(input('  Type YES to confirm: ')).lower()!='yes':
            for c,_ in plans: results[c]=('not added','cancelled')
            return
        backup(root,config,ins)
        if stale:
            backup_dir=os.path.join(root,'xui-backups')
            atomic(os.path.join(backup_dir,'state-'+str(time.time_ns())+'.json'),state)
        fresh,_=panel.template()
        if fresh!=config or stable_inbounds(panel.inbounds())!=stable_inbounds(ins):
            for c,_ in plans: results[c]=('not added','panel changed during confirmation; retry')
            return
        for idx,(code,(ib,out,rule)) in enumerate(plans):
            try:
                # API failure may occur after the server committed a write. Never
                # continue to another mutation when the result is uncertain.
                result=panel.add(ib); ident=result['id']
                if result.get('tag')!=ib['tag']:
                    raise PanelError('panel returned unexpected tag for inbound '+str(ident))
                state['countries'][code]={'id':ident,'inboundTag':ib['tag'],'outboundTag':out['tag'],'port':ib['port'],'phase':'inbound-created'}
                atomic(path,state)
                new=copy.deepcopy(config); new['outbounds'].append(out); new['routing']['rules'].append(rule)
                fresh,_=panel.template()
                if fresh!=config: raise PanelError('Xray template changed; refusing to overwrite')
                panel.save(new,testurl)
                actual,_=panel.template()
                if actual!=new: raise PanelError('Xray update not confirmed')
                state['countries'][code]['phase']='complete';atomic(path,state);config=new
                results[code]=('added','')
                print('  '+color('1;32','[+]')+' '+code+' added.')
            except (PanelError,OSError,ValueError,KeyError,TypeError) as exc:
                results[code]=('not added','possibly partial; inspect panel and backup: '+str(exc))
                for later,_ in plans[idx+1:]: results[later]=('not added','stopped after uncertain panel change')
                break
    except (PanelError,OSError,ValueError,KeyError,TypeError) as exc:
        for c in codes:
            if results[c][1] in ('not processed','awaiting confirmation'):
                results[c]=('not added','panel or backup error: '+str(exc))
    finally:
        report()


def del_countries(panel, root, state, path, codes):
    if not codes: return
    ins=panel.inbounds(); config,testurl=panel.template()
    rules=config['routing']['rules']; outbounds=config['outbounds']; plans=[]; blocked=[]
    def countref(value, tag):
        if isinstance(value,dict): return sum(countref(v,tag) for v in value.values())
        if isinstance(value,list): return sum(countref(v,tag) for v in value)
        return int(isinstance(value,str) and value==tag)
    for c in dict.fromkeys(codes):
        rec=state['countries'].get(c)
        if not isinstance(rec,dict) or rec.get('outboundTag')!='node-app-'+c:
            blocked.append((c,'invalid recorded outbound tag')); continue
        otag=rec['outboundTag']; matching_out=[o for o in outbounds if o.get('tag')==otag]
        linked=[r for r in rules if r.get('outboundTag')==otag]
        issue=None; tags=[]
        if len(matching_out)>1: issue='duplicate outbound tags'
        for rule in linked:
            candidate=rule.get('inboundTag')
            if not isinstance(candidate,list) or not candidate or not all(isinstance(t,str) and t for t in candidate):
                issue='route is broad or has invalid inbound tags'; break
            if set(rule)-{'type','inboundTag','outboundTag'} or rule.get('type','field')!='field':
                issue='route has additional matching conditions'; break
            tags.extend(candidate)
        if not linked:
            # Only the exact recorded inbound tag is eligible without a route.
            itag=rec.get('inboundTag')
            if itag!='node-app-in-'+c: issue='missing route and unrecognized recorded inbound tag'
            else: tags=[itag]
        tags=list(dict.fromkeys(tags)); matched=[]
        for tag in tags:
            found=[i for i in ins if i.get('tag')==tag]
            if len(found)>1: issue='multiple inbounds share tag '+tag; break
            if not found: continue
            inbound=found[0]
            if not isinstance(inbound.get('id'),int): issue='inbound has invalid ID'; break
            settings=obj(inbound.get('settings') or {})
            if not isinstance(settings,dict) or not isinstance(settings.get('clients',[]),list):
                issue='inbound has invalid client settings'; break
            # Refuse to remove an inbound referenced by any other route.
            if any(r not in linked and (r.get('inboundTag')==tag or
                   (isinstance(r.get('inboundTag'),list) and tag in r['inboundTag'])) for r in rules):
                issue='inbound '+tag+' is used by another route'; break
            matched.append((inbound,len(settings.get('clients',[]))))
        # Other references to the outbound must not be silently overwritten.
        if matching_out and countref(config,otag)!=1+len(linked): issue='outbound has additional references'
        if issue: blocked.append((c,issue)); continue
        plans.append({'code':c,'outbound':otag,'routes':linked,'inbounds':matched})
    # Never delete the same inbound twice or across different selected countries.
    owners={}
    for plan in plans:
        for inbound,_ in plan['inbounds']:
            owners.setdefault(inbound['id'],[]).append(plan['code'])
    shared={c for cs in owners.values() if len(cs)>1 for c in cs}
    if shared:
        blocked.extend((c,'inbound shared by selected countries') for c in sorted(shared))
        plans=[plan for plan in plans if plan['code'] not in shared]
    if blocked:
        print('  '+color('1;33','[!]')+' Skipped because identification is unsafe:')
        for c,issue in blocked: print('      '+c+': '+issue)
    if not plans:
        print('  [i] No selected countries can be safely identified; no changes made.'); return
    header('CONFIRM DELETE')
    print('  [!] Listed inbounds and their routes/outbounds will be deleted.')
    print('  [!] No Delete All Clients API is called. Clients lose access through these inbounds.')
    print('  [!] 3x-ui 3.12 detaches clients; other versions may differ. Back up the panel first.')
    print('  [!] Failure may leave partial changes; inspect the panel and backup before retrying.')
    for plan in plans:
        print('  '+plan['code']+' | outbound: '+plan['outbound']+' | routes: '+str(len(plan['routes'])))
        if not plan['inbounds']: print('    No linked inbound found; remaining managed objects/state will be removed.')
        for inbound,count in plan['inbounds']:
            print('    inbound ID: {} | tag: {} | port: {} | clients: {}'.format(inbound['id'],inbound.get('tag','?'),inbound.get('port','?'),count))
    print('  [!] Xray may reload; this action can interrupt connected users.')
    if clean_input(input('  Type YES to confirm: ')).lower()!='yes':
        print('  Operation cancelled.'); return
    backup(root,config,ins)
    fresh,_=panel.template()
    if fresh!=config or stable_inbounds(panel.inbounds())!=stable_inbounds(ins):
        raise PanelError('Panel changed during confirmation; no changes made; retry.')
    for plan in plans:
        c=plan['code']; rec=state['countries'][c]; new=copy.deepcopy(config)
        new['routing']['rules']=[r for r in new['routing']['rules'] if r not in plan['routes']]
        new['outbounds']=[o for o in new['outbounds'] if o.get('tag')!=plan['outbound']]
        fresh,_=panel.template()
        if fresh!=config: raise PanelError('Xray template changed; refusing to overwrite.')
        panel.save(new,testurl)
        actual,_=panel.template()
        if actual!=new: raise PanelError(c+': Xray update not confirmed; inspect the panel and backup.')
        rec['phase']='route-removed'; atomic(path,state); config=new
        for expected,_ in plan['inbounds']:
            now={i.get('id'):i for i in panel.inbounds()}.get(expected['id'])
            if not now or stable_inbounds([now])!=stable_inbounds([expected]):
                raise PanelError(c+': inbound changed after route removal; inspect panel and backup.')
            panel.delete(expected['id'])
            if any(i.get('id')==expected['id'] for i in panel.inbounds()):
                raise PanelError(c+': inbound deletion not confirmed; inspect panel and backup.')
        del state['countries'][c]; atomic(path,state)
        print('  '+color('1;32','[+]')+' '+c+' deleted.')


def panel_lock_owners(path):
    # /proc/locks identifies actual kernel lock owners; fuser alone also lists
    # processes that merely have a file open. Never send a signal or remove it.
    try:
        st=os.stat(path)
        with open('/proc/locks', encoding='ascii') as entries:
            records=list(entries)
    except OSError:
        return []
    result=[]
    for line in records:
        fields=line.split()
        if len(fields)<6 or fields[1]!='FLOCK': continue
        try:
            major,minor,inode=fields[5].split(':')
            if (int(major,16),int(minor,16),int(inode)) != (os.major(st.st_dev),os.minor(st.st_dev),st.st_ino): continue
            pid=int(fields[4])
            if pid <= 0: continue
            try:
                with open('/proc/'+str(pid)+'/comm',encoding='utf-8',errors='replace') as proc:
                    name=proc.read(100).strip()
                name=re.sub(r'[^A-Za-z0-9_.-]', '?', name)
            except OSError: name='unknown'
            if (pid,name) not in result: result.append((pid,name))
        except (ValueError, IndexError): continue
    return result

def panel_lock_summary(root):
    path=os.path.join(root,'xui.lock')
    with open(path,'a') as lock:
        try:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError:
            owners=panel_lock_owners(path)
            return False, owners
        fcntl.flock(lock,fcntl.LOCK_UN)
        return True, []

def show_panel_lock(root):
    header('3X-UI LOCK STATUS')
    free,owners=panel_lock_summary(root)
    if free:
        print('  ' + color('1;32','[+]') + ' Lock is available; operations may proceed.')
    else:
        print('  ' + color('1;33','[!]') + ' The lock is held by another process.')
        if owners:
            for pid,name in owners: print('  ' + color('1;36','[i]') + ' PID: ' + str(pid) + '  |  process: ' + name)
        else: print('  [i] Could not identify the PID from /proc/locks.')
        print('  Check the previous session; do not delete the lock file.')
        print('  If unsure, share the PID with support.')

@contextmanager
def panel_mutation_lock(root):
    # Keep menus usable; serialize only operations that modify panel state.
    with open(os.path.join(root, 'xui.lock'), 'a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            owners=panel_lock_owners(os.path.join(root,'xui.lock'))
            info=', '.join('PID '+str(pid)+' ('+name+')' for pid,name in owners) if owners else 'PID unknown'
            raise PanelError('3x-ui lock is in use: ' + info + '. No changes were made. Select option 5 for details.') from exc
        try:
            yield
        finally:
            fcntl.flock(lock, fcntl.LOCK_UN)

def connect_panel(root, path, force_new=False):
    saved=load_credentials(root)
    current=None if force_new else saved
    while True:
        if current is None:
            header('3X-UI MANAGER - CONNECT')
            print('  The panel must be on this server with valid HTTPS.')
            print('  After connecting, the URL and token are saved locally with restricted access.')
            print('  The token is stored unencrypted. Do not share it.\n')
            url=clean_input(input('  Panel URL (https://domain:port/base-path; 0 = back): '))
            if not url or url=='0': return None
            token=clean_input(read_secret('  Admin API token: '))
            if not token: raise PanelError('Token cannot be empty.')
            current={'url':url,'token':token}
        else:
            print('  ' + color('1;36','[*]') + ' Using saved panel credentials.')
        try:
            panel=Panel(current['url'],current['token'])
            status=check_connection(panel)
            # Do not switch the credentials if managed state belongs to a different panel.
            load_state(path,panel)
        except (PanelError, OSError, ValueError) as exc:
            print('\n  ' + color('1;31','[!]') + ' ' + str(exc))
            separator()
            choice('1', 'Retry connection', '1;36')
            choice('2', 'Change URL / token', '1;33')
            choice('0', 'Back', '1;31')
            opt=clean_input(input('  Enter choice [0-2]: '))
            if opt=='1': continue
            if opt=='2': current=None; continue
            return None
        if saved is None or current != saved:
            save_credentials(root,panel.base,current['token'])
            print('  ' + color('1;32','[+]') + ' URL and token saved with restricted access.')
        return panel,status

def main():
    root=os.environ['NODE_APP_BASE']; os.makedirs(root,mode=0o700,exist_ok=True)
    path=os.path.join(root,'xui-managed.json')
    connected=connect_panel(root,path)
    if connected is None: return
    panel,status=connected
    while True:
        header('3X-UI MANAGER', status)
        separator()
        choice('1', 'Add Countries to 3x-ui')
        choice('2', 'Delete Managed Countries', '1;33')
        choice('3', 'View Managed Countries', '1;36')
        choice('4', 'Recheck Connection and Certificate', '1;35')
        choice('5', 'View Lock Status and Process ID', '1;33')
        choice('6', 'Change Panel URL or API Token', '1;36')
        choice('7', 'Delete Saved Credentials', '1;31')
        separator()
        choice('0', 'Return to Main Menu', '1;31')
        try:
            action=clean_input(input('\n  Enter choice [0-7]: '))
            if action=='0': return
            if action=='1':
                nodes=fixed_nodes(); codes=get_choices('Add',nodes)
                if codes:
                    with panel_mutation_lock(root):
                        state=load_state(path,panel)
                        add_countries(panel,root,state,path,codes,nodes)
            elif action=='2':
                state=load_state(path,panel); codes=get_choices('Delete',state['countries'])
                if codes:
                    with panel_mutation_lock(root):
                        state=load_state(path,panel)
                        if any(c not in state['countries'] for c in codes):
                            raise PanelError('Managed countries changed; review the list and retry.')
                        del_countries(panel,root,state,path,codes)
            elif action=='7':
                print('  [!] Only the URL and token will be deleted; nodes, inbounds and routes are unchanged.')
                if clean_input(input('  Type YES to confirm: ')).lower()=='yes':
                    if delete_credentials(root): print('  [+] Saved credentials deleted.')
                    else: print('  [i] No credentials are saved.')
                    return
            elif action=='6':
                changed=connect_panel(root,path,force_new=True)
                if changed is not None: panel,status=changed
            elif action=='5':
                show_panel_lock(root)
            elif action=='4':
                status={'api':False, 'certificate':False}
                status=check_connection(panel, verbose=False)
            elif action=='3':
                state=load_state(path,panel)
                header('MANAGED COUNTRIES')
                if not state['countries']: print('  No managed countries have been added yet.')
                for code, rec in sorted(state['countries'].items()):
                    print('  ' + color('1;36', code) + '  |  inbound port: ' + str(rec.get('port','?')) + '  |  ' + str(rec.get('phase','?')))
                separator()
                choice('0', 'Return to 3x-ui Manager', '1;31')
                while True:
                    if clean_input(input('\n  Enter choice [0]: '))=='0': break
                    print('  ' + color('1;33','[!]') + ' Enter 0 to return.')
            else:
                raise PanelError('Invalid choice; enter a number from 0 to 7.')
        except (PanelError, OSError, ValueError, KeyError) as exc:
            print('\n  ' + color('1;31', '[!]') + ' ' + str(exc),file=sys.stderr)

if __name__ == '__main__':
    try:
        # Python source comes from a heredoc, so menu input must use the tty.
        sys.stdin = open('/dev/tty', 'r', encoding='utf-8', errors='replace')
        main()
    except (PanelError, OSError, ValueError, EOFError, KeyboardInterrupt) as exc:
        print('\n  [!] 3x-ui Manager: ',str(exc),file=sys.stderr); sys.exit(1)
NODE_APP_XUI_PY
}

# ================= ISOLATED SPEED OPTIMIZER =================
# Test traffic uses 3 x 256 KiB downloads per route. A Tor test instance is
# isolated from live nodes; no active config is touched until comparison passes.
optimizer_metrics() {
    local port=$1 bytes=${2:-262144} i cred row lat speed size result='[]'
    [[ "$bytes" =~ ^[1-9][0-9]*$ ]] && [ "$bytes" -le 1048576 ] || return 1
    for i in 1 2 3; do
        cred="u${RANDOM}${RANDOM}:p${RANDOM}${RANDOM}"
        row=$(curl -fsS --max-time 35 --connect-timeout 20 \
            --socks5-hostname "127.0.0.1:$port" --proxy-user "$cred" \
            -o /dev/null -w '%{time_starttransfer} %{speed_download} %{size_download}' \
            "https://speed.cloudflare.com/__down?bytes=${bytes}" 2>/dev/null) || return 1
        read -r lat speed size <<< "$row"
        [[ "$lat" =~ ^[0-9]+([.][0-9]+)?$ && "$speed" =~ ^[0-9]+([.][0-9]+)?$ && "$size" =~ ^[0-9]+$ ]] || return 1
        [ "$size" -ge "$((bytes * 9 / 10))" ] || return 1
        lat=$(awk -v x="$lat" 'BEGIN {printf "%.0f", x * 1000}')
        [ "$lat" -gt 0 ] || return 1
        result=$(jq -c --argjson l "$lat" --argjson s "$speed" '. + [{latency:$l,throughput:$s}]' <<< "$result") || return 1
    done
    jq -c '{latency:map(.latency),throughput:map(.throughput)}' <<< "$result"
}

optimizer_temp_diagnostics() {
    local dir=$1
    local data_dir=${2:-$dir/data} shown=0
    warn "Temporary Tor diagnostics for $dir:"
    if [ -s "$dir/start.log" ]; then
        echo "--- start.log (last 30 lines) ---" >&2
        tail -n 30 "$dir/start.log" >&2
        shown=1
    fi
    if [ -s "$dir/tor.log" ]; then
        echo "--- tor.log (last 30 lines) ---" >&2
        tail -n 30 "$dir/tor.log" >&2
        shown=1
    elif [ -s "$data_dir/notices.log" ]; then
        echo "--- notices.log (last 30 lines) ---" >&2
        tail -n 30 "$data_dir/notices.log" >&2
        shown=1
    fi
    [ "$shown" -eq 1 ] || warn "No Tor log output was found."
    return 0
}

optimizer_temp_start() {
    local dir=$1 port=$2 line=$3
    local data_dir=${4:-$dir/data} user conf logfile=$dir/tor.log
    user=$(tor_user); conf="$dir/torrc"
    mkdir -p "$dir" "$data_dir" || return 1
    render_torrc "$port" "$line" 127.0.0.1 "$data_dir" "$logfile" > "$conf" || return 1
    echo "PidFile $dir/tor.pid" >> "$conf"
    chown -R "$user:$user" "$dir" "$data_dir" || return 1
    # Root opens the diagnostic log intentionally.
    # shellcheck disable=SC2024
    if ! sudo -u "$user" tor -f "$conf" 9>&- > "$dir/start.log" 2>&1; then
        optimizer_temp_diagnostics "$dir" "$data_dir"
        return 1
    fi
    if [ ! -s "$dir/tor.pid" ]; then
        optimizer_temp_diagnostics "$dir" "$data_dir"
        return 1
    fi
    if [ -t 1 ] && [ -t 2 ]; then
        if ! ( PROBE_TIMEOUT=3; wait_socks_with_progress "$port" "${TOR_BOOTSTRAP_TIMEOUT:-90}" "$logfile" ); then
            optimizer_temp_diagnostics "$dir" "$data_dir"
            return 1
        fi
    elif ! ( PROBE_TIMEOUT=10; wait_socks "$port" "${TOR_BOOTSTRAP_TIMEOUT:-90}" ); then
        optimizer_temp_diagnostics "$dir" "$data_dir"
        return 1
    fi
    return 0
}

# A restricted fingerprint list is useful for quality, but it can make
# bootstrap fail when the country has very few eligible relays. Retry once
# with ordinary country routing; all candidates are still filtered afterward.
# The data directory is deliberately persistent: cached guards/descriptors
# make subsequent bootstraps much faster than a fresh mktemp directory.
optimizer_temp_start_discovery() {
    local dir=$1 port=$2 code=$3 restricted=$4
    local data_dir=${5:-$dir/data}
    if optimizer_temp_start "$dir" "$port" "$restricted" "$data_dir"; then
        return 0
    fi
    warn "$code: restricted discovery Tor failed; retrying with country-based routing..."
    # Do not remove a possibly running Tor process unless its pid is known.
    if [ ! -s "$dir/tor.pid" ]; then
        err "$code: no temporary Tor pid was created; cannot safely retry."
        return 1
    fi
    if ! optimizer_temp_stop "$dir"; then
        err "$code: could not stop failed temporary Tor; files retained at $dir"
        return 1
    fi
    rm -f "$dir/tor.pid" "$dir/torrc" "$dir/start.log" "$dir/tor.log"
    optimizer_temp_start "$dir" "$port" "ExitNodes {${code,,}}" "$data_dir"
}

optimizer_temp_stop() {
    local dir=$1 pid i
    if [ -s "$dir/tor.pid" ]; then
        read -r pid < "$dir/tor.pid"
        if [[ "$pid" =~ ^[0-9]+$ ]]; then
            kill "$pid" 2>/dev/null || true
            for i in 1 2 3 4 5 6 7 8 9 10; do
                kill -0 "$pid" 2>/dev/null || break
                sleep 0.5
            done
            kill -0 "$pid" 2>/dev/null && { warn "Temporary Tor process did not exit (pid $pid)"; return 1; }
        fi
        rm -f "$dir/tor.pid"
    fi
}

optimizer_free_port() {
    python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}

optimizer_verify_three() {
    local port=$1 expected=$2 res i
    for i in 1 2 3; do
        res=$(probe_through "$port") || return 1
        [ "${res% *}" = "$expected" ] || return 1
    done
}

# Measure one fingerprint on an isolated, temporary Tor process. Both IP
# checks bracket the downloads so a result is not attributed to another exit.
measure_exit_speed() (
    local code=$1 fp=$2 ip=$3 tmp port metrics
    tmp=$(mktemp -d) || return 1
    trap 'if optimizer_temp_stop "$tmp"; then rm -rf "$tmp"; else warn "Temporary Tor files retained at $tmp"; fi' EXIT
    port=$(optimizer_free_port) || return 1
    optimizer_temp_start "$tmp" "$port" "ExitNodes \$$fp" || return 1
    optimizer_verify_three "$port" "$ip" || return 1
    metrics=$(optimizer_metrics "$port" 1048576) || return 1
    optimizer_verify_three "$port" "$ip" || return 1
    printf '%s\n' "$metrics"
)

# Input/output retain the original nine-column selection format. A reused Tor
# supplies lightweight latency observations; bounded deep tests add median
# throughput/latency and the combined quality score. Never fall back to an
# unmeasured or over-risk exit if the benchmark fails. The optional fifth
# argument receives the internal 11-column metrics for the optimizer.
rank_exits_by_speed() (
    local code=$1 ranked=$2 required=${3:-1} probe_port=${4:-} metrics_out=${5:-}
    local max=${SPEED_SEARCH_CANDIDATES:-2}
    local row score ip fp risk lat nick cw up net24 metrics values speed medianlat
    local tested=0 results=0 result_file obs_file light_file pool meta bw age newscore
    local fallback_limit medianlat_obs
    [[ "$max" =~ ^[1-6]$ ]] || { err "SPEED_SEARCH_CANDIDATES must be between 1 and 6."; return 1; }
    [[ "$required" =~ ^[1-4]$ ]] || return 1
    [ "$max" -ge "$required" ] || max=$required
    [[ "$RISK_MAX" =~ ^[0-9]+$ ]] || RISK_MAX=50

    # The caller normally supplies the already-bootstrapped discovery Tor.
    # The fallback keeps this function useful to older callers.
    if [ -z "$probe_port" ]; then
        local idx node_code node_name node_port
        for idx in "${ORDER[@]}"; do
            IFS=':' read -r node_code node_name node_port <<< "${NODES[$idx]}"
            [ "$node_code" = "$code" ] && { probe_port=$node_port; break; }
        done
    fi
    [ -n "$probe_port" ] || { err "$code: no Tor port for lightweight probes."; return 1; }

    result_file=$(mktemp) || return 1
    obs_file=$(mktemp) || { rm -f "$result_file"; return 1; }
    light_file=$(mktemp) || { rm -f "$result_file" "$obs_file"; return 1; }
    trap 'rm -f "$result_file" "$obs_file" "$light_file"' EXIT
    if [ -n "$metrics_out" ]; then : > "$metrics_out" || return 1; fi
    pool=$(pool_fetch "$code" 2>/dev/null || true)

    # Reuse one Tor process for a small latency sample. No per-candidate Tor
    # bootstrap is needed for this pass; deep tests are reserved for finalists.
    log "$code: ${LIGHTWEIGHT_PROBES:-5} lightweight latency probes on reused Tor..."
    sample_exit_observations "$probe_port" "${LIGHTWEIGHT_PROBES:-5}" > "$obs_file" || true

    # Refresh latencies and the quality score before choosing deep-test finalists.
    while IFS= read -r row; do
        [ -n "$row" ] || continue
        IFS=$'\t' read -r score ip fp risk lat nick cw up net24 <<< "$row"
        [[ "$fp" =~ ^[A-Fa-f0-9]{40}$ && "$risk" =~ ^[0-9]+$ ]] || continue
        [ "$risk" -le "$RISK_MAX" ] || continue
        medianlat_obs=$(awk -F'\t' -v ip="$ip" '$1 == ip {print $2}' "$obs_file" \
            | sort -n | awk '{v[NR]=$1} END {if (NR) print v[int((NR+1)/2)]}')
        [ -n "$medianlat_obs" ] && lat=$medianlat_obs
        cw=${cw:-0}; up=${up:-0}; bw=0; age=0
        if [ -n "$pool" ]; then
            meta=$(relay_meta "$pool" "$fp")
            bw=$(cut -f7 <<< "$meta"); age=$(cut -f8 <<< "$meta")
            bw=${bw:-0}; age=${age:-0}
        fi
        newscore=$(score_exit "$risk" "$lat" "$cw" "$up" "$bw" "$age")
        [ -n "$net24" ] || net24=$(cut -d. -f1-3 <<< "$ip")
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$newscore" "$ip" "$fp" "$risk" "$lat" "$nick" "$cw" "$up" "$net24" >> "$light_file"
    done <<< "$ranked"
    [ -s "$light_file" ] || { err "$code: no eligible exits to benchmark."; return 1; }
    # Preserve network diversity after recomputing scores; the final selector
    # applies the same /24 and /16 rules again with a safe fallback.
    sort -t $'\t' -k1,1nr -k5,5n "$light_file" |
        awk -F'\t' 'BEGIN {OFS="\t"} {
            split($2, a, /\./); n16=a[1] "." a[2];
            if (seen24[$9]++) $1 -= 15;
            if (seen16[n16]++) $1 -= 5;
            print
        }' |
        sort -t $'\t' -k1,1nr -k5,5n -o "$light_file" || return 1

    # Deep-test the bounded shortlist. If a finalist fails, a small fallback
    # window looks for enough verified exits without testing the whole pool.
    fallback_limit=$((max + 2))
    [ "$fallback_limit" -gt 6 ] && fallback_limit=6
    local -A tested_fps=()
    while IFS= read -r row; do
        [ -n "$row" ] || continue
        IFS=$'\t' read -r score ip fp risk lat nick cw up net24 <<< "$row"
        [[ "$fp" =~ ^[A-Fa-f0-9]{40}$ && "$risk" =~ ^[0-9]+$ ]] || continue
        [ "$risk" -le "$RISK_MAX" ] || continue
        [ -z "${tested_fps[$fp]:-}" ] || continue
        if [ "$tested" -ge "$fallback_limit" ]; then break; fi
        if [ "$tested" -ge "$max" ] && [ "$results" -ge "$required" ]; then break; fi
        tested_fps[$fp]=1
        tested=$((tested + 1))
        log "$code: deep-testing finalist $tested ($ip; 3 x 1 MiB downloads)..."
        if ! metrics=$(measure_exit_speed "$code" "$fp" "$ip"); then
            warn "$code: speed test failed for $ip; skipping."
            continue
        fi
        values=$(jq -er '
          def median: sort | .[length / 2 | floor];
          def valid: type == "array" and length == 3 and all(.[]; type == "number" and . > 0);
          if (.latency|valid) and (.throughput|valid) then
            [(.throughput|median),(.latency|median)] | @tsv
          else error("invalid benchmark") end' <<< "$metrics" 2>/dev/null) || {
            warn "$code: invalid speed results for $ip; skipping."; continue;
        }
        IFS=$'\t' read -r speed medianlat <<< "$values"
        [[ "$speed" =~ ^[0-9]+([.][0-9]+)?$ && "$medianlat" =~ ^[0-9]+$ ]] || continue
        cw=${cw:-0}; up=${up:-0}; bw=0; age=0
        if [ -n "$pool" ]; then
            meta=$(relay_meta "$pool" "$fp")
            bw=$(cut -f7 <<< "$meta"); age=$(cut -f8 <<< "$meta")
            bw=${bw:-0}; age=${age:-0}
        fi
        newscore=$(score_exit "$risk" "$medianlat" "$cw" "$up" "$bw" "$age" "$speed")
        [ -n "$net24" ] || net24=$(cut -d. -f1-3 <<< "$ip")
        # Ten/eleven columns are internal; the public result remains nine columns.
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$newscore" "$ip" "$fp" "$risk" "$medianlat" "$nick" "$cw" "$up" "$net24" "$speed" "$medianlat" >> "$result_file"
        log "$code: $ip median download $(awk -v s="$speed" 'BEGIN {printf "%.2f", s*8/1000000}') Mbps; latency ${medianlat} ms."
        results=$((results + 1))
    done < "$light_file"

    if [ "$results" -lt "$required" ]; then
        warn "$code: only $results speed-tested exits available; $required required."
        return 1
    fi
    if [ -n "$metrics_out" ]; then cp "$result_file" "$metrics_out" || return 1; fi
    # Combined quality score first, then throughput and latency as tie-breakers.
    sort -t $'\t' -k1,1nr -k10,10nr -k11,11n "$result_file" | cut -f1-9
)

optimizer_restore() {
    local code=$1 port=$2 conf=$3 state=$4 backup=$5
    cp -p "$backup/config" "$conf" || { err "$code: could not restore torrc from $backup"; return 1; }
    cp -p "$backup/state" "$state" || { err "$code: could not restore state from $backup"; return 1; }
    start_node "$code" "$port"
    warn "$code: old configuration restored; verify with node-app --doctor."
}

optimize_one() (
    local code=$1 name=$2 port=$3 conf state oldip oldfps oldhash tmp probeport
    local base_metrics ranked alternatives candidate fp risk candlat nick cw up net24
    local new_metrics line oldrisk newscore backup metrics_file metrics_row speed medianlat discovery_line discovery_data
    conf=$(node_conf "$code" "$port"); state=$(node_state "$code" "$port")
    [ -f "$conf" ] && [ -s "$state" ] || return 1
    oldip=$(state_get "$code" "$port" exit_ip) || return 1
    oldfps=$(state_get "$code" "$port" fingerprints) || return 1
    [[ "$oldfps" =~ ^[A-Fa-f0-9]{40}$ ]] || { warn "$code: not a single pinned exit, skipping"; return 1; }
    grep -Fxq "ExitNodes \$$oldfps" "$conf" && grep -Fxq 'StrictNodes 1' "$conf" || return 1
    oldhash=$(sha256sum "$conf" "$state") || return 1
    optimizer_verify_three "$port" "$oldip" || { warn "$code: current pin not healthy; skipping speed test"; return 1; }
    log "$code: measuring current route (3 x 1 MiB downloads)..."
    # Use the same payload size as the deep-tested candidate for a fair comparison.
    base_metrics=$(optimizer_metrics "$port" 1048576) || { warn "$code: current speed measurement failed"; return 1; }

    discovery_data="$CACHE_DIR/discovery_${code}"
    mkdir -p "$discovery_data" || return 1
    tmp=$(mktemp -d) || return 1
    metrics_file=$(mktemp) || { rm -rf "$tmp"; return 1; }
    trap 'if optimizer_temp_stop "$tmp"; then rm -rf "$tmp"; else warn "Temporary Tor files retained at $tmp"; fi; rm -f "$metrics_file"' EXIT
    probeport=$(optimizer_free_port) || return 1
    discovery_line=$(discovery_exit_line "$code") || { warn "$code: no eligible discovery relays"; return 1; }
    log "$code: discovering alternatives with one isolated Tor process..."
    optimizer_temp_start_discovery "$tmp" "$probeport" "$code" "$discovery_line" "$discovery_data" || { warn "$code: isolated Tor bootstrap failed after country-based fallback"; return 1; }
    ranked=$(choose_best_exit "$code" "$probeport") || return 1
    alternatives=$(awk -F'\t' -v old="$oldip" -v oldfp="$oldfps" \
        'NF >= 9 && $2 != old && $3 != oldfp {print}' <<< "$ranked")
    [ -n "$alternatives" ] || { log "$code: no alternative sampled; current pin retained."; return 0; }
    ranked=$(rank_exits_by_speed "$code" "$alternatives" 1 "$probeport" "$metrics_file") || {
        warn "$code: no verified alternative; current pin retained."
        return 0
    }
    optimizer_temp_stop "$tmp" || return 1

    IFS=$'\t' read -r newscore candidate fp risk candlat nick cw up net24 <<< "$(head -n 1 <<< "$ranked")"
    metrics_row=$(awk -F'\t' -v ip="$candidate" -v fp="$fp" '$2 == ip && $3 == fp {print; exit}' "$metrics_file")
    speed=$(cut -f10 <<< "$metrics_row"); medianlat=$(cut -f11 <<< "$metrics_row")
    [[ "$speed" =~ ^[0-9]+([.][0-9]+)?$ && "$medianlat" =~ ^[0-9]+$ ]] || return 1
    # rank_exits_by_speed has already verified the candidate and measured its
    # median. Reuse those values for the same improvement threshold as before.
    new_metrics=$(jq -cn --argjson latency "$medianlat" --argjson throughput "$speed" \
        '{latency:[$latency,$latency,$latency],throughput:[$throughput,$throughput,$throughput]}') || return 1
    if ! optimizer_is_better "$base_metrics" "$new_metrics" >/dev/null; then
        log "$code: candidate did not meet improvement threshold; current pin retained."
        return 0
    fi
    [ "$(sha256sum "$conf" "$state")" = "$oldhash" ] || { warn "$code: configuration changed during test; skipping"; return 1; }
    optimizer_verify_three "$port" "$oldip" || return 1
    mkdir -p "$BASE_DIR/optimizer-backups" || return 1
    backup=$(mktemp -d "$BASE_DIR/optimizer-backups/${code}.XXXXXXXX") || return 1
    cp -p "$conf" "$backup/config" && cp -p "$state" "$backup/state" || return 1
    line=$(exit_line_for_fps "$fp")
    warn "$code: faster candidate $candidate selected; IP will change."
    if ! write_torrc "$code" "$port" "$line"; then
        optimizer_restore "$code" "$port" "$conf" "$state" "$backup"
        return 1
    fi
    if ! start_node "$code" "$port"; then
        optimizer_restore "$code" "$port" "$conf" "$state" "$backup"
        return 1
    fi
    if ! wait_socks "$port" 90 || ! optimizer_verify_three "$port" "$candidate"; then
        optimizer_restore "$code" "$port" "$conf" "$state" "$backup"
        return 1
    fi
    oldrisk=$risk
    if ! PIN_MODE=fixed state_write "$code" "$port" "$candidate" "$oldrisk" "$newscore" "$line" "$fp" "$nick"; then
        optimizer_restore "$code" "$port" "$conf" "$state" "$backup"
        return 1
    fi
    echo "$candidate" > "$(node_ipfile "$code" "$port")" 2>/dev/null || true
    echo "$line" > "$(node_datadir "$code" "$port")/exit_line.txt" 2>/dev/null || true
    ok "$code: fixed to $candidate; previous configuration: $backup"
)

optimize_all() {
    local idx code name port
    load_settings
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        [ -f "$(node_conf "$code" "$port")" ] || continue
        optimize_one "$code" "$name" "$port" || warn "$code: optimization skipped or failed."
    done
}

# ================= DIAGNOSTICS (doctor / verify) =================
distinct_probes() {
    local port=$1 n=${2:-5} out="" i r
    for i in $(seq 1 "$n"); do
        r=$(probe_through "$port" 2>/dev/null) || continue
        out+=" ${r% *}"
    done
    tr ' ' '\n' <<< "$out" | grep . | sort -u | paste -sd' ' -
}

relay_info() {
    local ip=$1 json
    json=$(curl -fsS --max-time 20 "${ONIONOO}?type=relay&search=${ip}&fields=nickname,fingerprint,country,as_name" 2>/dev/null) || { echo "?"; return; }
    jq -r '(.relays // [])[0] | if . == null then "?" else "\(.nickname) [\(.country // "?")] \(.as_name // "?")" end' <<< "$json" 2>/dev/null || echo "?"
}

# hokm-e nahayi-e yek node:
#   $1 = khatt-e ExitNodes az torrc   $2 = exit_ip-e zakhire shode   $3 = IP-ha-ye moshahede shode
# BROKEN   : hich javabi nist
# FIXED    : pin shode, yek IP, va hamoon IP-e zakhire shode
# MISMATCH : pin shode vali IP avaz mishavad ya ba state nemikhanad
# CHURNING : pin nashode (ExitNodes {cc}) -> IP tab-e har circuit avaz mishavad
classify_exit_state() {
    local line=$1 state_ip=$2 measured=$3 count
    [ -z "${measured// /}" ] && { echo BROKEN; return; }
    count=$(tr ' ' '\n' <<< "$measured" | grep -c .)
    if [[ "$line" == *'$'* ]]; then
        if [ "$count" -eq 1 ] && { [ -z "$state_ip" ] || [ "$measured" = "$state_ip" ]; }; then
            echo FIXED
        else
            echo MISMATCH
        fi
    else
        echo CHURNING
    fi
}

cmd_verify() {
    local cc=${1:-}
    [ -z "$cc" ] && { err "Estefade: node-app --verify SG"; return 1; }
    local idx code name port found=0
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        [ "${code,,}" = "${cc,,}" ] && { found=1; break; }
    done
    [ "$found" -eq 0 ] && { err "Keshvar-e $cc poshtibani nemishavad."; return 1; }
    local conf; conf=$(node_conf "$code" "$port")
    [ -f "$conf" ] || { err "$code nasb nist."; return 1; }

    draw_header
    ui_title "Verify Fixed Exit - $code"
    ui_sep
    local line state_ip measured verdict
    line=$(awk '/^ExitNodes/ {print $2; exit}' "$conf")
    state_ip=$(state_get "$code" "$port" exit_ip)
    log "5 darkhast az tarigh-e port ${port} ..."
    measured=$(distinct_probes "$port" 5)
    verdict=$(classify_exit_state "$line" "$state_ip" "$measured")

    echo ""
    ui_status "Node" "$code - $name (port $port)"
    ui_status "torrc" "ExitNodes $line"
    ui_status "state" "${state_ip:-(nadarad)}"
    ui_status "measured" "${measured:-(hich javabi)}"
    case "$verdict" in
        FIXED)    ok "verdict: FIXED — hame-ye darkhast-ha hamoon IP ra dadand" ;;
        CHURNING) warn "verdict: CHURNING — node pin NASHODE; IP tab-e har circuit avaz mishavad."
                  warn "         rah-e hal: sudo node-app --pin ${code}" ;;
        MISMATCH) warn "verdict: MISMATCH — pin set shode vali IP avaz mishavad."
                  warn "         dalil-ha: tor-geoipdb nasb nist / do instance rooye hamoon port / relay-e pin shode daghal shode"
                  warn "         check: apt-get install -y tor-geoipdb ; ss -tlnp | grep ${port}" ;;
        BROKEN)   err "verdict: BROKEN — port javab nemidahad; log: $(node_datadir "$code" "$port")/notices.log" ;;
    esac
    [ "$verdict" = "FIXED" ] || return 1
    return 0
}

cmd_doctor() {
    local idx code name port conf line state_ip measured verdict any=0
    ui_title "Doctor - Fixed Exit Diagnostics"
    ui_note "5 darkhast baraye har node"
    ui_sep
    printf " ${WHITE}%-4s %-6s %-14s %-16s %-34s %s${NC}\n" "CC" "port" "torrc" "pinned/state IP" "measured (unique)" "verdict"
    ui_sep
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        conf=$(node_conf "$code" "$port")
        [ -f "$conf" ] || continue
        any=1
        line=$(awk '/^ExitNodes/ {print $2; exit}' "$conf")
        state_ip=$(state_get "$code" "$port" exit_ip)
        measured=$(distinct_probes "$port" 5)
        verdict=$(classify_exit_state "$line" "$state_ip" "$measured")
        printf " %-4s %-6s ExitNodes %-6s %-16s %-34s %s\n"             "$code" "$port" "$line" "${state_ip:-—}" "${measured:-—}" "$verdict"
    done
    [ "$any" -eq 0 ] && { err "hich node-i nasb nist."; return 1; }
    ui_sep

    # joz'iyat-e IP-ha (aya vaghean Tor exit hastand?)
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        conf=$(node_conf "$code" "$port")
        [ -f "$conf" ] || continue
        measured=$(distinct_probes "$port" 3)
        [ -z "$measured" ] && continue
        echo ""
        printf '  ${CYAN}[%s]${NC} ${WHITE}»${NC} %s\n' "$idx" "$code"
        local ip
        for ip in $measured; do
            echo -e "    ${ip} → $(relay_info "$ip")"
        done
    done
    echo ""
    warn "CHURNING = node pin nashode (ExitNodes {cc}); baraye IP-e sabet: node-app --pin <CC>"
    return 0
}

# ================= XRAY / 3X-UI WIRING HELP =================
# Bakhsh-e panel-e khodkar hazf shode, vali in dastoor JSON-e amade midahad ta
# dastan dar 3x-ui/PasarGuard chan-chizi eshtebah nasb nashe: har node = yek
# socks outbound rooye 127.0.0.1:PORT + yek routing rule az inbound-e khodesh.
cmd_xui() {
    local idx code name port probe pinfo tag rows="" any=0
    local -a list=()
    ui_title "Xray / 3x-ui wiring"
    echo ""
    printf " ${WHITE}%-4s %-6s %-16s %-22s %s${NC}\n" "CC" "port" "outbound tag" "inbound tag (replace)" "socks port"
    ui_sep
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        [ -f "$(node_conf "$code" "$port")" ] || continue
        any=1
        tag="${code}-socks"
        probe=$(probe_through "$port" 2>/dev/null) && pinfo="${probe% *} (${probe#* }ms)" || pinfo="NO ANSWER"
        printf " %-4s %-6s %-16s %-22s %s\n" "$code" "$port" "$tag" "inbound-${code}" "$pinfo"
        list+=("${code} ${port}")
    done
    [ "$any" -eq 0 ] && { err "hich node-i nasb nist."; return 1; }
    ui_sep
    echo ""

    rows=$(printf '%s\n' "${list[@]}")
    ui_note "OUTBOUNDS (3x-ui → Outbounds → JSON / ya yek-yek add konid)"
    printf '%s\n' "$rows" | jq -R -s '
        split("\n") | map(select(length > 0) | split(" "))
        | map({tag: (.[0] + "-socks"), protocol: "socks",
               settings: {servers: [{address: "127.0.0.1", port: (.[1] | tonumber)}]}})'
    echo ""
    ui_note "ROUTING RULES (3x-ui → Routing)"
    printf '%s\n' "$rows" | jq -R -s '
        split("\n") | map(select(length > 0) | split(" "))
        | map({type: "field", inboundTag: ["inbound-" + .[0]], outboundTag: (.[0] + "-socks")})'
    echo ""
    echo -e "${CYAN}Nokte-ha:${NC}"
    echo "  1) Address bayad daghighan 127.0.0.1 bashe va port joda (9088, na 127.0.0.19088)."
    echo "  2) inboundTag ra ba tag-e vaghe'i-e inbound-e khodetan avaz konid (inbound-SG → tag-e shoma)."
    echo "  3) Xray bayad rooye HAMIN server bashe, varna SOCKS_BIND ra avaz konid va port ra mahdud."
    echo "  4) Bad az --pin <CC> dar har keshvar, client ra reconnect konid."
    return 0
}

# ================= MAIN =================
lock_node_operations() {
    # Only mutating operations share the lock; opening the menu never needs it.
    [ "${EUID}" -eq 0 ] || [ -n "${NODE_APP_LOCK_FILE:-}" ] || return 0
    have flock || { err "flock is required"; return 1; }
    exec 9>"${NODE_APP_LOCK_FILE:-/run/lock/node-app.lock}" || return 1
    flock -n 9 || { warn "Another node operation is running; this action is unavailable for now. The menu remains accessible."; return 1; }
}

# Report kernel lock holders, not just programs that happen to have the file open.
report_node_lock_owner() {
    python3 -c '
import os
try:
    st=os.fstat(9)
    found=set()
    with open("/proc/locks", encoding="ascii") as f:
        for line in f:
            fields=line.split()
            if len(fields)<6 or fields[1]!="FLOCK" or fields[2]=="->": continue
            try:
                major,minor,inode=fields[5].split(":")
                if (int(major,16),int(minor,16),int(inode)) != (os.major(st.st_dev),os.minor(st.st_dev),st.st_ino): continue
                pid=int(fields[4])
                if pid in found or pid<=0: continue
                found.add(pid)
                try:
                    with open("/proc/%d/comm" % pid, encoding="utf-8", errors="replace") as namefile:
                        name=namefile.read(100).strip()
                    with open("/proc/%d/status" % pid, encoding="utf-8", errors="replace") as statusfile:
                        state=next((x.split(":",1)[1].strip() for x in statusfile if x.startswith("State:")),"unknown")
                except OSError: name="unknown"; state="unknown"
                name="".join(c if c.isalnum() or c in "-_." else "?" for c in name)
                print("  Lock owner: PID %d | %s | %s" % (pid,name,state))
                if state.startswith(("T", "t")):
                    print("  The owner is stopped; resume its original session or investigate it safely.")
            except (ValueError,IndexError): pass
    if not found: print("  Lock owner could not be identified; another operation may still be active.")
except OSError:
    print("  Lock owner information is unavailable.")
' >&2 || true
}

# Interactive additions queue rather than fail while another node mutation runs.
# Noninteractive callers retain the existing fail-fast behavior.
run_locked_wait() (
    [ "${EUID}" -eq 0 ] || [ -n "${NODE_APP_LOCK_FILE:-}" ] || { "$@"; exit $?; }
    have flock || { err "flock is required"; exit 1; }
    exec 9>"${NODE_APP_LOCK_FILE:-/run/lock/node-app.lock}" || exit 1
    if ! flock -n 9; then
        if [ ! -t 0 ]; then
            warn "Another node operation is running; no changes were made."
            report_node_lock_owner
            exit 1
        fi
        warn "Another node operation holds the lock. Waiting automatically; no changes made yet."
        report_node_lock_owner
        warn "The selected nodes will start automatically when the lock is released. Press Ctrl+C to cancel waiting."
        trap 'exit 130' INT TERM
        while ! flock -w 15 9; do
            warn "Still waiting for the node operation lock..."
        done
        trap - INT TERM
        ok "Lock acquired. Checking existing nodes again."
    fi
    "$@"
)

# Subshell guarantees the descriptor and lock are released when the action ends.
run_locked() (
    lock_node_operations || return 1
    "$@"
)

# Inspect the node lock without unlinking it or interrupting active work.
node_lock_manager() {
    have python3 || { err "Python 3 is required for lock diagnostics."; return 1; }
    NODE_APP_LOCK_PATH="${NODE_APP_LOCK_FILE:-/run/lock/node-app.lock}" python3 - <<'NODE_APP_LOCK_PY'
import fcntl, os, signal, stat, sys, time

def color(code, text):
    if sys.stdout.isatty() and not os.environ.get('NO_COLOR') and os.environ.get('TERM') != 'dumb':
        return '\033[' + code + 'm' + text + '\033[0m'
    return text

def header(title):
    print('\n' + color('1;35', ' ╔════════════════════════════════════════════════════════╗'))
    print(color('1;35', ' ║') + color('1;36', '  ' + title[:54].ljust(54)) + color('1;35', '║'))
    print(color('1;35', ' ╚════════════════════════════════════════════════════════╝'))
    print()

def choice(label, text):
    print('  ' + color('1;36', '[' + label + ']') + color('1;37', ' »') + ' ' + text)

def separator():
    print(color('1;34', '  ' + '─' * 54))

def proc_info(pid):
    try:
        with open(f'/proc/{pid}/stat', encoding='ascii') as f: raw=f.read()
        end=raw.rfind(')'); fields=raw[end+2:].split()
        with open(f'/proc/{pid}/comm', encoding='utf-8', errors='replace') as f: name=f.read(100).strip()
        with open(f'/proc/{pid}/cmdline', 'rb') as f: cmd=f.read(65536).split(b'\0')
        uid=os.stat(f'/proc/{pid}').st_uid
        return {'pid':pid, 'state':fields[0], 'ppid':int(fields[1]), 'start':int(fields[19]), 'name':name, 'cmd':cmd, 'uid':uid}
    except (OSError, ValueError, IndexError): return None

def snapshot():
    out={}
    for entry in os.listdir('/proc'):
        if entry.isdecimal():
            info=proc_info(int(entry))
            if info: out[info['pid']]=info
    return out

def has_inode(pid,st):
    try:
        for fd in os.listdir(f'/proc/{pid}/fd'):
            try:
                s=os.stat(f'/proc/{pid}/fd/{fd}')
                if (s.st_dev,s.st_ino)==(st.st_dev,st.st_ino): return True
            except OSError: continue
    except OSError: pass
    return False

def ancestors(items):
    out=set(); pid=os.getpid()
    while pid and pid not in out:
        out.add(pid)
        if pid not in items: break
        pid=items[pid]['ppid']
    return out

def eligible(info, items, st):
    if not info: return False
    pid=info['pid']
    if pid in ancestors(items) or info['uid'] != os.geteuid(): return False
    if info['state'] not in ('T','t') or info['name'] != 'bash': return False
    if not any(os.path.basename(arg) in (b'node-app',b'bash.sh') for arg in info['cmd']): return False
    if not has_inode(pid,st): return False
    if any(c['ppid']==pid and c['state'] not in ('Z','X','x') for c in items.values()): return False
    return True

def status(path):
    try:
        fd=os.open(path,os.O_RDWR|os.O_CREAT|os.O_NOFOLLOW,0o600)
        st=os.fstat(fd)
        if not stat.S_ISREG(st.st_mode): raise OSError('Not a regular lock file')
        try:
            fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError: free=False
        else:
            free=True
            fcntl.flock(fd,fcntl.LOCK_UN)
        return free,st
    finally:
        if 'fd' in locals(): os.close(fd)

def main():
    path=os.environ['NODE_APP_LOCK_PATH']
    while True:
        try: free,st=status(path)
        except OSError as exc:
            print('\n  [!] Cannot inspect node lock:',exc); return
        header('NODE OPERATION LOCK')
        print('  ' + color('1;36', 'Status:') + ' ' + color('1;32' if free else '1;33', 'FREE' if free else 'IN USE'))
        if not free:
            items=snapshot(); candidates=[]
            print('  Processes with the lock file open (not necessarily the lock owner):')
            for pid,info in sorted(items.items()):
                if pid != os.getpid() and has_inode(pid,st):
                    name=''.join(c if c.isalnum() or c in '-_.' else '?' for c in info['name'])
                    can=eligible(info,items,st)
                    if can: candidates.append(pid)
                    print('  PID: {}  |  {}  |  state: {}{}'.format(pid,name,info['state'],'  |  stopped node-app candidate' if can else ''))
            if not candidates: print('  No safely identifiable stopped node-app candidate found.')
            print('  [!] Opening the file does not prove that a process owns the lock.')
        separator()
        choice('1', 'Refresh Status')
        if not free: choice('2', 'Inspect and Close a Stopped node-app Session')
        choice('0', 'Return to Main Menu')
        action=input('\n  Enter choice: ').strip()
        if action=='0': return
        if action=='1': continue
        if action!='2' or free:
            print('  [!] Invalid choice.'); continue
        raw=input('  Enter stopped node-app PID (0 = cancel): ').strip()
        if raw=='0': continue
        if not raw.isdecimal(): print('  [!] Invalid PID.'); continue
        pid=int(raw); items=snapshot(); info=items.get(pid)
        if not eligible(info,items,st):
            print('  [!] Not an eligible stopped node-app session. Nothing was changed.'); continue
        if not hasattr(os,'pidfd_open') or not hasattr(signal,'pidfd_send_signal'):
            print('  [!] Safe PID handles are unavailable; no process was stopped.'); continue
        print('  [!] This permanently terminates stopped shell PID {}, not Tor.'.format(pid))
        print('  [!] Any interrupted operation may be incomplete. Other holders may retain the lock.')
        if input('  Type YES to confirm: ').strip().lower() != 'yes':
            print('  Cancelled.'); continue
        try:
            pfd=os.pidfd_open(pid,0)
            try:
                new_items=snapshot(); new_info=new_items.get(pid)
                free_now,now=status(path)
                if free_now or (now.st_dev,now.st_ino)!=(st.st_dev,st.st_ino) or not eligible(new_info,new_items,now) or new_info['start']!=info['start']:
                    print('  [!] Lock or process state changed; nothing was stopped.'); continue
                signal.pidfd_send_signal(pfd,signal.SIGKILL)
            finally: os.close(pfd)
            print('  [+] Termination requested; checking lock status...')
            # Reaping a killed process and releasing its descriptors is asynchronous.
            end=time.monotonic()+2
            while time.monotonic()<end:
                if status(path)[0]: break
                time.sleep(0.1)
        except OSError as exc: print('  [!] Could not safely stop the session:',exc)

if __name__=='__main__':
    try:
        sys.stdin=open('/dev/tty',encoding='utf-8',errors='replace')
        main()
    except (OSError,EOFError,KeyboardInterrupt) as exc:
        print('\n  [!] Lock manager:',exc)
NODE_APP_LOCK_PY
}

update_system() {
    check_root
    apt-get update -qq && apt-get -y upgrade || { err "System update failed."; return 1; }
    ok "System updated."
}

main() {
    case "${1:-}" in
        --install) run_locked install_engine || exit 1; return 0 ;;
        --auto-heal) lock_node_operations || exit 1; shift; background_auto_heal ;;
        --optimize) check_root; lock_node_operations || exit 1; optimize_all; exit $? ;;
        --pin)
            load_settings
            local cc=${2:-}
            [ -z "$cc" ] && { err "Estefade: node-app --pin DE"; exit 1; }
            local idx code name port found=0
            for idx in "${ORDER[@]}"; do
                IFS=':' read -r code name port <<< "${NODES[$idx]}"
                [ "${code,,}" = "${cc,,}" ] && { found=1; break; }
            done
            [ "$found" -eq 0 ] && { err "Keshvar-e $cc poshtibani nemishavad."; exit 1; }
            check_root
            lock_node_operations || exit 1
            pin_node "$code" "$name" "$port"
            exit $? ;;
        --verify)
            check_root; load_settings
            cmd_verify "${2:-}"; exit $? ;;
        --doctor)
            check_root; load_settings
            draw_header; cmd_doctor; exit $? ;;
        --xui-manage) xui_manage; exit $? ;;
        --xui)
            check_root; load_settings
            draw_header; cmd_xui; exit $? ;;
        --status)
            load_settings; draw_header; show_pins; exit 0 ;;
        --help|-h)
            cat <<EOF
node-app (fixed exits)
  node-app --install          # install or update without opening menu
  node-app                # menu
  node-app --pin DE       # pin-e jadid baraye yek keshvar
  node-app --status       # IP-haye sabet-e hame-ye node-ha
  node-app --verify SG    # aya IP-e in node vaghean sabet ast? (5 darkhast)
  node-app --doctor       # barrasi-e hame-ye node-ha: FIXED / CHURNING / MISMATCH / BROKEN
  node-app --xui          # JSON-e amade-ye outbound + routing baraye 3x-ui
  node-app --xui-manage   # manage 3x-ui via API
  node-app --auto-heal    # baraye cron
  node-app --optimize     # bounded speed tests; may change fixed IPs
EOF
            exit 0 ;;
    esac

    load_settings
    while true; do
        draw_header
        if have tor && have jq && have curl; then
            echo -e "   ${WHITE}System Status:${NC} ${GREEN}Engine Ready${NC}"
        else
            echo -e "   ${WHITE}System Status:${NC} ${RED}Not Ready${NC} (option 1)"
        fi
        echo -e "   ${WHITE}Exit mode:${NC} ${CYAN}${PIN_MODE} (${PIN_POOL_SIZE})${NC} · risk<${RISK_MAX}"
        ui_sep
        echo -e "  ${CYAN}[1]${NC} ${WHITE}»${NC} Install Engine & Core Tools"
        echo -e "  ${CYAN}[2]${NC} ${WHITE}»${NC} Update System"
        echo -e "  ${CYAN}[3]${NC} ${WHITE}»${NC} Uninstall System"
        ui_sep
        echo -e "  ${GREEN}[4]${NC} ${WHITE}»${NC} Add Location Node (Fixed IP)"
        echo -e "  ${GREEN}[5]${NC} ${WHITE}»${NC} Bulk Add Nodes (Multiple/All)"
        echo -e "  ${GREEN}[6]${NC} ${WHITE}»${NC} View Active Nodes"
        echo -e "  ${GREEN}[7]${NC} ${WHITE}»${NC} Edit or Delete Nodes"
        ui_sep
        echo -e "  ${YELLOW}[8]${NC} ${WHITE}»${NC} 3x-ui Manager"
        echo -e "  ${YELLOW}[9]${NC} ${WHITE}»${NC} Fixed Exit IP Manager"
        echo -e "  ${CYAN}[10]${NC} ${WHITE}»${NC} Node Operation Lock Manager"
        ui_sep
        echo -e "  ${RED}[0]${NC} ${WHITE}»${NC} Exit Program"
        ui_sep
        echo ""
        local main_choice
        read -r -p "Enter choice [0-10]: " main_choice || exit 0   # EOF (cron/pipe) -> kharej shav
        case "$main_choice" in
            1) run_locked install_engine || warn "Installation failed or another operation is running."; sleep 2 ;;
            2) run_locked update_system; sleep 2 ;;
            3) run_locked uninstall_engine ;;
            4) add_single_node ;;
            5) bulk_add_nodes ;;
            6) view_active_nodes ;;
            7) edit_delete_nodes ;;
            8) xui_manage ;;
            9) exit_manager ;;
            10) node_lock_manager ;;
            0) exit 0 ;;
            *) ;;
        esac
    done
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    if [ "$#" -eq 0 ] && [ "$(basename "$0")" = "bash.sh" ]; then
        run_locked install_engine || exit 1
    fi
    main "$@"
fi
