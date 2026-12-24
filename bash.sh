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
                echo -e "${GREEN}[+] Online -> ${WHITE}$code - $name ${GREEN}($public_ip)${NC}\n"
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

# ================= CORE MENUS =================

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
    
    cp "$0" /usr/local/bin/tor-automate
    chmod +x /usr/local/bin/tor-automate
    echo "*/30 * * * * root /usr/local/bin/tor-automate --auto-heal > /dev/null 2>&1" > /etc/cron.d/tor_automate_heal
    chmod 644 /etc/cron.d/tor_automate_heal
    systemctl restart cron 2>/dev/null || true
    
    echo -e "${GREEN}[+] Engine & Core Tools Installed Successfully! Background Auto-Heal is Active.${NC}"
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
    rm -f /etc/cron.d/tor_automate_heal
    rm -f /usr/local/bin/tor-automate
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
                    printf "${BLUE}│ ${CYAN}%-4s ${BLUE}│ ${WHITE}%-4s ${BLUE}│ ${WHITE}%-20s ${BLUE}│ ${MAGENTA}%-11s ${BLUE}│ ${GREEN}%-12s ${BLUE}│ ${GREEN}%-16s ${BLUE}│${NC}\n" "$idx" "$code" "$name" "$out_port" "ONLINE" "$display_ip"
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
# API reference (3x-ui v2.x):
#   POST /login                        {username,password}  -> session cookie "3x-ui"
#   GET  /panel/api/inbounds/list      -> {"success":true,"obj":[inbound,...]}
#   POST /panel/api/inbounds/add       JSON inbound body
#   POST /panel/xray/                  -> {"obj":{"xraySetting":{...},"outboundTestUrl":"..."}}
#   POST /panel/xray/update            xraySetting=<json>&outboundTestUrl=<url>
#   POST /panel/server/restartXrayService
# Note: 3x-ui auto-tags every inbound as "inbound-<port>", so routing rules
#       are keyed on that tag.

