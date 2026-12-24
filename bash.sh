#!/usr/bin/env bash
# Tor Automate Engine V4.5 (3x-ui API Edition)

# ================= COLORS =================
RED='\033[1;31m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
BLUE='\033[1;34m'
MAGENTA='\033[1;35m'
CYAN='\033[1;36m'
WHITE='\033[1;37m'
NC='\033[0m'

# ================= CONFIG =================
BASE_DIR="/etc/tor/t_sin_nodes"
DATA_DIR="/var/lib/tor/t_sin_nodes"

# 3x-ui Panel Config Cache
XUI_CONF="$BASE_DIR/xui_panel.conf"
XUI_COOKIE="$BASE_DIR/xui_cookies.txt"

# ===== WHERE THE ENGINE LIVES =====
# The engine is always THIS file: the copy you pull/update (e.g. /opt/multi-location/bash.sh).
# /usr/local/bin/tor-automate is only a symlink to it and the cron job runs the same path,
# so "git pull" + re-running this file is enough - nothing is copied elsewhere.
SELF_LINK="/usr/local/bin/tor-automate"
CRON_HEAL="/etc/cron.d/tor_automate_heal"
UPDATE_URL="https://raw.githubusercontent.com/farzadqavidel/multi-location/main/bash.sh"
SCRIPT_PATH=""

resolve_script_path() {
    local src="${BASH_SOURCE[0]:-$0}"
    if [ -z "$src" ] || [ ! -f "$src" ]; then
        SCRIPT_PATH="$SELF_LINK"      # executed from a pipe (curl | bash)
        return
    fi
    src=$(readlink -f "$src" 2>/dev/null || echo "$src")
    SCRIPT_PATH="$src"
}
resolve_script_path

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

ORDER=({01..50})

# ================= CORE FUNCTIONS =================

check_root() {
    if [ "$EUID" -ne 0 ]; then 
        echo -e "${RED}[!] Error: Please run as root (sudo).${NC}"
        exit 1
    fi
}

