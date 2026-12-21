#!/usr/bin/env bash
# node-app (Fixed-Exit Edition)
#
# Taghirat-e asli nesbat be V4.5:
#   - Bakhsh-e "Panel Integration" (Pasarguard / Marzban / x-ui API) KAMEL hazf shod.
#   - Har node dige IP-e "shansi" nemigirad: yek relay-e Tor-e movaf-egh entekhab,
#     test, va ba fingerprint PIN mishavad (ExitNodes $FP + StrictNodes 1) ta IP sabet bemoonad.
#   - Entekhab-e relay ba "quality score" ast: risk (stopforumspam / DNSBL) + flags-e Tor
#     (Fast/Stable, BadExit) + consensus weight + uptime + latency-e vaghe'i.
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
PIN_POOL_SIZE="${PIN_POOL_SIZE:-1}"    # dar mode-e fixed = 1, dar mode-e pool = 2..3
PROBE_SAMPLES="${PROBE_SAMPLES:-12}"   # chand exit baraye emtehan sample beshavad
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
        echo "MAX_CIRCUIT_DIRTINESS=$MAX_CIRCUIT_DIRTINESS"
    } > "$SETTINGS_FILE"
    chmod 600 "$SETTINGS_FILE"
}

# ================= ONIONOO / RELAY POOL =================
# Pool-e exit-ha-ye yek keshvar ra migirad va cache mikonad (jq lazem ast).
pool_fetch() {
    local code=${1^^}
    local cache="$CACHE_DIR/pool_${code}.json" stamp="$CACHE_DIR/pool_${code}.stamp"
    mkdir -p "$CACHE_DIR"
    if [ -s "$cache" ] && [ -f "$stamp" ]; then
        local age=$(( $(date +%s) - $(cat "$stamp" 2>/dev/null || echo 0) ))
        if [ "$age" -lt "$POOL_TTL" ]; then echo "$cache"; return 0; fi
    fi
    local url="${ONIONOO}?type=relay&country=${code,,}&running=true&flag=Exit"
    url="${url}&fields=nickname,fingerprint,or_addresses,exit_addresses,flags,consensus_weight,last_restarted"
    if curl -fsS --max-time 40 "$url" -o "$cache.tmp" 2>/dev/null && jq -e '.relays' "$cache.tmp" > /dev/null 2>&1; then
        mv "$cache.tmp" "$cache"
        date +%s > "$stamp"
        echo "$cache"
        return 0
    fi
    rm -f "$cache.tmp"
    # age cache-e ghadimi vojood darad, hamoon ra estefade kon
    [ -s "$cache" ] && { warn "Onionoo javab nadad; cache-e ghadimi estefade shod."; echo "$cache"; return 0; }
    return 1
}