xui_normalize_url() {
    local u="$1"
    u="${u%/}"
    [[ "$u" =~ ^https?:// ]] || u="https://$u"
    echo "$u"
}

# xui_api METHOD PATH [JSON_BODY]
xui_api() {
    local method=$1
    local path=$2
    local body=${3:-}

    if [ -n "$body" ]; then
        curl -s -k -b "$XUI_COOKIE" -c "$XUI_COOKIE" -X "$method" "$URL$path" \
            --max-time 30 -H "Accept: application/json" \
            -H "Content-Type: application/json" --data "$body" | tr -d '\0'
    else
        curl -s -k -b "$XUI_COOKIE" -c "$XUI_COOKIE" -X "$method" "$URL$path" \
            --max-time 30 -H "Accept: application/json" | tr -d '\0'
    fi
}

xui_logged_in() {
    [ -f "$XUI_COOKIE" ] || return 1
    local r=$(xui_api GET "/panel/api/inbounds/list")
    echo "$r" | jq -e '.success == true' >/dev/null 2>&1
}

xui_save_conf() {
    mkdir -p "$BASE_DIR"
    cat > "$XUI_CONF" <<EOF
URL=$URL
USER=$USER
PASS=$PASS
EOF
    chmod 600 "$XUI_CONF"
}

# xui_do_login URL USER PASS  -> 0 on success, 1 on failure (XUI_LAST_MSG holds panel message)
xui_do_login() {
    URL="$1"
    USER="$2"
    PASS="$3"
    XUI_LAST_MSG=""
    mkdir -p "$BASE_DIR"
    rm -f "$XUI_COOKIE"

    local resp=$(curl -s -k -c "$XUI_COOKIE" -X POST "$URL/login" \
        --max-time 25 -H "Accept: application/json" \
        --data-urlencode "username=$USER" \
        --data-urlencode "password=$PASS" | tr -d '\0')

    if echo "$resp" | jq -e '.success == true' >/dev/null 2>&1; then
        return 0
    fi

    XUI_LAST_MSG=$(echo "$resp" | jq -r '.msg // empty' 2>/dev/null)
    [ -z "$XUI_LAST_MSG" ] && XUI_LAST_MSG=$(echo "$resp" | head -c 120)
    rm -f "$XUI_COOKIE"
    return 1
}

xui_login() {
    check_root
    draw_header
    echo -e "⏳ ${CYAN}Connecting to 3x-ui panel...${NC}"
    mkdir -p "$BASE_DIR"

    if [ -f "$XUI_CONF" ]; then
        source "$XUI_CONF" 2>/dev/null || true
        if [ -n "$URL" ]; then
            echo -e "\n${GREEN}[+] Saved panel found:${NC} ${WHITE}$URL${NC}"
            read -p "$(echo -e ${CYAN}"❓ Do you want to use the saved session? (Y/n): "${NC})" use_saved
            if [[ -z "$use_saved" || "${use_saved,,}" == "y" ]]; then
                if xui_logged_in; then
                    echo -e "${GREEN}🟢 Login resumed successfully!${NC}"
                    sleep 1
                    xui_menu
                    return
                fi
                echo -e "${YELLOW}[~] Session expired, logging in again...${NC}"
                if xui_do_login "$URL" "$USER" "$PASS"; then
                    echo -e "${GREEN}🟢 Login successful!${NC}"
                    sleep 1
                    xui_menu
                    return
                fi
                echo -e "${RED}[!] Login failed${XUI_LAST_MSG:+ : $XUI_LAST_MSG}${NC}"
                sleep 2
            fi
        fi
    fi

    echo -e "\n${YELLOW}[~] Panel details${NC}"
    read -p "  Panel URL (e.g. https://1.2.3.4:2053) []: " p_url
    read -p "  Admin username []: " p_user
    read -s -p "  Admin password: " p_pass
    echo ""

    if [ -z "$p_url" ] || [ -z "$p_user" ]; then
        echo -e "${RED}[!] URL and username are required.${NC}"; sleep 2; return
    fi

    p_url=$(xui_normalize_url "$p_url")

    echo -e "${YELLOW}[~] Logging in...${NC}"
    if xui_do_login "$p_url" "$p_user" "$p_pass"; then
        xui_save_conf
        echo -e "${GREEN}🟢 Login successful!${NC}"
        sleep 1
        xui_menu
    else
        echo -e "${RED}[!] Login failed${XUI_LAST_MSG:+ : $XUI_LAST_MSG}${NC}"
        echo -e "${YELLOW}    Check URL / username / password (2FA must be disabled for this account).${NC}"
        sleep 3
    fi
}

xui_menu() {
    while true; do
        draw_header
        echo -e "📌 ${MAGENTA}[ 3X-UI CONTROL PANEL ]${NC}"
        echo -e "${BLUE}=============================================${NC}"
        echo -e "  ${WHITE}Panel:${NC} ${CYAN}$URL${NC}"
        echo -e "${BLUE}=============================================${NC}"
        echo -e "  ${GREEN}[1]${NC} Auto-Extract Inbounds & Inject Tor Nodes"
        echo -e "  ${RED}[2]${NC} Logout (Exit Panel)"
        echo -e "  ${YELLOW}[0]${NC} Return to Main Menu"
        echo -e "${BLUE}=============================================${NC}\n"
        read -p "$(echo -e ${CYAN}"Selected option: "${NC})" panel_opt

        if [ "$panel_opt" == "0" ]; then
            break
        elif [ "$panel_opt" == "2" ]; then
            rm -f "$XUI_COOKIE" "$XUI_CONF"
            echo -e "${GREEN}[+] Logged out.${NC}"
            sleep 1
            break
        elif [ "$panel_opt" == "1" ]; then
            xui_inject_nodes
        fi
    done
}

xui_inject_nodes() {
    source "$XUI_CONF" 2>/dev/null || true
    if [ -z "$URL" ]; then
        echo -e "${RED}[!] No panel session. Please login again.${NC}"; sleep 2; return
    fi

    if ! xui_logged_in; then
        echo -e "${YELLOW}[~] Session expired, re-login...${NC}"
        if ! xui_do_login "$URL" "$USER" "$PASS"; then
            echo -e "${RED}[!] Login failed${XUI_LAST_MSG:+ : $XUI_LAST_MSG}${NC}"; sleep 2; return
        fi
    fi

    local installed=()
    for idx in "${ORDER[@]}"; do
        IFS=':' read -r code name out_port <<< "${NODES[$idx]}"
        if [ -f "$BASE_DIR/node_${code}_${out_port}.conf" ]; then
            installed+=("$idx")
        fi
    done

    if [ ${#installed[@]} -eq 0 ]; then
        echo -e "\n${RED}[!] No installed Tor nodes found. Please install nodes first.${NC}"; sleep 2; return
    fi

    echo -e "\n📌 ${MAGENTA}[ INSTALLED NODES TO ADD ]${NC}"
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────${NC}"
    for idx in "${installed[@]}"; do
        IFS=':' read -r code name out_port <<< "${NODES[$idx]}"
        printf "  ${CYAN}[%s]${NC} %s %-18s \tTorPort:${MAGENTA}%s${NC}\n" "$idx" "${EMOJIS[$code]}" "$name" "$out_port"
    done
    echo -e "${BLUE}──────────────────────────────────────────────────────────────────${NC}"

    local selected_nodes=()
    read -p "$(echo -e ${CYAN}"Select Node IDs to add to Panel (e.g. 01,05) or type 'all' [Default: all]: "${NC})" user_selection

    if [[ -z "$user_selection" || "${user_selection,,}" == "all" ]]; then
        selected_nodes=("${installed[@]}")
    else
        IFS=',' read -ra SEL_ADDR <<< "$user_selection"
        for s in "${SEL_ADDR[@]}"; do
            local clean_s=$(echo "$s" | sed 's/^0*//' | tr -d ' ')
            if [ -n "$clean_s" ]; then
                local p_idx=$(printf "%02d" "$clean_s" 2>/dev/null)
                local is_installed=0
                for inst_node in "${installed[@]}"; do
                    if [[ "$inst_node" == "$p_idx" ]]; then is_installed=1; break; fi
                done
                if [[ $is_installed -eq 1 ]]; then
                    local is_duplicate=0
                    for sel_node in "${selected_nodes[@]}"; do
                        if [[ "$sel_node" == "$p_idx" ]]; then is_duplicate=1; break; fi
                    done
                    [[ $is_duplicate -eq 0 ]] && selected_nodes+=("$p_idx")
                else
                    echo -e "${YELLOW}[!] Node ID $p_idx is not installed or invalid. Skipping...${NC}"
                fi
            fi
        done
    fi

    if [ ${#selected_nodes[@]} -eq 0 ]; then
        echo -e "\n${RED}[!] No valid nodes selected. Returning to menu...${NC}"; sleep 2; return
    fi

    echo -e "\n${YELLOW}[~] Fetching inbounds from 3x-ui...${NC}"
    local INB_FILE="$BASE_DIR/xui_inbounds.json"
    local list_resp=$(xui_api GET "/panel/api/inbounds/list")
    if ! echo "$list_resp" | jq -e '.success == true' >/dev/null 2>&1; then
        echo -e "${RED}[!] Could not read inbounds list from panel.${NC}"
        echo -e "${YELLOW}    Response: $(echo "$list_resp" | head -c 160)${NC}"
        read -p "$(echo -e ${WHITE}"Press [Enter] to return..."${NC})"
        return
    fi
    echo "$list_resp" | jq -c '.obj // []' > "$INB_FILE"
    local inb_count=$(jq 'length' "$INB_FILE" 2>/dev/null || echo 0)

    if [ "$inb_count" -eq 0 ]; then
        echo -e "${RED}[!] No inbound found on the panel.${NC}"
        echo -e "${YELLOW}    Create at least one inbound in 3x-ui first, then run this again.${NC}"
        read -p "$(echo -e ${WHITE}"Press [Enter] to return..."${NC})"
        return
    fi

    echo -e "\n📌 ${MAGENTA}[ SELECT INBOUND TO CLONE FROM ]${NC}"
    echo -e "${BLUE}────────────────────────────────────────────────────────────────────────────${NC}"
    printf "  ${WHITE}#    Port     Protocol      Network    Security    Remark${NC}\n"
    echo -e "${BLUE}────────────────────────────────────────────────────────────────────────────${NC}"

    local i port proto net sec remark
    for ((i=0; i<inb_count; i++)); do
        port=$(jq -r ".[$i].port // empty" "$INB_FILE")
        proto=$(jq -r ".[$i].protocol // empty" "$INB_FILE")
        net=$(jq -r ".[$i].streamSettings | if type==\"string\" then (fromjson? // {}) else . end | .network // \"tcp\"" "$INB_FILE" 2>/dev/null)
        sec=$(jq -r ".[$i].streamSettings | if type==\"string\" then (fromjson? // {}) else . end | .security // \"none\"" "$INB_FILE" 2>/dev/null)
        remark=$(jq -r ".[$i].remark // empty" "$INB_FILE")
        printf "  ${CYAN}[%d]${NC}  %-8s %-13s %-10s %-11s %s\n" "$((i+1))" "$port" "$proto" "$net" "$sec" "$remark"
    done
    echo -e "${BLUE}────────────────────────────────────────────────────────────────────────────${NC}"
    echo -e "  ${RED}[0] Go Back${NC}"
    echo -e "${BLUE}────────────────────────────────────────────────────────────────────────────${NC}"

    read -p "$(echo -e ${CYAN}"Select inbound to clone (e.g. 1): "${NC})" inb_sel
    if [ "$inb_sel" == "0" ] || [ -z "$inb_sel" ]; then return; fi
    if ! [[ "$inb_sel" =~ ^[0-9]+$ ]] || [ "$inb_sel" -gt "$inb_count" ]; then
        echo -e "${RED}[!] Invalid selection.${NC}"; sleep 2; return
    fi

    local tpl_idx=$((inb_sel - 1))
    local tpl_proto=$(jq -r ".[$tpl_idx].protocol // \"vless\"" "$INB_FILE")
    local tpl_settings=$(jq -c ".[$tpl_idx].settings | if type==\"string\" then . else tojson end" "$INB_FILE")
    local tpl_stream=$(jq -c ".[$tpl_idx].streamSettings | if type==\"string\" then . else tojson end" "$INB_FILE")
    local tpl_sniff=$(jq -c ".[$tpl_idx].sniffing | if type==\"string\" then . elif type==\"object\" then tojson else \"{}\" end" "$INB_FILE")

    # --- existing ports (to avoid collisions) ---
    local used_ports=" $(jq -r '.[].port' "$INB_FILE" | tr '\n' ' ' ) "

    echo -e "\n${YELLOW}[~] Reading Xray configuration from panel...${NC}"
    local XRAY_FILE="$BASE_DIR/xui_xray_template.json"
    local xray_resp=$(xui_api POST "/panel/xray/")
    local xray_test_url=$(echo "$xray_resp" | jq -r '.obj.outboundTestUrl // empty' 2>/dev/null)
    [ -z "$xray_test_url" ] && xray_test_url="https://www.google.com/generate_204"

    echo "$xray_resp" | jq -c '.obj.xraySetting | if type=="string" then (fromjson? // {}) else . end' > "$XRAY_FILE" 2>/dev/null
    if ! jq -e 'type == "object" and length > 0' "$XRAY_FILE" >/dev/null 2>&1; then
        echo -e "${RED}[!] Could not read the Xray configuration (outbounds/routing) from the panel.${NC}"
        echo -e "${YELLOW}    Nothing was changed. Response: $(echo "$xray_resp" | head -c 160)${NC}"
        read -p "$(echo -e ${WHITE}"Press [Enter] to return..."${NC})"
        return
    fi

    echo -e "${YELLOW}[~] Preparing Outbounds & Routing rules in memory...${NC}"
    local NODES_OUT="$BASE_DIR/xui_new_inbounds.json"
    echo "[]" > "$NODES_OUT"
    local prepared=0

    for idx in "${selected_nodes[@]}"; do
        IFS=':' read -r code name out_port <<< "${NODES[$idx]}"
        local emoji="${EMOJIS[$code]}"
        local safe_name=$(echo "$name" | tr -d ' ' | tr -cd 'a-zA-Z0-9-')
        local new_remark="$emoji $name"

        if jq -e --arg r "$new_remark" '.[]? | select(.remark == $r)' "$INB_FILE" >/dev/null 2>&1; then
            echo -e "  ⚠️  ${YELLOW}$emoji $name is already configured in panel. Skipping to prevent duplicate...${NC}"
            continue
        fi

        local rand_port in_tag out_tag
        out_tag="${code}-${safe_name}-OUT-${out_port}"
        while true; do
            rand_port=$(( RANDOM % 6000 + 3000 ))
            in_tag="inbound-${rand_port}"
            if [[ "$used_ports" != *" $rand_port "* ]] \
               && ! jq -e --arg t "$out_tag" '.outbounds[]? | select(.tag == $t)' "$XRAY_FILE" >/dev/null 2>&1 \
               && ! jq -e --arg t "$in_tag" '.routing.rules[]? | select(.inboundTag? // [] | index($t))' "$XRAY_FILE" >/dev/null 2>&1; then
                break
            fi
        done
        used_ports="${used_ports}${rand_port} "

        # socks outbound -> local Tor instance
        jq --arg t "$out_tag" --arg p "$out_port" \
           'if has("outbounds") and (.outbounds | type) == "array" then . else .outbounds = [] end
            | .outbounds += [{"tag": $t, "protocol": "socks", "settings": {"servers": [{"address": "127.0.0.1", "port": ($p|tonumber)}]}}]' \
           "$XRAY_FILE" > tmp.json && mv tmp.json "$XRAY_FILE"

        # routing rule: this inbound -> that socks outbound
        jq --arg intag "$in_tag" --arg outtag "$out_tag" \
           'if has("routing") and (.routing | type) == "object" then . else .routing = {"rules": []} end
            | if (.routing.rules | type) == "array" then . else .routing.rules = [] end
            | .routing.rules += [{"type": "field", "inboundTag": [$intag], "outboundTag": $outtag}]' \
           "$XRAY_FILE" > tmp.json && mv tmp.json "$XRAY_FILE"

        # inbound to create (3x-ui auto-tags it as inbound-<port>)
        jq --arg remark "$new_remark" --argjson port "$rand_port" \
           --arg proto "$tpl_proto" --arg settings "$tpl_settings" \
           --arg stream "$tpl_stream" --arg sniff "$tpl_sniff" \
           '. += [{up:0, down:0, total:0, remark:$remark, enable:true, expiryTime:0, listen:"",
                   port:$port, protocol:$proto, settings:$settings,
                   streamSettings:$stream, sniffing:$sniff}]' \
           "$NODES_OUT" > tmp_nodes.json && mv tmp_nodes.json "$NODES_OUT"

        echo -e "  ⚙️  $emoji $name | In:${MAGENTA}$rand_port${NC} ➔ Out:${MAGENTA}$out_port${NC} Prepared."
        prepared=$((prepared+1))
    done

    if [ "$prepared" -eq 0 ]; then
        echo -e "\n${YELLOW}[!] Nothing new to add (all selected nodes already exist in the panel).${NC}"
        read -p "$(echo -e ${WHITE}"Press [Enter] to return..."${NC})"
        return
    fi

    echo -e "\n🚀 ${MAGENTA}[ UPLOADING DIRECTLY TO 3X-UI VIA API ]${NC}"
    echo -e "${BLUE}────────────────────────────────────────────────────────────${NC}"

    # 1) save Xray template (outbounds + routing)
    echo -e "${YELLOW}[~] Saving Outbounds & Routing (Xray settings)...${NC}"
    local xray_json=$(jq -c '.' "$XRAY_FILE")
    local upd_resp=$(curl -s -k -b "$XUI_COOKIE" -c "$XUI_COOKIE" -X POST "$URL/panel/xray/update" \
        --max-time 30 -H "Accept: application/json" \
        --data-urlencode "xraySetting=$xray_json" \
        --data-urlencode "outboundTestUrl=$xray_test_url" | tr -d '\0')

    if echo "$upd_resp" | jq -e '.success == true' >/dev/null 2>&1; then
        echo -e " ✅ ${GREEN}Xray configuration saved.${NC}"
    else
        echo -e " ❌ ${RED}Failed to save Xray configuration: $(echo "$upd_resp" | jq -r '.msg // empty' 2>/dev/null)${NC}"
        read -p "$(echo -e ${WHITE}"Press [Enter] to return..."${NC})"
        return
    fi

    # 2) create inbounds
    echo -e "${YELLOW}[~] Creating inbounds...${NC}"
    local node_len=$(jq 'length' "$NODES_OUT")
    local ok_count=0
    local h
    for ((h=0; h<node_len; h++)); do
        local inb_data=$(jq -c ".[$h]" "$NODES_OUT")
        local inb_remark=$(echo "$inb_data" | jq -r '.remark')
        local inb_port=$(echo "$inb_data" | jq -r '.port')
        local add_resp=$(xui_api POST "/panel/api/inbounds/add" "$inb_data")

        if echo "$add_resp" | jq -e '.success == true' >/dev/null 2>&1; then
            echo -e " ✅ ${GREEN}$inb_remark -> inbound-${inb_port} created.${NC}"
            ok_count=$((ok_count+1))
        else
            echo -e " ❌ ${RED}$inb_remark failed: $(echo "$add_resp" | jq -r '.msg // empty' 2>/dev/null)${NC}"
        fi
    done

    # 3) restart xray to apply
    echo -e "${YELLOW}[~] Restarting Xray service...${NC}"
    local rs_resp=$(xui_api POST "/panel/server/restartXrayService")
    if echo "$rs_resp" | jq -e '.success == true' >/dev/null 2>&1; then
        echo -e " ✅ ${GREEN}Xray restarted.${NC}"
    else
        echo -e " ${YELLOW}⚠️  Restart the Xray service manually from the panel.${NC}"
    fi

    echo -e "${BLUE}────────────────────────────────────────────────────────────${NC}"
    echo -e "🎉 ${GREEN}Process finished! $ok_count node(s) injected into 3x-ui.${NC}"
    echo -e "💡 ${CYAN}Each new inbound is routed to its own Tor SOCKS port via Xray routing.${NC}"
    echo -e "${BLUE}────────────────────────────────────────────────────────────${NC}\n"

    read -p "$(echo -e ${WHITE}"Press [Enter] to continue..."${NC})"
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
    echo -e "  ${YELLOW}[9]${NC} ${WHITE}»${NC} Panel 3x-ui Integration"
    echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}"
    echo -e "  ${RED}[0]${NC} ${WHITE}»${NC} Exit Program"
    echo -e "${BLUE} ────────────────────────────────────────────────────────${NC}\n"
    
    read -p "$(echo -e ${MAGENTA}"Enter choice [0-9]: "${NC})" main_choice

    case $main_choice in
        1) install_engine ;;
        2|8) echo -e "${YELLOW}[!] This feature is currently locked for this tier.${NC}"; sleep 2 ;;
        3) uninstall_engine ;;
        4) add_single_node ;;
        5) bulk_add_nodes ;;
        6) view_active_nodes ;;
        7) edit_delete_nodes ;;
        9) xui_login ;;
        0) clear; exit 0 ;;
        *) ;;
    esac
done