# ================= BACKGROUND CRON JOB =================
background_auto_heal() {
    for idx in "${ORDER[@]}"; do
        local details="${NODES[$idx]}"
        IFS=':' read -r code name out_port <<< "$details"
        
        local conf_file="$BASE_DIR/node_${code}_${out_port}.conf"
        local ip_file="$DATA_DIR/${code}_${out_port}/last_ip.txt"
        
        if [ -f "$conf_file" ]; then
            local is_dead=0
            
            if ! pgrep -f "node_${code}_${out_port}.conf" > /dev/null; then
                is_dead=1
            else
                local test_ip=$(curl -s --socks5-hostname 127.0.0.1:$out_port https://api.ipify.org --max-time 15 || true)
                if [[ ! "$test_ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
                    is_dead=1
                else
                    echo "$test_ip" > "$ip_file"
                fi
            fi
            
            if [ $is_dead -eq 1 ]; then
                pkill -f "node_${code}_${out_port}.conf" 2>/dev/null || true
                rm -f "$ip_file"
                sudo -u debian-tor tor -f "$conf_file" >/dev/null 2>&1 &
                
                (
                    sleep 15
                    local new_ip=$(curl -s --socks5-hostname 127.0.0.1:$out_port https://api.ipify.org --max-time 15 || true)
                    if [[ "$new_ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
                        echo "$new_ip" > "$ip_file"
                    fi
                ) &
            fi
        fi
    done
    exit 0
}

if [ "$1" == "--auto-heal" ]; then
    background_auto_heal
fi

# ================= UI FUNCTIONS =================

draw_header() {
    clear
    echo -e "${MAGENTA} ╔════════════════════════════════════════════════════════╗${NC}"
    echo -e "${MAGENTA} ║${CYAN}  ████████╗ ██████╗ ██████╗                               ${MAGENTA}║${NC}"
    echo -e "${MAGENTA} ║${CYAN}  ╚══██╔══╝██╔═══██╗██╔══██╗                              ${MAGENTA}║${NC}"
    echo -e "${MAGENTA} ║${CYAN}     ██║   ██║   ██║██████╔╝                              ${MAGENTA}║${NC}"
    echo -e "${MAGENTA} ║${CYAN}     ██║   ██║   ██║██╔══██╗                              ${MAGENTA}║${NC}"
    echo -e "${MAGENTA} ║${CYAN}     ██║   ╚██████╔╝██║  ██║                              ${MAGENTA}║${NC}"
    echo -e "${MAGENTA} ║${CYAN}     ╚═╝    ╚═════╝ ╚═╝  ╚═╝                              ${MAGENTA}║${NC}"
    echo -e "${MAGENTA} ║${YELLOW}      A U T O M A T E   E N G I N E   V4.5              ${MAGENTA}║${NC}"
    echo -e "${MAGENTA} ╚════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

draw_progress() {
    local text=$1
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

deploy_node() {
    local code=$1; local name=$2; local out_port=$3
    local conf_file="$BASE_DIR/node_${code}_${out_port}.conf"
    local inst_data_dir="$DATA_DIR/${code}_${out_port}"
    local ip_file="$inst_data_dir/last_ip.txt"

    mkdir -p "$BASE_DIR"
    mkdir -p "$inst_data_dir"
    chown -R debian-tor:debian-tor "$inst_data_dir" 2>/dev/null || true

    cat <<EOF > "$conf_file"
SocksPort 0.0.0.0:$out_port
DataDirectory $inst_data_dir
ExitNodes {$code}
StrictNodes 1
RunAsDaemon 1
Log notice file $inst_data_dir/notices.log
EOF
    chown debian-tor:debian-tor "$conf_file" 2>/dev/null || true

    if pgrep -f "node_${code}_${out_port}.conf" > /dev/null; then
        pkill -f "node_${code}_${out_port}.conf" 2>/dev/null || true
    fi

    echo -e "${CYAN}[*] Routing ${WHITE}$code - $name ${CYAN}➔ Tor Port: ${MAGENTA}$out_port${CYAN}. Please wait...${NC}"
    sudo -u debian-tor tor -f "$conf_file" >/dev/null 2>&1 &
    draw_progress "Bootstrapping Tor connection"

    local connect_attempts=0
    local max_connect_attempts=20
    
    # New Check Variables
    local clean_attempts=0
    local max_clean_attempts=3

    while [ $connect_attempts -lt $max_connect_attempts ]; do
        # Effort to get IP from Tor
        local public_ip=$(curl -s --socks5-hostname 127.0.0.1:$out_port https://api.ipify.org --max-time 10 | tr -d '\0' || true)
        
        if [ ! -z "$public_ip" ] && [[ "$public_ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            
            # --- START OF IP API CHECK ---
            echo -e "${CYAN}[*] Checking IP Reputation for ${MAGENTA}$public_ip${CYAN}...${NC}"
            local api_resp=$(curl -s "https://api.ipapi.is/?q=$public_ip" --max-time 10 || true)
            
            local is_bad=0
            local abuser_line=$(echo "$api_resp" | grep -i '"abuser_score"')
            
            # If the line contains "High" (this covers High and Very High)
            if echo "$abuser_line" | grep -iq "High"; then
                is_bad=1
            fi
            
            if [ $is_bad -eq 0 ] || [ $clean_attempts -ge $max_clean_attempts ]; then
                if [ $is_bad -eq 1 ]; then
                    echo -e "${YELLOW}[!] Max retries reached (3/3). Forcing acceptance of IP: $public_ip${NC}"
                else
                    echo -e "${GREEN}[+] IP is Clean (Low/Elevated)!${NC}"
                fi
                
                # Accept IP
                echo "$public_ip" > "$ip_file"
                echo -e "${GREEN}[+] Online -> ${WHITE}$code - $name ${GREEN}($public_ip)${NC}"
                # Lock the exit relay so this IP is the one websites/configs see.
                if [ "$PIN_EXIT_ON_DEPLOY" == "1" ]; then
                    pin_node_exit "$code" "$name" "$out_port"
                fi
                echo ""
                return 0
            else
                clean_attempts=$((clean_attempts+1))
                echo -e "${RED}[-] IP $public_ip is High Risk! Requesting new IP from Tor ($clean_attempts/$max_clean_attempts)...${NC}"
                
                # Restart the specific Tor instance to force a new circuit and IP
                pkill -f "node_${code}_${out_port}.conf" 2>/dev/null || true
                sleep 2
                sudo -u debian-tor tor -f "$conf_file" >/dev/null 2>&1 &
                sleep 5 
                
                # Reset connection attempts to give Tor time to connect again
                connect_attempts=0
            fi
            # --- END OF IP API CHECK ---
            
        else
            echo -e "${CYAN}[*] Waiting for Tor connection (Attempt $((connect_attempts+1))/$max_connect_attempts)...${NC}"
            connect_attempts=$((connect_attempts+1))
            sleep 3
        fi
    done
    
    echo -e "${RED}[-] Setup failed or Country restricted for $code - $name (Could not connect to Tor)${NC}\n"
}

# ================= EXIT IP PINNING =================
# Tor picks a random exit relay inside the selected country for every circuit,
# so the IP a website sees may differ from the IP stored for the node.
# Pinning rewrites the node's torrc to "ExitNodes $FINGERPRINT" so the exit
# relay - and therefore the IP - stays exactly the one that was measured.

ONIONOO_URL="${ONIONOO_URL:-https://onionoo.torproject.org/details}"
# Pinning a single relay can raise latency; deploys stay on country rotation
# unless you set PIN_EXIT_ON_DEPLOY=1 or use menu [p].
PIN_EXIT_ON_DEPLOY="${PIN_EXIT_ON_DEPLOY:-0}"

node_probe_ip() {
    curl -s --socks5-hostname "127.0.0.1:$1" https://api.ipify.org --max-time 15 2>/dev/null | tr -d '\0' | head -c 64
}

# fingerprint of the relay that currently answers on this exit IP
onionoo_fingerprint() {
    local ip=$1
    [ -n "$ip" ] || return 1
    curl -s "$ONIONOO_URL?type=relay&search=$ip" --max-time 20 2>/dev/null \
        | jq -r --arg ip "$ip" \
            '(.relays // []) | map(select(((.exit_addresses // []) | index($ip)) != null)) | .[0].fingerprint // empty' 2>/dev/null
}

node_stop()  { pkill -f "$(basename "$1")" 2>/dev/null || true; sleep 2; }
node_start() { sudo -u debian-tor tor -f "$1" >/dev/null 2>&1 & }

# wait for the SOCKS port and print the exit IP ($1=port $2=seconds)
wait_node_ip() {
    local port=$1 left=$2 ip=""
    while [ "$left" -gt 0 ]; do
        ip=$(node_probe_ip "$port")
        if [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then echo "$ip"; return 0; fi
        sleep 3; left=$((left-3))
    done
    return 1
}

node_is_pinned() {
    grep -qE '^ExitNodes[[:space:]]+\$[A-Fa-f0-9]{40}[[:space:]]*$' "$1" 2>/dev/null
}

# pin_node_exit CODE NAME PORT -> 0 when pinned (now or before), 1 otherwise
pin_node_exit() {
    local code=$1 name=$2 out_port=$3
    local conf="$BASE_DIR/node_${code}_${out_port}.conf"
    local data="$DATA_DIR/${code}_${out_port}"
    local ip_file="$data/last_ip.txt" meta="$data/exit_pin.txt"

    [ -f "$conf" ] || { echo -e "  ${RED}✗${NC} $code: config not found"; return 1; }

    if node_is_pinned "$conf"; then
        local cur_fp=$(grep '^ExitNodes' "$conf" | grep -oE '[A-Fa-f0-9]{40}')
        echo -e "  ${GREEN}●${NC} $code $name: already pinned (${cur_fp:0:12}...) ip=${WHITE}$(cat "$ip_file" 2>/dev/null)${NC}"
        return 0
    fi

    local ip=$(cat "$ip_file" 2>/dev/null)
    if ! [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        ip=$(wait_node_ip "$out_port" 30) || { echo -e "  ${RED}✗${NC} $code: no live exit IP"; return 1; }
    fi

    local fp=$(onionoo_fingerprint "$ip")
    if [ ${#fp} -ne 40 ]; then
        echo -e "  ${RED}✗${NC} $code: relay of $ip not found in Onionoo; kept country rotation"
        return 1
    fi

    echo -e "  ${CYAN}[*]${NC} $code $name: pinning relay ${fp:0:12}... for $ip"
    cp -f "$conf" "$conf.pinbak"
    sed -i -E "s|^ExitNodes[[:space:]].*|ExitNodes \$$fp|" "$conf"
    grep -q '^StrictNodes' "$conf" || echo "StrictNodes 1" >> "$conf"
    node_stop "$conf"; node_start "$conf"

    local new_ip=$(wait_node_ip "$out_port" 120)
    if [ -z "$new_ip" ]; then
        mv -f "$conf.pinbak" "$conf"
        node_stop "$conf"; node_start "$conf"
        echo -e "  ${RED}✗${NC} $code: pinned relay unreachable; reverted to country rotation"
        return 1
    fi

    echo "$new_ip" > "$ip_file"
    { echo "fingerprint=$fp"; echo "ip=$new_ip"; echo "pinned_at=$(date -u +%FT%TZ)"; } > "$meta"
    chown debian-tor:debian-tor "$ip_file" "$meta" 2>/dev/null || true
    rm -f "$conf.pinbak"
    echo -e "  ${GREEN}✓${NC} $code $name: pinned -> ${WHITE}$new_ip${NC}"
    return 0
}

# back to per-country rotation
unpin_node_exit() {
    local code=$1 out_port=$2
    local conf="$BASE_DIR/node_${code}_${out_port}.conf"
    local data="$DATA_DIR/${code}_${out_port}"
    [ -f "$conf" ] || return 1
    if ! node_is_pinned "$conf"; then
        echo -e "  ${YELLOW}○${NC} $code: already rotating"
        return 0
    fi
    sed -i -E "s|^ExitNodes[[:space:]].*|ExitNodes {$code}|" "$conf"
    rm -f "$data/exit_pin.txt"
    node_stop "$conf"; node_start "$conf"
    local ip=$(wait_node_ip "$out_port" 120)
    [ -n "$ip" ] && echo "$ip" > "$data/last_ip.txt"
    echo -e "  ${YELLOW}○${NC} $code: back to $code rotation${ip:+ (ip=$ip)}"
}

# measure one HTTP round-trip through the node's SOCKS port; prints seconds
node_measure_latency() {
    local port=$1 i=0 t samples=""
    while [ $i -lt 3 ]; do
        t=$(curl -s -o /dev/null -w '%{time_total}' --socks5-hostname "127.0.0.1:$port" \
            https://www.gstatic.com/generate_204 --max-time 12 2>/dev/null)
        [[ "$t" =~ ^[0-9]+(\.[0-9]+)?$ ]] && samples="${samples}${t}"$'\n'
        i=$((i+1))
    done
    [ -z "$samples" ] && return 1
    printf '%s' "$samples" | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}'
}

lt_than() { awk -v a="$1" -v b="$2" 'BEGIN{exit !(a<b)}'; }

# Sample several exit relays, then pin the fastest one.
# pin_best_exit CODE NAME PORT [ROUNDS]
pin_best_exit() {
    local code=$1 name=$2 out_port=$3 rounds=${4:-5}
    local conf="$BASE_DIR/node_${code}_${out_port}.conf"
    local data="$DATA_DIR/${code}_${out_port}"
    local ip_file="$data/last_ip.txt" meta="$data/exit_pin.txt"
    local samples="$data/exit_samples.txt"

    [ -f "$conf" ] || { echo -e "  ${RED}✗${NC} $code: config not found"; return 1; }
    mkdir -p "$data"

    if node_is_pinned "$conf"; then
        sed -i -E "s|^ExitNodes[[:space:]].*|ExitNodes {$code}|" "$conf"
        rm -f "$meta"
        echo -e "  ${YELLOW}[i]${NC} $code: was pinned - unpinned first to sample different relays"
    fi

    echo -e "  ${CYAN}[*]${NC} $code $name: sampling $rounds exit relays (node restarts each round, stays online after)..."

    : > "$samples"
    local r ip fp lat best_lat="" best_ip="" best_fp=""
    for ((r=1; r<=rounds; r++)); do
        node_stop "$conf"
        node_start "$conf"
        ip=$(wait_node_ip "$out_port" 60)
        if [ -z "$ip" ]; then
            echo -e "    round $r: ${RED}no exit IP${NC}"
            continue
        fi
        fp=$(onionoo_fingerprint "$ip")
        lat=$(node_measure_latency "$out_port")
        [ -n "$lat" ] || lat=""
        if [ ${#fp} -ne 40 ]; then
            echo -e "    round $r: ${WHITE}$ip${NC}  latency=${lat:-n/a}s  ${YELLOW}(no fingerprint, skipped)${NC}"
            continue
        fi
        printf '%s|%s|%s\n' "$ip" "$fp" "$lat" >> "$samples"
        echo -e "    round $r: ${WHITE}$ip${NC}  latency=${WHITE}${lat:-n/a}s${NC}"
        if [ -n "$lat" ] && { [ -z "$best_lat" ] || lt_than "$lat" "$best_lat"; }; then
            best_lat="$lat"; best_ip="$ip"; best_fp="$fp"
        fi
    done

    if [ -z "$best_fp" ]; then
        echo -e "  ${RED}✗${NC} $code: no usable exit sampled; kept country rotation"
        return 1
    fi

    echo -e "  ${GREEN}★${NC} $code: fastest sampled exit ${WHITE}$best_ip${NC} (${best_lat}s)"
    cp -f "$conf" "$conf.pinbak"
    sed -i -E "s|^ExitNodes[[:space:]].*|ExitNodes \$$best_fp|" "$conf"
    grep -q '^StrictNodes' "$conf" || echo "StrictNodes 1" >> "$conf"
    node_stop "$conf"; node_start "$conf"

    local new_ip=$(wait_node_ip "$out_port" 120)
    if [ -z "$new_ip" ]; then
        mv -f "$conf.pinbak" "$conf"
        node_stop "$conf"; node_start "$conf"
        echo -e "  ${RED}✗${NC} $code: best relay unreachable; reverted to country rotation"
        return 1
    fi

    local final_lat=$(node_measure_latency "$out_port")
    echo "$new_ip" > "$ip_file"
    {
        echo "fingerprint=$best_fp"
        echo "ip=$new_ip"
        echo "latency=${final_lat:-$best_lat}"
        echo "samples=$rounds"
        echo "pinned_at=$(date -u +%FT%TZ)"
    } > "$meta"
    chown debian-tor:debian-tor "$ip_file" "$meta" 2>/dev/null || true
    rm -f "$conf.pinbak"
    echo -e "  ${GREEN}✓${NC} $code $name: pinned fastest relay -> ${WHITE}$new_ip${NC}  latency=${WHITE}${final_lat:-n/a}s${NC}"
    return 0
}

pin_menu() {
    check_root
    while true; do
        draw_header
        echo -e "${CYAN}» Exit IP Pinning${NC}\n"
        echo -e "  Pinned: the node always leaves through the same relay, so the IP in"
        echo -e "  ${WHITE}View Active Nodes${NC} is exactly the IP websites and configs see.\n"

        local idx code name out_port conf any=0
        for idx in "${ORDER[@]}"; do
            IFS=':' read -r code name out_port <<< "${NODES[$idx]}"
            conf="$BASE_DIR/node_${code}_${out_port}.conf"
            [ -f "$conf" ] || continue
            any=1
            if node_is_pinned "$conf"; then
                printf "  ${CYAN}[%s]${NC} %s %-18s port:%-6s ${GREEN}PINNED${NC}   ip:%s\n" \
                    "$idx" "${EMOJIS[$code]}" "$name" "$out_port" "$(cat "$DATA_DIR/${code}_${out_port}/last_ip.txt" 2>/dev/null)"
            else
                printf "  ${CYAN}[%s]${NC} %s %-18s port:%-6s ${YELLOW}ROTATING${NC} ip:%s\n" \
                    "$idx" "${EMOJIS[$code]}" "$name" "$out_port" "$(cat "$DATA_DIR/${code}_${out_port}/last_ip.txt" 2>/dev/null)"
            fi
        done
        [ $any -eq 0 ] && echo -e "  ${YELLOW}No installed nodes found.${NC}"

        echo -e "\n${BLUE} ────────────────────────────────────────────────────────${NC}"
        echo -e "  ${GREEN}[1]${NC} ${WHITE}»${NC} Pin current exit of rotating nodes (fast, no benchmark)"
        echo -e "  ${GREEN}[3]${NC} ${WHITE}»${NC} Pin the FASTEST exit relay (benchmark 5 relays)"
        echo -e "  ${YELLOW}[2]${NC} ${WHITE}»${NC} Unpin all pinned nodes (back to rotation)"
        echo -e "  ${RED}[0]${NC} ${WHITE}»${NC} Back"
        echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}\n"

        local opt
        read -p "$(echo -e ${MAGENTA}"Select option: "${NC})" opt
        case $opt in
            1)
                echo ""
                for idx in "${ORDER[@]}"; do
                    IFS=':' read -r code name out_port <<< "${NODES[$idx]}"
                    [ -f "$BASE_DIR/node_${code}_${out_port}.conf" ] || continue
                    pin_node_exit "$code" "$name" "$out_port"
                done
                read -p "$(echo -e ${WHITE}"Press Enter to continue..."${NC})"
                ;;
            3)
                echo ""
                local rounds
                read -p "$(echo -e ${CYAN}"How many relays to test per node? [5]: "${NC})" rounds
                [[ "$rounds" =~ ^[0-9]+$ ]] && [ "$rounds" -ge 2 ] || rounds=5
                for idx in "${ORDER[@]}"; do
                    IFS=':' read -r code name out_port <<< "${NODES[$idx]}"
                    [ -f "$BASE_DIR/node_${code}_${out_port}.conf" ] || continue
                    pin_best_exit "$code" "$name" "$out_port" "$rounds"
                done
                read -p "$(echo -e ${WHITE}"Press Enter to continue..."${NC})"
                ;;
            2)
                echo ""
                for idx in "${ORDER[@]}"; do
                    IFS=':' read -r code name out_port <<< "${NODES[$idx]}"
                    [ -f "$BASE_DIR/node_${code}_${out_port}.conf" ] || continue
                    unpin_node_exit "$code" "$out_port"
                done
                read -p "$(echo -e ${WHITE}"Press Enter to continue..."${NC})"
                ;;
            0) return ;;
        esac
    done
}

# ================= CORE MENUS =================

# Point the launcher and the cron job at the file that is actually being updated.
link_self_runtime() {
    check_root

    # running from a pipe: materialise a real file first
    if [ "$SCRIPT_PATH" == "$SELF_LINK" ] && [ ! -f "$SELF_LINK" ]; then
        echo -e "${YELLOW}[*] Downloading engine to $SELF_LINK ...${NC}"
        if ! curl -fsSL "$UPDATE_URL" -o "$SELF_LINK"; then
            echo -e "${RED}[!] Download failed; no launcher was created.${NC}"
            return 1
        fi
        chmod 755 "$SELF_LINK"
        SCRIPT_PATH="$SELF_LINK"
    fi

    chmod +x "$SCRIPT_PATH" 2>/dev/null || true

    if [ "$SCRIPT_PATH" != "$SELF_LINK" ]; then
        ln -sfn "$SCRIPT_PATH" "$SELF_LINK"
        echo -e "${GREEN}[+] Launcher: ${WHITE}$SELF_LINK${NC} -> ${WHITE}$SCRIPT_PATH${NC}"
    else
        echo -e "${GREEN}[+] Launcher: ${WHITE}$SELF_LINK${NC} (engine itself)${NC}"
    fi

    case "$SCRIPT_PATH" in
        *" "*) echo -e "${YELLOW}[!] The path contains spaces; cron may fail. Use a space-free path.${NC}" ;;
    esac

    cat > "$CRON_HEAL" <<EOF
*/30 * * * * root $SCRIPT_PATH --auto-heal > /dev/null 2>&1
EOF
    chmod 644 "$CRON_HEAL"
    systemctl enable cron  >/dev/null 2>&1 || true
    systemctl restart cron >/dev/null 2>&1 || true
    echo -e "${GREEN}[+] Auto-heal cron: ${WHITE}$SCRIPT_PATH --auto-heal${NC}"
    return 0
}

install_engine() {
    check_root
    draw_header
    echo -e "${YELLOW}[*] Updating package lists...${NC}"
    apt-get update -qq
    echo -e "${YELLOW}[*] Installing prerequisites (Tor, Curl, JQ, Nano, OpenSSL, Zip, Cron)...${NC}"
    apt-get install -y tor tor-geoipdb curl jq nano openssl unzip zip cron
    systemctl stop tor 2>/dev/null || true
    systemctl disable tor 2>/dev/null || true
    mkdir -p "$BASE_DIR"
    mkdir -p "$DATA_DIR"
    chown -R debian-tor:debian-tor "$DATA_DIR" 2>/dev/null || true
    
    link_self_runtime
    
    echo -e "${GREEN}[+] Engine & Core Tools Installed Successfully! Background Auto-Heal is Active.${NC}"
    echo -e "${GREEN}[+] Engine file: ${WHITE}$SCRIPT_PATH${NC}"
    sleep 3
}

uninstall_engine() {
    check_root
    draw_header
    echo -e "${RED}[!] WARNING: This will completely remove Tor and configurations.${NC}"
    read -p "❓ Are you sure? (y/n): " confirm
    if [[ "$confirm" != "y" ]]; then return; fi
    pkill -f "node_" 2>/dev/null || true
    systemctl stop tor 2>/dev/null || true
    apt-get remove --purge -y tor tor-geoipdb
    apt-get autoremove -y
    rm -rf /etc/tor/t_sin_nodes
    rm -rf /var/lib/tor/t_sin_nodes
    rm -f "$CRON_HEAL"
    # remove the launcher only; the engine file you run/update stays untouched
    [ -e "$SELF_LINK" ] && rm -f "$SELF_LINK"
    echo -e "${GREEN}[+] Uninstallation complete.${NC}"
    exit 0
}

list_locations() {
    echo -e "${YELLOW}Available Locations:${NC}\n"
    
    local C_CYAN='\033[1;36m'
    local C_GREEN='\033[1;32m'
    local C_WHITE='\033[1;37m'
    local NC='\033[0m'
    
    local CIRCLE_ON="${C_GREEN}●${NC}"
    local CIRCLE_OFF="${C_WHITE}○${NC}"
    
    for ((i=1; i<=25; i++)); do
        local idx1=$(printf "%02d" $i)
        local idx2=$(printf "%02d" $((i+25)))
        
        IFS=':' read -r code1 name1 port1 <<< "${NODES[$idx1]}"
        local stat1="$CIRCLE_OFF"
        if [ -f "$BASE_DIR/node_${code1}_${port1}.conf" ]; then
            stat1="$CIRCLE_ON"
        fi
        
        local col2_str=""
        if [[ -n "${NODES[$idx2]}" ]]; then
            IFS=':' read -r code2 name2 port2 <<< "${NODES[$idx2]}"
            local stat2="$CIRCLE_OFF"
            if [ -f "$BASE_DIR/node_${code2}_${port2}.conf" ]; then
                stat2="$CIRCLE_ON"
            fi
            col2_str=$(printf "${C_CYAN}[%s]${NC} %b %-16s" "$idx2" "$stat2" "$name2")
        fi
        
        printf "  ${C_CYAN}[%s]${NC} %b %-16s    %b\n" "$idx1" "$stat1" "$name1" "$col2_str"
    done
    
    echo -e "\n  ${RED}00${NC} - ${WHITE}Back to main menu${NC}\n"
}

add_single_node() {
    check_root
    draw_header
    echo -e "${CYAN}» Option 4 - Add Location Node${NC}\n"
    list_locations
    read -p "$(echo -e ${MAGENTA}"Select location index: "${NC})" loc_idx
    if [[ "$loc_idx" == "00" ]]; then return; fi
    p_idx=$(printf "%02d" "$loc_idx")
    if [[ -n "${NODES[$p_idx]}" ]]; then
        IFS=':' read -r code name out_port <<< "${NODES[$p_idx]}"
        
        if [ -f "$BASE_DIR/node_${code}_${out_port}.conf" ]; then
            echo -e "\n${YELLOW}[!] Node $code - $name is already active. You cannot install it again.${NC}"
            sleep 2
        else
            deploy_node "$code" "$name" "$out_port"
            read -p "$(echo -e ${WHITE}"Press Enter to return..."${NC})"
        fi
    fi
}

bulk_add_nodes() {
    check_root
    draw_header
    echo -e "${CYAN}» Option 5 - Bulk Add Nodes${NC}\n"
    echo -e "  ${GREEN}[1]${NC} Deploy All Supported Locations (Full World)"
    echo -e "  ${GREEN}[2]${NC} Custom Batch Deployment (Comma separated selection)"
    echo -e "  ${GREEN}[3]${NC} Deploy Main Countries (TR, US, FR, FI, ES, NL, GB, CA, LU, CH)"
    echo -e "  ${RED}[0]${NC} Go Back\n"
    
    read -p "$(echo -e ${CYAN}"Select deployment mode [0-3]: "${NC})" bulk_opt
    
    if [ "$bulk_opt" == "1" ]; then
        echo -e "${YELLOW}[!] Initiating deployment for ALL uninstalled nodes...${NC}"
        for idx in "${ORDER[@]}"; do
            IFS=':' read -r code name out_port <<< "${NODES[$idx]}"
            
            if [ -f "$BASE_DIR/node_${code}_${out_port}.conf" ]; then
                continue
            fi
            
            echo -e "\n${CYAN}[*] Processing ${WHITE}$code - $name${CYAN}...${NC}"
            deploy_node "$code" "$name" "$out_port"
            sleep 1 
        done
        echo -e "\n${GREEN}[+] Full deployment sequence complete!${NC}"
        read -p "$(echo -e ${WHITE}"Press Enter to return to main menu..."${NC})"
        
    elif [ "$bulk_opt" == "2" ]; then
        list_locations
        echo -e "${YELLOW}Example format: 1, 4, 15, 22${NC}"
        read -p "$(echo -e ${CYAN}"Enter indices separated by comma: "${NC})" custom_list
        
        if [ -z "$custom_list" ] || [ "$custom_list" == "00" ] || [ "$custom_list" == "0" ]; then return; fi
        
        IFS=',' read -ra ADDR <<< "$custom_list"
        for i in "${ADDR[@]}"; do
            local clean_i=$(echo "$i" | sed 's/^0*//' | tr -d ' ')
            if [ -n "$clean_i" ]; then
                local p_idx=$(printf "%02d" "$clean_i")
                if [[ -n "${NODES[$p_idx]}" ]]; then
                    IFS=':' read -r code name out_port <<< "${NODES[$p_idx]}"
                    
                    if [ -f "$BASE_DIR/node_${code}_${out_port}.conf" ]; then
                        echo -e "${YELLOW}[!] $code - $name is already active. Skipping...${NC}"
                    else
                        echo -e "\n${CYAN}[*] Processing ${WHITE}$code - $name${CYAN}...${NC}"
                        deploy_node "$code" "$name" "$out_port"
                        sleep 1
                    fi
                fi
            fi
        done
        echo -e "\n${GREEN}[+] Custom batch deployment sequence complete!${NC}"
        read -p "$(echo -e ${WHITE}"Press Enter to return to main menu..."${NC})"

    elif [ "$bulk_opt" == "3" ]; then
        echo -e "${YELLOW}[!] Initiating deployment for Main Countries...${NC}"
        local main_list=("02" "03" "04" "08" "12" "13" "15" "17" "36" "37")
        for p_idx in "${main_list[@]}"; do
            IFS=':' read -r code name out_port <<< "${NODES[$p_idx]}"
            
            if [ -f "$BASE_DIR/node_${code}_${out_port}.conf" ]; then
                echo -e "${YELLOW}[!] $code - $name is already active. Skipping...${NC}"
                continue
            fi
            
            echo -e "\n${CYAN}[*] Processing ${WHITE}$code - $name${CYAN}...${NC}"
            deploy_node "$code" "$name" "$out_port"
            sleep 1 
        done
        echo -e "\n${GREEN}[+] Main Countries deployment sequence complete!${NC}"
        read -p "$(echo -e ${WHITE}"Press Enter to return to main menu..."${NC})"
    fi
}

view_active_nodes() {
    while true; do
        draw_header
        echo -e "${CYAN}» Option 6 - Active Nodes Monitor (Instant View Mode)${NC}"
        echo -e "${YELLOW}[*] Live monitoring... Fetching data directly from cache without active API checks.${NC}\n"
        
        echo -e "${BLUE}┌──────┬──────┬──────────────────────┬─────────────┬──────────────┬──────────────────┐${NC}"
        echo -e "${BLUE}│${WHITE} ID   ${BLUE}│${WHITE} CC   ${BLUE}│${WHITE} Location             ${BLUE}│${WHITE} Tor Port    ${BLUE}│${WHITE} Status       ${BLUE}│${WHITE} Live IP          ${BLUE}│${NC}"
        echo -e "${BLUE}├──────┼──────┼──────────────────────┼─────────────┼──────────────┼──────────────────┤${NC}"
        
        local found=0
        for idx in "${ORDER[@]}"; do
            local details="${NODES[$idx]}"
            IFS=':' read -r code name out_port <<< "$details"
            
            local conf_file="$BASE_DIR/node_${code}_${out_port}.conf"
            local ip_file="$DATA_DIR/${code}_${out_port}/last_ip.txt"
            
            if [ -f "$conf_file" ]; then
                found=1
                
                local display_ip="Waiting..."
                if [ -f "$ip_file" ] && [ -s "$ip_file" ]; then
                    display_ip=$(cat "$ip_file")
                fi
                
                if pgrep -f "node_${code}_${out_port}.conf" > /dev/null; then
                    local status_txt="ONLINE"
                    node_is_pinned "$BASE_DIR/node_${code}_${out_port}.conf" && status_txt="PINNED"
                    printf "${BLUE}│ ${CYAN}%-4s ${BLUE}│ ${WHITE}%-4s ${BLUE}│ ${WHITE}%-20s ${BLUE}│ ${MAGENTA}%-11s ${BLUE}│ ${GREEN}%-12s ${BLUE}│ ${GREEN}%-16s ${BLUE}│${NC}\n" "$idx" "$code" "$name" "$out_port" "$status_txt" "$display_ip"
                else
                    rm -f "$ip_file"
                    sudo -u debian-tor tor -f "$conf_file" >/dev/null 2>&1 &
                    
                    printf "${BLUE}│ ${CYAN}%-4s ${BLUE}│ ${WHITE}%-4s ${BLUE}│ ${WHITE}%-20s ${BLUE}│ ${MAGENTA}%-11s ${BLUE}│ ${YELLOW}%-12s ${BLUE}│ ${YELLOW}%-16s ${BLUE}│${NC}\n" "$idx" "$code" "$name" "$out_port" "HEALING..." "Restarting..."
                    
                    (
                        while true; do
                            sleep 8
                            local new_ip=$(curl -s --socks5-hostname 127.0.0.1:$out_port https://api.ipify.org --max-time 15 || true)
                            if [[ "$new_ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
                                echo "$new_ip" > "$ip_file"
                                break
                            fi
                            pkill -HUP -f "node_${code}_${out_port}.conf" 2>/dev/null || true
                        done
                    ) &
                fi
            fi
        done
        
        if [ $found -eq 0 ]; then
            printf "${BLUE}│ ${YELLOW}%-82s ${BLUE}│${NC}\n" "No active nodes found in the system."
        fi
        echo -e "${BLUE}└──────┴──────┴──────────────────────┴─────────────┴──────────────┴──────────────────┘${NC}\n"
        
        echo -e "${MAGENTA}[ Live Monitoring Active ]${NC} Screen refreshes every 3 seconds."
        echo -e "${WHITE}Press any key (or Enter) to stop monitoring and return to main menu...${NC}"
        
        if read -t 3 -n 1 -s key; then
            break
        fi
    done
}

edit_delete_nodes() {
    draw_header
    echo -e "📌 ${MAGENTA}[ DELETE ACTIVE NODE ]${NC}"
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────${NC}"
    local active_nodes=()
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name out_port <<< "${NODES[$idx]}"
        if pgrep -f "node_${code}_${out_port}.conf" > /dev/null; then
            active_nodes+=("$idx")
            local emoji="${EMOJIS[$code]}"
            printf "  ${CYAN}[%s]${NC} %s %-18s \tTorPort:${MAGENTA}%s${NC}\n" "$idx" "$emoji" "$name" "$out_port"
        fi
    done
    if [ ${#active_nodes[@]} -eq 0 ]; then
        echo -e "  ${RED}No active nodes to delete.${NC}"; sleep 2; return
    fi
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────${NC}"
    echo -e "  ${RED}[99] DELETE ALL ACTIVE NODES (Clear All)${NC}"
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────${NC}"
    
    read -p "$(echo -e ${CYAN}"Select ID to stop/delete (or 0 to cancel): "${NC})" del_sel
    
    if [[ "$del_sel" == "0" || -z "$del_sel" ]]; then return; fi
    
    if [[ "$del_sel" == "99" ]]; then
        echo -e "\n${YELLOW}[!] Deleting ALL active nodes... Please wait.${NC}"
        for idx in "${active_nodes[@]}"; do
            IFS=':' read -r code name out_port <<< "${NODES[$idx]}"
            pkill -9 -f "node_${code}_${out_port}.conf" 2>/dev/null || true
        done
        sleep 1.5
        for idx in "${active_nodes[@]}"; do
            IFS=':' read -r code name out_port <<< "${NODES[$idx]}"
            rm -f "$BASE_DIR/node_${code}_${out_port}.conf"
            rm -rf "$DATA_DIR/${code}_${out_port}" 2>/dev/null || true
        done
        echo -e "${GREEN}[+] All nodes removed successfully.${NC}"; sleep 2
        return
    fi

    del_sel=$(printf "%02d" $((10#$del_sel)) 2>/dev/null || echo "")
    if [[ -n "${NODES[$del_sel]}" ]]; then
        IFS=':' read -r code name out_port <<< "${NODES[$del_sel]}"
        pkill -9 -f "node_${code}_${out_port}.conf" 2>/dev/null || true
        sleep 1
        rm -f "$BASE_DIR/node_${code}_${out_port}.conf"
        rm -rf "$DATA_DIR/${code}_${out_port}" 2>/dev/null || true
        echo -e "${GREEN}[+] Node removed.${NC}"; sleep 2
    fi
}

# ================= 3X-UI PANEL INTEGRATION =================
# 3x-ui manager taken from this repository's history (commit f927647).
# Auth: panel URL + admin API token (Authorization: Bearer) - no username/password.

STATE_DIR="$BASE_DIR/state"
have() { command -v "$1" > /dev/null 2>&1; }
err()  { echo -e "${RED}[-]${NC} $*" >&2; }

xui_manage() {
    check_root
    have python3 && have jq && have openssl || { err "python3, jq, openssl required"; return 1; }
    local idx code name port nodes='[]'
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name port <<< "${NODES[$idx]}"
        nodes=$(jq -c --arg code "$code" --arg name "$name" --arg flag "${EMOJIS[$code]}" --argjson port "$port" '. + [{code:$code,name:$name,flag:$flag,port:$port}]' <<< "$nodes") || return 1
    done
    NODE_APP_BASE="$BASE_DIR" NODE_APP_DATA="$DATA_DIR" NODE_APP_STATE="$STATE_DIR" NODE_APP_NODES="$nodes" PYTHONIOENCODING=utf-8 python3 - <<'NODE_APP_XUI_PY'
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
    # 3x-ui forces every inbound tag to 'inbound-<port>' when the inbound is saved
    # (web/controller/inbound.go). A route that references another tag never
    # matches, so traffic falls through to the default outbound = the server's
    # own IP instead of the Tor exit. Use the tag the panel will really use.
    itag, otag = 'inbound-'+str(port), 'node-app-'+code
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
    # A country is usable when its Tor instance is configured on disk and its
    # SOCKS port answers. layout: BASE/node_<CODE>_<PORT>.conf + DATA/<CODE>_<PORT>/last_ip.txt
    base=os.environ['NODE_APP_BASE']; data=os.environ.get('NODE_APP_DATA') or base
    nodes=json.loads(os.environ['NODE_APP_NODES'])
    result={}
    for n in nodes:
        code=n['code']; port=n['port']
        conf=os.path.join(base,f'node_{code}_{port}.conf')
        try:
            with open(conf, encoding='utf-8') as f: cfg=f.read()
        except OSError: continue
        if not re.search(r'^SocksPort\s+0\.0\.0\.0:'+str(port)+r'\s*$',cfg,re.M): continue
        # accept both rotation ('ExitNodes {US}') and a pinned relay
        # ('ExitNodes $FINGERPRINT'); pinning must not hide the country
        if not re.search(r'^ExitNodes\s+(\{'+code+r'\}|\$[A-Fa-f0-9]{40})\s*$',cfg,re.M): continue
        try:
            with socket.create_connection(('127.0.0.1',port),timeout=1): pass
        except OSError: continue
        result[code]=n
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


def _sig(value):
    return json.dumps(value, sort_keys=True, ensure_ascii=False)

def config_signature(cfg):
    outbounds=sorted(_sig(o) for o in (cfg.get('outbounds') or []) if isinstance(o,dict))
    rules=sorted(_sig(r) for r in ((cfg.get('routing') or {}).get('rules') or []) if isinstance(r,dict))
    return outbounds, rules

def _socks_target(settings):
    # Only the address/port decide where traffic really goes, and the panel may
    # reserialise the rest of the object (key order, added defaults, port type).
    data=obj(settings or {})
    servers=data.get('servers') if isinstance(data,dict) else None
    if servers is None: return None
    target=[]
    for server in servers:
        if not isinstance(server,dict): return None
        port=server.get('port')
        target.append((str(server.get('address','')), int(port) if str(port).isdigit() else port))
    return target

def _rule_key(rule):
    tags=rule.get('inboundTag')
    if isinstance(tags,str): tags=[tags]
    elif not isinstance(tags,list): tags=[]
    return (rule.get('type','field'), tuple(sorted(str(t) for t in tags)), str(rule.get('outboundTag','')))

def _outbound_ok(got, want):
    if not isinstance(got,dict): return False
    if got.get('protocol')!=want.get('protocol'): return False
    return _socks_target(got.get('settings'))==_socks_target(want.get('settings'))

def changes_contain(actual, wanted):
    """3x-ui rewrites the template on save (rule order, api rule first, extra
    defaults, formatting), so only our own objects are checked: the outbound must
    exist with the same protocol and SOCKS target, and the route must be present."""
    out_idx={o.get('tag'):o for o in (actual.get('outbounds') or []) if isinstance(o,dict)}
    for o in (wanted.get('outbounds') or []):
        if isinstance(o,dict) and not _outbound_ok(out_idx.get(o.get('tag')),o): return False
    have={_rule_key(r) for r in ((actual.get('routing') or {}).get('rules') or []) if isinstance(r,dict)}
    for r in ((wanted.get('routing') or {}).get('rules') or []):
        if isinstance(r,dict) and _rule_key(r) not in have: return False
    return True

def changes_absent(actual, removed):
    # A deletion is confirmed only when our objects are really gone.
    tags={o.get('tag') for o in (removed.get('outbounds') or []) if isinstance(o,dict)}
    if any(o.get('tag') in tags for o in (actual.get('outbounds') or []) if isinstance(o,dict)): return False
    have={_rule_key(r) for r in ((actual.get('routing') or {}).get('rules') or []) if isinstance(r,dict)}
    for r in ((removed.get('routing') or {}).get('rules') or []):
        if isinstance(r,dict) and _rule_key(r) in have: return False
    return True

def describe_gap(actual, wanted):
    problems=[]
    out_idx={o.get('tag'):o for o in (actual.get('outbounds') or []) if isinstance(o,dict)}
    for o in (wanted.get('outbounds') or []):
        if not isinstance(o,dict): continue
        got=out_idx.get(o.get('tag'))
        if got is None: problems.append('outbound '+str(o.get('tag'))+' is missing in the panel')
        elif not _outbound_ok(got,o): problems.append('outbound '+str(o.get('tag'))+' is '+_sig(got)[:160])
    have={_rule_key(r) for r in ((actual.get('routing') or {}).get('rules') or []) if isinstance(r,dict)}
    for r in ((wanted.get('routing') or {}).get('rules') or []):
        if isinstance(r,dict) and _rule_key(r) not in have:
            problems.append('rule '+str(r.get('inboundTag'))+' -> '+str(r.get('outboundTag'))+' is missing in the panel')
    return '; '.join(problems) or 'no difference found'

def adoptable(config, ins, code, otag, nodes):
    """Objects with our exact shape but no saved state come from a run that was
    interrupted after the panel committed the write. Adopt them instead of
    refusing, so those countries can be used without touching the panel."""
    outs=[o for o in config['outbounds'] if o.get('tag')==otag]
    if len(outs)!=1 or outs[0].get('protocol')!='socks': return None
    if _socks_target(outs[0].get('settings'))!=[('127.0.0.1',int(nodes[code]['port']))]: return None
    rules=[r for r in config['routing']['rules'] if r.get('outboundTag')==otag]
    if len(rules)!=1: return None
    rule=rules[0]
    if set(rule)-{'type','inboundTag','outboundTag'} or rule.get('type','field')!='field': return None
    tags=rule.get('inboundTag')
    if not isinstance(tags,list) or len(tags)!=1 or not isinstance(tags[0],str) or not tags[0]: return None
    found=[i for i in ins if i.get('tag')==tags[0]]
    if len(found)!=1: return None
    inbound=found[0]
    if not isinstance(inbound.get('id'),int) or not isinstance(inbound.get('port'),int): return None
    settings=obj(inbound.get('settings') or {})
    if not isinstance(settings,dict) or settings.get('clients'): return None
    return {'id':inbound['id'],'inboundTag':tags[0],'outboundTag':otag,'port':inbound['port'],'phase':'complete'}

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
            otag='node-app-'+c; rec=state['countries'].get(c)
            itag=rec.get('inboundTag') if isinstance(rec,dict) and isinstance(rec.get('inboundTag'),str) else ''
            matched_in=[i for i in ins if itag and i.get('tag')==itag]
            matched_out=[o for o in config['outbounds'] if o.get('tag')==otag]
            related=[r for r in rules if r.get('outboundTag')==otag or
                     (itag and (r.get('inboundTag')==itag or
                      (isinstance(r.get('inboundTag'),list) and itag in r['inboundTag'])))]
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
                adopted=adoptable(config,ins,c,otag,nodes)
                if adopted is None:
                    results[c]=('not added','conflicting unmanaged tag or route; review required'); continue
                state['countries'][c]=adopted; atomic(path,state)
                results[c]=('already exists','adopted the objects an interrupted run left behind'); continue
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
        if config_signature(fresh)!=config_signature(config) or stable_inbounds(panel.inbounds())!=stable_inbounds(ins):
            for c,_ in plans: results[c]=('not added','panel changed during confirmation; retry')
            return
        for idx,(code,(ib,out,rule)) in enumerate(plans):
            try:
                # API failure may occur after the server committed a write. Never
                # continue to another mutation when the result is uncertain.
                result=panel.add(ib); ident=result['id']
                actual_tag=result.get('tag') or ib['tag']
                if actual_tag!=ib['tag']:
                    # The panel re-tagged the inbound; keep the route in sync so the
                    # traffic really goes through the Tor outbound.
                    print('  '+color('1;33','[i]')+' panel tagged the inbound "'+str(actual_tag)+'"; route rewritten.')
                    ib=dict(ib); ib['tag']=actual_tag
                    rule=dict(rule); rule['inboundTag']=[actual_tag]
                state['countries'][code]={'id':ident,'inboundTag':ib['tag'],'outboundTag':out['tag'],'port':ib['port'],'phase':'inbound-created'}
                atomic(path,state)
                new=copy.deepcopy(config); new['outbounds'].append(out); new['routing']['rules'].append(rule)
                fresh,_=panel.template()
                if config_signature(fresh)!=config_signature(config): raise PanelError('Xray template changed; refusing to overwrite')
                panel.save(new,testurl)
                added={'outbounds':[out],'routing':{'rules':[rule]}}
                actual,_=panel.template()
                if not changes_contain(actual,added):
                    time.sleep(2); actual,_=panel.template()
                if not changes_contain(actual,added):
                    raise PanelError('Xray update not confirmed: '+describe_gap(actual,added))
                # 3x-ui rewrites/normalises the template on save; adopt its copy as
                # the baseline so the next country starts from the real state.
                state['countries'][code]['phase']='complete';atomic(path,state);config=actual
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
            if not isinstance(itag,str) or not itag: issue='missing route and unrecognized recorded inbound tag'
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
    if config_signature(fresh)!=config_signature(config) or stable_inbounds(panel.inbounds())!=stable_inbounds(ins):
        raise PanelError('Panel changed during confirmation; no changes made; retry.')
    for plan in plans:
        c=plan['code']; rec=state['countries'][c]; new=copy.deepcopy(config)
        new['routing']['rules']=[r for r in new['routing']['rules'] if r not in plan['routes']]
        new['outbounds']=[o for o in new['outbounds'] if o.get('tag')!=plan['outbound']]
        fresh,_=panel.template()
        if config_signature(fresh)!=config_signature(config): raise PanelError('Xray template changed; refusing to overwrite.')
        panel.save(new,testurl)
        removed={'outbounds':[o for o in config['outbounds'] if o.get('tag')==plan['outbound']],'routing':{'rules':plan['routes']}}
        actual,_=panel.template()
        if not (changes_absent(actual,removed) and changes_contain(actual,new)):
            time.sleep(2); actual,_=panel.template()
        if not (changes_absent(actual,removed) and changes_contain(actual,new)):
            raise PanelError(c+': Xray update not confirmed; inspect the panel and backup.')
        rec['phase']='route-removed'; atomic(path,state); config=actual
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

# ================= MENU LOOP =================
while true; do
    draw_header
    if command -v tor &> /dev/null && command -v jq &> /dev/null; then
        echo -e "   ${WHITE}System Status:${NC} ${GREEN}Engine Ready${NC}"
    else
        echo -e "   ${WHITE}System Status:${NC} ${RED}Not Ready${NC}"
    fi
    echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}"
    echo -e "  ${CYAN}[1]${NC} ${WHITE}»${NC} Install Engine & Core Tools"
    echo -e "  ${CYAN}[2]${NC} ${WHITE}»${NC} Update System"
    echo -e "  ${CYAN}[3]${NC} ${WHITE}»${NC} Uninstall System"
    echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}"
    echo -e "  ${GREEN}[4]${NC} ${WHITE}»${NC} Add Location Node (Single)"
    echo -e "  ${GREEN}[5]${NC} ${WHITE}»${NC} Bulk Add Nodes (Multiple/All)"
    echo -e "  ${GREEN}[6]${NC} ${WHITE}»${NC} View Active Nodes"
    echo -e "  ${GREEN}[7]${NC} ${WHITE}»${NC} Edit or Delete Nodes"
    echo -e "  ${CYAN}[8]${NC} ${WHITE}»${NC} Advanced Port Settings"
    echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}"
    echo -e "  ${GREEN}[p]${NC} ${WHITE}»${NC} Pin Exit IP (same IP as shown, no rotation)"
    echo -e "  ${YELLOW}[9]${NC} ${WHITE}»${NC} Panel 3x-ui Integration"
    echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}"
    echo -e "  ${RED}[0]${NC} ${WHITE}»${NC} Exit Program"
    echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}\n"
    
    read -p "$(echo -e ${MAGENTA}"Enter choice [0-9,p]: "${NC})" main_choice

    case $main_choice in
        1) install_engine ;;
        2|8) echo -e "${YELLOW}[!] This feature is currently locked for this tier.${NC}"; sleep 2 ;;
        3) uninstall_engine ;;
        4) add_single_node ;;
        5) bulk_add_nodes ;;
        6) view_active_nodes ;;
        7) edit_delete_nodes ;;
        9) xui_manage ;;
        p|P) pin_menu ;;
        0) clear; exit 0 ;;
        *) ;;
    esac
done