# Radif-haye pool: score-e Tor (bedoone risk) + etela'at-e relay, TSV.
# sotoon-ha: fingerprint nickname exit_ip cw uptime_h flags
pool_rows() {
    local file=$1
    jq -r '
        def ip4:
            ((.exit_addresses // []) | map(select(test("^[0-9.]+$"))) | .[0])
            // (((.or_addresses // []) | .[0]) // "" | sub(":[0-9]+$"; ""))
            // "";
        def uptime_h:
            # Onionoo: "YYYY-MM-DD HH:MM:SS" (na ISO) -> bayad tabdil shavad
            (try ((now - ((.last_restarted | sub(" "; "T")) + "Z" | fromdateiso8601)) / 3600 | floor) catch 0);
        .relays[]
        | select((.flags // []) | index("BadExit") | not)
        | select((.flags // []) | index("Running"))
        | [ .fingerprint, .nickname, (. | ip4), (.consensus_weight // 0 | tostring), (. | uptime_h | tostring),
            ((.flags // []) | join(",")) ]
        | @tsv
    ' "$file" 2>/dev/null
}

# IP-e khoroji ra be fingerprint tabdil mikonad (az pool-e hamin keshvar).
relay_fp_for_ip() {
    local file=$1 want=$2
    jq -r --arg ip "$want" '
        .relays[]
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

# score: 0..~140 (bishtar = behtar). risk + latency + cw + uptime.
score_exit() {
    local risk=$1 latency_ms=$2 cw=$3 uptime_h=$4 score
    score=$(( 70 - risk ))
    score=$(( score + cw / 8000 ))                  # cw 200k -> +25
    [ "$score" -gt 130 ] && score=130               # sakht-giri rooye cw
    [ "$uptime_h" -gt 72 ] && score=$(( score + 10 ))
    [ "$uptime_h" -gt 720 ] && score=$(( score + 5 ))
    score=$(( score - latency_ms / 25 ))            # 500ms -> -20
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
    cat <<EOF
SocksPort $bind:$port IsolateSOCKSAuth
DataDirectory $datadir
$exitline
StrictNodes 1
MaxCircuitDirtiness $MAX_CIRCUIT_DIRTINESS
ClientUseIPv4 1
ClientUseIPv6 0
Log notice file $datadir/notices.log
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
    sudo -u "$(tor_user)" tor -f "$conf" > /dev/null 2>&1 &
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

wait_socks() {
    local port=$1 timeout=${2:-90} i
    for i in $(seq 1 "$timeout"); do
        probe_through "$port" > /dev/null 2>&1 && return 0
        sleep 1
    done
    return 1
}

# ================= EXIT SELECTION =================
# chand exit-e vaghe'i sample mikonad: "ip<TAB>latency"
sample_exits() {
    local port=$1 n=${2:-10} i res ip
    for i in $(seq 1 "$n"); do
        res=$(probe_through "$port" 2>/dev/null) || continue
        echo "${res% *}"$'\t'"${res#* }"
    done | awk -F'\t' '!seen[$1]++'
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
    local code=$1 port=$2 n=${3:-$PROBE_SAMPLES} pool ip lat fp table
    pool=$(pool_fetch "$code") || { err "Pool-e relay-ha baraye $code peida nashod."; return 1; }

    log "Sample-giri az ${n} exit-e ${code} ..."
    table=$(mktemp)
    local samples
    samples=$(sample_exits "$port" "$n")
    if [ -z "$samples" ]; then
        rm -f "$table"
        err "Hich exit-i javab nadad (shayad shabake baste ast)."
        return 1
    fi

    while IFS=$'\t' read -r ip lat; do
        [ -n "$ip" ] || continue
        fp=$(relay_fp_for_ip "$pool" "$ip")
        if [ -z "$fp" ]; then
            # IP-e khoroji dar list-e keshvar nist (geo-e Onionoo mokhalef) -> search
            fp=$(curl -fsS --max-time 20 "${ONIONOO}?type=relay&search=${ip}&fields=fingerprint,country" 2>/dev/null \
                 | jq -r --arg cc "${code,,}" '.relays[] | select((.country // "") == $cc) | .fingerprint' 2>/dev/null | head -n 1)
        fi
        [ -n "$fp" ] || continue
        local meta cw up risk score nick net24
        meta=$(relay_meta "$pool" "$fp")
        cw=$(cut -f4 <<< "$meta"); up=$(cut -f5 <<< "$meta"); nick=$(cut -f2 <<< "$meta")
        cw=${cw:-0}; up=${up:-0}
        risk=$(risk_of_ip "$ip")
        score=$(score_exit "$risk" "$lat" "$cw" "$up")
        net24=$(cut -d. -f1-3 <<< "$ip")
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$score" "$ip" "$fp" "$risk" "$lat" "$nick" "$cw" "$up" "$net24" >> "$table"
    done <<< "$samples"

    if [ ! -s "$table" ]; then
        rm -f "$table"
        err "Hich exit-e ghabele pin-i peida nashod (fingerprint map nashod)."
        return 1
    fi

    # moratab-sazi: score-e bishtar aval; /24-haye tekrari penalty migirand
    local ranked
    ranked=$(sort -rn -k1,1 "$table" | awk -F'\t' 'BEGIN { OFS = "\t" }
        { if (seen[$9]++) $1 = $1 - 15; print }' | sort -rn -k1,1)
    rm -f "$table"

    echo "$ranked"
}

# Entekhab-e n fingerprint az jadval-e rank shode, ta had-e emkan az /24-haye
# motafavet (yek /24-e takrari = noghte-e shekast-e moshtarak).
# Khoroji: "net24|fingerprint|ip|nickname" dar har khat
select_pins() {
    local ranked=$1 size=${2:-1}
    local -a picked=() nets=() seen=()
    local score ip fp risk lat nick cw up net24 p dup hit
    while IFS=$'\t' read -r score ip fp risk lat nick cw up net24; do
        [ -n "${fp:-}" ] && [ -n "${ip:-}" ] || continue
        hit=0
        for p in "${seen[@]:-}"; do [ "$p" = "$fp" ] && { hit=1; break; }; done
        [ "$hit" -eq 1 ] && continue
        dup=0
        for p in "${nets[@]:-}"; do [ "$p" = "$net24" ] && { dup=1; break; }; done
        [ "$dup" -eq 1 ] && continue
        picked+=("${net24}|${fp}|${ip}|${nick}"); nets+=("$net24"); seen+=("$fp")
        [ ${#picked[@]} -ge "$size" ] && break
    done <<< "$ranked"

    # agar /24-haye motafavet kam bood, ba baghiye por kon
    if [ ${#picked[@]} -lt "$size" ]; then
        while IFS=$'\t' read -r score ip fp risk lat nick cw up net24; do
            [ -n "${fp:-}" ] && [ -n "${ip:-}" ] || continue
            hit=0
            for p in "${seen[@]:-}"; do [ "$p" = "$fp" ] && { hit=1; break; }; done
            [ "$hit" -eq 1 ] && continue
            picked+=("${net24}|${fp}|${ip}|${nick}"); seen+=("$fp")
            [ ${#picked[@]} -ge "$size" ] && break
        done <<< "$ranked"
    fi

    [ ${#picked[@]} -eq 0 ] && return 1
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

verify_fixed() {
    local port=$1 expected=$2 i res ip distinct
    distinct=""
    for i in 1 2 3; do
        res=$(probe_through "$port" 2>/dev/null) || { warn "verify: darkhast-e $i javab nadad."; continue; }
        ip=${res% *}
        case " $distinct " in *" $ip "*) ;; *) distinct+=" $ip" ;; esac
    done
    distinct=${distinct# }
    [ -z "$distinct" ] && return 1
    [ "$(wc -w <<< "$distinct")" -eq 1 ] && [ "$distinct" = "$expected" ]
}

# pin_node: tamam-e pipeline (sample -> choose -> pin -> verify -> state)
pin_node() {
    local code=$1 name=$2 port=$3 fps ip risk score nick ranked best line chosen
    local conf datadir
    conf=$(node_conf "$code" "$port"); datadir=$(node_datadir "$code" "$port")
    mkdir -p "$datadir" "$BASE_DIR"

    log "Bootstrapping ${code} - ${name} (port ${port}) ..."
    write_torrc "$code" "$port" "ExitNodes {${code,,}}"
    start_node "$code" "$port"
    if ! wait_socks "$port" 120; then
        err "Tor bala nayamad; log: ${datadir}/notices.log"
        return 1
    fi

    ranked=$(choose_best_exit "$code" "$port") || return 1
    [ -z "$ranked" ] && return 1

    # print kardan-e jadval-e top-6
    echo -e "    ${WHITE}exit IP           fingerprint   risk  lat    cw       relay${NC}"
    head -n 6 <<< "$ranked" | awk -F'\t' '{
        printf "    %-16s %-13s %-5s %-6s %-8s %s\n", $2, substr($3,1,12), $4, $5"ms", $7, $6 }'

    chosen=$(select_pins "$ranked" "$PIN_POOL_SIZE") || { err "Entekhab-e pin shekast khord."; return 1; }
    best=$(head -n 1 <<< "$chosen")
    ip=${best##*|}          # ip akhar-e sotoon nist; joda-sazi payin
    ip=$(cut -d'|' -f3 <<< "$best")
    fps=$(cut -d'|' -f2 <<< "$chosen" | paste -sd, -)
    nick=$(cut -d'|' -f4 <<< "$best")
    risk=$(awk -F'\t' -v ip="$ip" '$2 == ip { print $4; exit }' <<< "$ranked")
    score=$(awk -F'\t' -v ip="$ip" '$2 == ip { print $1; exit }' <<< "$ranked")
    risk=${risk:-0}; score=${score:-0}

    if [ "$risk" -gt "$RISK_MAX" ]; then
        warn "Behtarin gزینه risk=${risk} darad (had=${RISK_MAX}); hamoon pin mishavad vali IP-e ideali nist."
    fi

    line=$(exit_line_for_fps "$fps")
    write_torrc "$code" "$port" "$line"
    start_node "$code" "$port"
    if ! wait_socks "$port" 120; then
        err "Pas az pin, Tor bala nayamad. Log: ${datadir}/notices.log"
        return 1
    fi

    if verify_fixed "$port" "$ip"; then
        ok "IP-e sabet ta'id shod: ${ip}  (${nick})"
    else
        warn "IP sabet nashod; agar tor-geoipdb nasb nabashad ya relay daghal bashad in etefagh miyoftad."
        warn "Barresi: apt-get install -y tor-geoipdb"
    fi

    state_write "$code" "$port" "$ip" "$risk" "$score" "$line" "$fps" "$nick"
    echo "$ip" > "$(node_ipfile "$code" "$port")" 2>/dev/null || true
    echo "$line" > "$datadir/exit_line.txt" 2>/dev/null || true
    return 0
}

unpin_node() {
    local code=$1 port=$2
    write_torrc "$code" "$port" "ExitNodes {${code,,}}"
    start_node "$code" "$port"
    rm -f "$(node_state "$code" "$port")"
    ok "${code} be halat-e keshvari bargasht (IP charkheshi)."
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
            local fp
            fp=$(cut -d, -f1 <<< "$fps")
            if ! relay_alive "$fp"; then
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
    clear
    echo -e "${MAGENTA}╔════════════════════════════════════════════════════════╗${NC}"
    echo -e "${MAGENTA}║${CYAN}                  N O D E - A P P                       ${MAGENTA}║${NC}"
    echo -e "${MAGENTA}║${YELLOW}                   FIXED EXIT IP                        ${MAGENTA}║${NC}"
    echo -e "${MAGENTA}╚════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

draw_progress() {
    local text=$1 i j
    for ((i=1; i<=20; i++)); do
        local percent=$((i * 5))
        printf "\r${CYAN}[*] %-40s ${MAGENTA}[${GREEN}" "$text"
        for ((j=1; j<=i; j++)); do printf "█"; done
        for ((j=i+1; j<=20; j++)); do printf " "; done
        printf "${MAGENTA}] ${YELLOW}%3d%%${NC}" "$percent"
        sleep 0.05
    done
    echo ""
}

list_locations() {
    echo -e "${YELLOW}Available Locations:${NC}\n"
    local C_CYAN='\033[1;36m' C_GREEN='\033[1;32m' C_WHITE='\033[1;37m' NCL='\033[0m'
    local CIRCLE_ON="${C_GREEN}●${NCL}" CIRCLE_OFF="${C_WHITE}○${NCL}"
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
            col2_str=$(printf "${C_CYAN}[%s]${NCL} %b %-16s" "$idx2" "$stat2" "$name2")
        fi
        printf "  ${C_CYAN}[%s]${NCL} %b %-16s    %b\n" "$idx1" "$stat1" "$name1" "$col2_str"
    done
    echo -e "\n  ${RED}00${NC} - ${WHITE}Back to main menu${NC}\n"
}

install_engine() {
    check_root
    local source_file=${BASH_SOURCE[0]} bin_dir=${NODE_APP_BIN_DIR:-/usr/local/bin}
    local cron_dir=${NODE_APP_CRON_DIR:-/etc/cron.d} tmp cron_tmp
    [ -f "$source_file" ] && [ -r "$source_file" ] || { err "Run installation from a downloaded bash.sh file."; return 1; }
    have apt-get || { err "apt-get not found; Debian/Ubuntu is required."; return 1; }
    log "Installing dependencies (existing nodes and settings will be preserved)..."
    apt-get update -qq || { err "apt update failed"; return 1; }
    apt-get install -y tor tor-geoipdb curl jq nano openssl unzip zip cron || { err "Dependency installation failed"; return 1; }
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
    read -r -p "Are you sure? (y/n): " confirm
    [ "$confirm" != "y" ] && return
    local idx code port
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code _ port <<< "${NODES[$idx]}"
        stop_node "$code" "$port"
    done
    systemctl stop tor 2>/dev/null || true
    apt-get remove --purge -y tor tor-geoipdb
    apt-get autoremove -y
    rm -rf "$BASE_DIR" "$DATA_DIR"
    rm -f /etc/cron.d/tor_automate_heal /etc/cron.d/node_app_heal /usr/local/bin/node-app
    ok "Uninstallation complete."
    warn "Age V4.5 inbounds/outbounds/hosts dar panel sakhte bood, anha ra dastan pak konid."
    exit 0
}

add_single_node() {
    check_root
    draw_header
    echo -e "${CYAN}» Option 4 - Add Location Node${NC}\n"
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
            pin_node "$code" "$name" "$port"
            read -r -p "Press Enter to return..."
        fi
    else
        err "Index-e naamtebar."
        sleep 2
    fi
}

add_selected_nodes() {
    local -n _sel=$1
    local idx code name port
    for idx in "${_sel[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        if [ -f "$(node_conf "$code" "$port")" ]; then
            warn "$code - $name is already active. Skipping..."
            continue
        fi
        echo ""
        log "Processing ${code} - ${name} ..."
        pin_node "$code" "$name" "$port"
        sleep 1
    done
}

bulk_add_nodes() {
    check_root
    draw_header
    echo -e "${CYAN}» Option 5 - Bulk Add Nodes${NC}\n"
    echo -e "  ${GREEN}[1]${NC} Deploy All Supported Locations (Full World)"
    echo -e "  ${GREEN}[2]${NC} Custom Batch Deployment (Comma separated selection)"
    echo -e "  ${GREEN}[3]${NC} Deploy Main Countries (TR, US, FR, FI, ES, NL, GB, CA, LU, CH)"
    echo -e "  ${RED}[0]${NC} Go Back\n"
    local bulk_opt; read -r -p "Select deployment mode [0-3]: " bulk_opt

    case "$bulk_opt" in
        1)
            warn "Deploying ALL uninstalled nodes (har node yek pin-e jadid migirad)..."
            add_selected_nodes ORDER
            ok "Full deployment sequence complete!"
            ;;
        2)
            list_locations
            echo -e "${YELLOW}Example format: 1, 4, 15, 22 (ya code-e keshvar: DE, NL, US)${NC}"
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
            add_selected_nodes wanted
            ok "Custom batch deployment complete!"
            ;;
        3)
            # shellcheck disable=SC2034  # estefade az tarigh-e nameref dar add_selected_nodes
            local -a main_list=("02" "03" "04" "08" "12" "13" "15" "17" "36" "37")
            warn "Deploying Main Countries..."
            add_selected_nodes main_list
            ok "Main Countries deployment complete!"
            ;;
        *) return ;;
    esac
    read -r -p "Press Enter to return to main menu..."
}

view_active_nodes() {
    local idx code name port conf ipf state_ip fps pin_disp ip_disp state_disp
    while true; do
        draw_header
        echo -e "${CYAN}» Option 6 - Active Nodes Monitor${NC}\n"
        echo -e "${BLUE}┌──────┬──────┬──────────────────┬──────────┬──────────┬─────────────────┬───────────────┐${NC}"
        echo -e "${BLUE}│${WHITE} ID   ${BLUE}│${WHITE} CC   ${BLUE}│${WHITE} Location         ${BLUE}│${WHITE} Tor Port ${BLUE}│${WHITE} Status   ${BLUE}│${WHITE} Live IP         ${BLUE}│${WHITE} Exit (pin)    ${BLUE}│${NC}"
        echo -e "${BLUE}├──────┼──────┼──────────────────┼──────────┼──────────┼─────────────────┼───────────────┤${NC}"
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
                pin_disp="charkheshi"
            fi
            state_disp="ONLINE"
            node_alive "$code" "$port" || state_disp="OFFLINE"
            printf "${BLUE}│ ${CYAN}%-4s ${BLUE}│ ${WHITE}%-4s ${BLUE}│ ${WHITE}%-16s ${BLUE}│ ${MAGENTA}%-8s ${BLUE}│ ${GREEN}%-8s ${BLUE}│ ${GREEN}%-15s ${BLUE}│ ${YELLOW}%-13s ${BLUE}│${NC}\n" \
                "$idx" "$code" "$name" "$port" "$state_disp" "$ip_disp" "$pin_disp"
        done
        if [ "$found" -eq 0 ]; then
            printf "${BLUE}│ ${YELLOW}%-94s ${BLUE}│${NC}\n" "No active nodes found in the system."
        fi
        echo -e "${BLUE}└──────┴──────┴──────────────────┴──────────┴──────────┴─────────────────┴───────────────┘${NC}\n"
        echo -e "${MAGENTA}[ Live Monitoring Active ]${NC} refreshes every 3s. Press any key to return."
        local rc=0
        read -t 3 -n 1 -s key; rc=$?
        [ "$rc" -eq 0 ] && break          # kelid zade shod
        [ "$rc" -le 128 ] && break        # EOF ya error (na timeout)
    done
}

edit_delete_nodes() {
    local idx code name port
    draw_header
    echo -e "📌 ${MAGENTA}[ DELETE ACTIVE NODE ]${NC}"
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────${NC}"
    local -a active_nodes=()
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        if [ -f "$(node_conf "$code" "$port")" ]; then
            active_nodes+=("$idx")
            printf "  ${CYAN}[%s]${NC} %s %-18s \tTorPort:${MAGENTA}%s${NC}\n" "$idx" "${EMOJIS[$code]}" "$name" "$port"
        fi
    done
    if [ ${#active_nodes[@]} -eq 0 ]; then
        err "No active nodes to delete."; sleep 2; return
    fi
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────${NC}"
    echo -e "  ${RED}[99] DELETE ALL NODES${NC}"
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────${NC}"
    read -r -p "Select ID to stop/delete (0 = cancel): " del_sel
    [[ "$del_sel" == "0" || -z "$del_sel" ]] && return

    if [[ "$del_sel" == "99" ]]; then
        for idx in "${active_nodes[@]}"; do
            IFS=':' read -r code name port <<< "${NODES[$idx]}"
            stop_node "$code" "$port"
            rm -f "$(node_conf "$code" "$port")" "$(node_state "$code" "$port")"
            rm -rf "$(node_datadir "$code" "$port")"
        done
        ok "All nodes removed."; sleep 2; return
    fi

    del_sel=$(printf "%02d" "$((10#$del_sel))" 2>/dev/null) || return
    if [[ -n "${NODES[$del_sel]}" ]]; then
        IFS=':' read -r code name port <<< "${NODES[$del_sel]}"
        stop_node "$code" "$port"
        rm -f "$(node_conf "$code" "$port")" "$(node_state "$code" "$port")"
        rm -rf "$(node_datadir "$code" "$port")"
        ok "Node removed."; sleep 2
    else
        err "Index-e naamtebar."; sleep 2
    fi
}

# ================= FIXED EXIT MANAGER (jaye panel-e ghadimi) =================
show_pins() {
    local idx code name port fps ip risk nick
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────────────────${NC}"
    printf " ${WHITE}%-4s %-4s %-16s %-9s %-16s %-10s %s${NC}\n" "ID" "CC" "Location" "Port" "Fixed IP" "Risk" "Relay"
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────────────────${NC}"
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        [ -f "$(node_conf "$code" "$port")" ] || continue
        ip=$(state_get "$code" "$port" exit_ip); fps=$(state_get "$code" "$port" fingerprints)
        risk=$(state_get "$code" "$port" risk); nick=$(state_get "$code" "$port" nickname)
        [ -z "$ip" ] && ip="(charkheshi)" && nick="-" && risk="-"
        printf " %-4s %-4s %-16s %-9s %-16s %-10s %s\n" "$idx" "$code" "$name" "$port" "$ip" "$risk" "$nick"
    done
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────────────────${NC}"
}

pick_node_interactive() {
    local idx code name port
    list_locations
    read -r -p "Select node index to re-pin: " sel
    [ -z "$sel" ] && return 1
    sel=$(printf "%02d" "$((10#$sel))" 2>/dev/null) || return 1
    [[ -z "${NODES[$sel]}" ]] && { err "Index-e naamtebar."; return 1; }
    IFS=':' read -r code name port <<< "${NODES[$sel]}"
    [ -f "$(node_conf "$code" "$port")" ] || { err "In node nasb nist (aval option 4)."; return 1; }
    PIN_CODE="$code"; PIN_NAME="$name"; PIN_PORT="$port"
    return 0
}

show_country_pool() {
    local code file rows
    read -r -p "Country code (e.g. DE): " code
    code=${code^^}
    [ ${#code} -ne 2 ] && { err "Code bayad 2 harf bashad."; return; }
    file=$(pool_fetch "$code") || { err "Pool peida nashod."; return; }
    rows=$(pool_rows "$file")
    if [ -z "$rows" ]; then err "Hich relay-e exit-i baraye $code nist."; return; fi
    echo -e "\n${WHITE}Top relays-e $code (bar asas-e consensus weight):${NC}"
    echo -e "${BLUE}────────────────────────────────────────────────────────────────────────────${NC}"
    printf " %-13s %-16s %-9s %-8s %s\n" "fingerprint" "exit IP" "cw" "uptime" "relay"
    echo -e "${BLUE}────────────────────────────────────────────────────────────────────────────${NC}"
    head -n 12 <<< "$rows" | awk -F'\t' '{ printf " %-13s %-16s %-9s %-8s %s\n", substr($1,1,11), ($3==""?"-":$3), $4, $5"h", $2 }'
    echo -e "${BLUE}────────────────────────────────────────────────────────────────────────────${NC}"
    local total; total=$(wc -l <<< "$rows")
    echo -e " ${YELLOW}${total} relay-e exit-e zende baraye ${code}${NC}\n"
    read -r -p "Press Enter..."
}

exit_settings() {
    while true; do
        draw_header
        echo -e "📌 ${MAGENTA}[ FIXED EXIT SETTINGS ]${NC}"
        echo -e "${BLUE}──────────────────────────────────────────────${NC}"
        echo -e "  Mode           : ${GREEN}$PIN_MODE${NC} (pool size: $PIN_POOL_SIZE)"
        echo -e "  Risk limit     : ${GREEN}$RISK_MAX${NC} (0..100, kamtar = sakht-gir-tar)"
        echo -e "  Samples        : ${GREEN}$PROBE_SAMPLES${NC} exit dar har entekhab"
        echo -e "  SOCKS bind     : ${GREEN}$SOCKS_BIND${NC}"
        echo -e "  Circuit age    : ${GREEN}${MAX_CIRCUIT_DIRTINESS}s${NC}"
        echo -e "${BLUE}──────────────────────────────────────────────${NC}"
        echo -e "  ${GREEN}[1]${NC} Mode = fixed (yek IP-e sabet — pishnahad)"
        echo -e "  ${GREEN}[2]${NC} Mode = pool (2-3 relay; IP beyn-e anha charkhesh)"
        echo -e "  ${GREEN}[3]${NC} Taghir-e risk limit / samples"
        echo -e "  ${RED}[0]${NC} Back"
        echo -e "${BLUE}──────────────────────────────────────────────${NC}"
        local ch; read -r -p "Selected: " ch
        case "$ch" in
            1) PIN_MODE="fixed"; PIN_POOL_SIZE=1; save_settings; ok "mode = fixed" ;;
            2) PIN_MODE="pool"
               read -r -p "Pool size (2-4): " ps
               [[ "$ps" =~ ^[0-9]+$ ]] && [ "$ps" -ge 2 ] && [ "$ps" -le 4 ] && PIN_POOL_SIZE="$ps" || PIN_POOL_SIZE=2
               save_settings; ok "mode = pool ($PIN_POOL_SIZE)" ;;
            3)
               read -r -p "Risk limit [$RISK_MAX]: " rl
               [[ "$rl" =~ ^[0-9]+$ ]] && RISK_MAX="$rl"
               read -r -p "Samples [$PROBE_SAMPLES]: " sm
               [[ "$sm" =~ ^[0-9]+$ ]] && PROBE_SAMPLES="$sm"
               read -r -p "Circuit age (s) [$MAX_CIRCUIT_DIRTINESS]: " ca
               [[ "$ca" =~ ^[0-9]+$ ]] && MAX_CIRCUIT_DIRTINESS="$ca"
               save_settings; ok "sabt shod" ;;
            0) return ;;
        esac
        sleep 1
    done
}

exit_manager() {
    check_root
    load_settings
    local idx code name port
    while true; do
        draw_header
        echo -e "📌 ${MAGENTA}[ FIXED EXIT IP MANAGER ]${NC}"
        echo -e "${BLUE}=============================================${NC}"
        show_pins
        echo -e "  ${GREEN}[1]${NC} Re-pin yek node (IP-e behtar ba hamoon keshvar)"
        echo -e "  ${GREEN}[2]${NC} Re-pin hame-ye node-ha"
        echo -e "  ${GREEN}[3]${NC} Namayesh-e relay-pool-e yek keshvar"
        echo -e "  ${GREEN}[4]${NC} Taghir-e tanzimat (fixed / pool, risk, samples)"
        echo -e "  ${RED}[5]${NC} Bargardandan-e yek node be halat-e charkheshi (unpin)"
        echo -e "  ${YELLOW}[0]${NC} Return to Main Menu"
        echo -e "${BLUE}=============================================${NC}"
        local opt; read -r -p "Selected option: " opt
        case "$opt" in
            1)
                if pick_node_interactive; then
                    pin_node "$PIN_CODE" "$PIN_NAME" "$PIN_PORT"
                    read -r -p "Press Enter..."
                else
                    sleep 2
                fi ;;
            2)
                for idx in "${ORDER[@]}"; do
                    IFS=':' read -r code name port <<< "${NODES[$idx]}"
                    [ -f "$(node_conf "$code" "$port")" ] || continue
                    echo ""
                    pin_node "$code" "$name" "$port"
                done
                read -r -p "Press Enter..."
                ;;
            3) show_country_pool ;;
            4) exit_settings ;;
            5)
                if pick_node_interactive; then
                    unpin_node "$PIN_CODE" "$PIN_PORT"; sleep 2
                fi ;;
            0) return ;;
        esac
    done
}

# ================= 3X-UI CONFIGURATION PLANNING =================
# Pure builder only: it does not connect to or modify a panel. Ports and tags
# MUST be checked against both the panel and the OS before applying this plan.
xui_build_plan() {
    local code=${1^^} name=$2 socks_port=$3 inbound_port=$4 cert=$5 key=$6 domain=$7
    [[ "$code" =~ ^[A-Z]{2}$ ]] && [ -n "${EMOJIS[$code]:-}" ] || return 1
    [[ "$socks_port" =~ ^[0-9]{1,5}$ && "$inbound_port" =~ ^[0-9]{1,5}$ ]] || return 1
    (( 10#$socks_port >= 1 && 10#$socks_port <= 65535 && 10#$inbound_port >= 1 && 10#$inbound_port <= 65535 )) || return 1
    [ "$socks_port" != "$inbound_port" ] && [ -n "$cert" ] && [ -n "$key" ] && [ -n "$domain" ] || return 1
    jq -n --arg code "$code" --arg name "$name" --arg flag "${EMOJIS[$code]}" \
      --argjson socks "$((10#$socks_port))" --argjson port "$((10#$inbound_port))" \
      --arg cert "$cert" --arg key "$key" --arg domain "$domain" '
      {code:$code,
       inbound:{remark:($flag + " " + $name), enable:true, listen:"", port:$port,
         protocol:"vless", tag:("node-app-in-" + $code),
         settings:{clients:[], decryption:"none"},
         streamSettings:{network:"tcp", security:"tls", tlsSettings:{serverName:$domain,
           certificates:[{certificateFile:$cert,keyFile:$key}]}}, sniffing:{enabled:false}},
       outbound:{tag:("node-app-" + $code),protocol:"socks",
         settings:{servers:[{address:"127.0.0.1",port:$socks}]}},
       rule:{type:"field",inboundTag:["node-app-in-" + $code],outboundTag:("node-app-" + $code)}}'
}

# Preview a merge only. Never overwrite another outbound, inbound tag or rule.
# Reject unconditional earlier rules instead of silently creating unreachable routing.
xui_plan_merge() {
    local config=$1 plan=$2
    jq -e --argjson p "$plan" '
      if ((.outbounds | type) != "array") or ((.routing.rules | type) != "array") then
        error("unsupported Xray template")
      elif any(.outbounds[]; .tag == $p.outbound.tag) then error("outbound tag collision")
      elif any(.routing.rules[]; ((.inboundTag // []) | index($p.inbound.tag)) != null) then error("inbound tag already used")
      elif any(.routing.rules[]; ((.inboundTag // []) | length) == 0 and
        ((.domain // []) | length) == 0 and ((.ip // []) | length) == 0 and
        (.port // "") == "" and (.sourcePort // "") == "" and
        ((.source // []) | length) == 0 and ((.user // []) | length) == 0 and
        ((.protocol // []) | length) == 0 and (.attrs // "") == "" and
        true) then error("an existing broad rule may shadow this rule")
      else .outbounds += [$p.outbound] | .routing.rules += [$p.rule] end
    ' <<< "$config"
}

# Median helpers for the future isolated speed optimiser. A decision is never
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

    local line state_ip measured verdict
    line=$(awk '/^ExitNodes/ {print $2; exit}' "$conf")
    state_ip=$(state_get "$code" "$port" exit_ip)
    log "5 darkhast az tarigh-e port ${port} ..."
    measured=$(distinct_probes "$port" 5)
    verdict=$(classify_exit_state "$line" "$state_ip" "$measured")

    echo ""
    echo -e "  ${WHITE}${code} - ${name}${NC}  port ${port}"
    echo -e "  torrc      : ExitNodes ${line}"
    echo -e "  state      : ${state_ip:-(nadarad)}"
    echo -e "  measured   : ${measured:-(hich javabi)}"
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
    echo -e "${CYAN}=== DOCTOR ===${NC}  (5 darkhast baraye har node)
"
    printf " %-4s %-6s %-14s %-16s %-34s %s\n" "CC" "port" "torrc" "pinned/state IP" "measured (unique)" "verdict"
    echo -e "${BLUE}────────────────────────────────────────────────────────────────────────────────────────────${NC}"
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
    echo -e "${BLUE}────────────────────────────────────────────────────────────────────────────────────────────${NC}"

    # joz'iyat-e IP-ha (aya vaghean Tor exit hastand?)
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        conf=$(node_conf "$code" "$port")
        [ -f "$conf" ] || continue
        measured=$(distinct_probes "$port" 3)
        [ -z "$measured" ] && continue
        echo ""
        echo -e "  ${WHITE}${code}:${NC}"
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
    echo -e "${CYAN}=== Xray / 3x-ui wiring ===${NC}\n"
    printf " %-4s %-6s %-16s %-22s %s\n" "CC" "port" "outbound tag" "inbound tag (replace)" "socks port"
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────────────────${NC}"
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
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────────────────${NC}\n"

    rows=$(printf '%s\n' "${list[@]}")
    echo -e "${YELLOW}--- OUTBOUNDS${NC} (3x-ui → Outbounds → JSON / ya yek-yek add konid) ${YELLOW}---${NC}"
    printf '%s\n' "$rows" | jq -R -s '
        split("\n") | map(select(length > 0) | split(" "))
        | map({tag: (.[0] + "-socks"), protocol: "socks",
               settings: {servers: [{address: "127.0.0.1", port: (.[1] | tonumber)}]}})'
    echo ""
    echo -e "${YELLOW}--- ROUTING RULES${NC} (3x-ui → Routing) ${YELLOW}---${NC}"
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
main() {
    case "${1:-}" in
        --install) install_engine || exit 1; return 0 ;;
        --auto-heal) shift; background_auto_heal ;;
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
            pin_node "$code" "$name" "$port"
            exit $? ;;
        --verify)
            check_root; load_settings
            cmd_verify "${2:-}"; exit $? ;;
        --doctor)
            check_root; load_settings
            draw_header; cmd_doctor; exit $? ;;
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
  node-app --auto-heal    # baraye cron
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
        echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}"
        echo -e "  ${CYAN}[1]${NC} ${WHITE}»${NC} Install Engine & Core Tools"
        echo -e "  ${CYAN}[2]${NC} ${WHITE}»${NC} Update System"
        echo -e "  ${CYAN}[3]${NC} ${WHITE}»${NC} Uninstall System"
        echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}"
        echo -e "  ${GREEN}[4]${NC} ${WHITE}»${NC} Add Location Node (Fixed IP)"
        echo -e "  ${GREEN}[5]${NC} ${WHITE}»${NC} Bulk Add Nodes (Multiple/All)"
        echo -e "  ${GREEN}[6]${NC} ${WHITE}»${NC} View Active Nodes"
        echo -e "  ${GREEN}[7]${NC} ${WHITE}»${NC} Edit or Delete Nodes"
        echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}"
        echo -e "  ${YELLOW}[9]${NC} ${WHITE}»${NC} Fixed Exit IP Manager"
        echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}"
        echo -e "  ${RED}[0]${NC} ${WHITE}»${NC} Exit Program"
        echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}\n"
        local main_choice
        read -r -p "Enter choice [0-9]: " main_choice || exit 0   # EOF (cron/pipe) -> kharej shav
        case "$main_choice" in
            1) install_engine || warn "Installation failed."; sleep 2 ;;
            2) apt-get update -qq && apt-get -y upgrade; ok "System updated."; sleep 2 ;;
            3) uninstall_engine ;;
            4) add_single_node ;;
            5) bulk_add_nodes ;;
            6) view_active_nodes ;;
            7) edit_delete_nodes ;;
            8) warn "In option dar V5.0 hazf shod; port-ha dar NODES table-e script hast."; sleep 2 ;;
            9) exit_manager ;;
            0) clear; exit 0 ;;
            *) ;;
        esac
    done
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    if [ "$#" -eq 0 ] && [ "$(basename "$0")" = "bash.sh" ]; then
        install_engine || exit 1
    fi
    main "$@"
fi
