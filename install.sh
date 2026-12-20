#!/usr/bin/env bash
# Tor Automate Engine — installer (V5.0)
# REPO=<raw-url-base> bash install.sh   # baraye fork-e khodetan

CYAN='\033[1;36m'; GREEN='\033[1;32m'; RED='\033[1;31m'; NC='\033[0m'
REPO="${REPO:-https://raw.githubusercontent.com/petrovveaceslav43-pixel/tor-automate/main}"

print_status() { echo -e "${CYAN}[*]${NC} $1"; }

clear
echo -e "${CYAN}========================================="
echo -e "   Tor Automate Engine V5.0 Installer    "
echo -e "=========================================${NC}"

if [ "$(id -u)" -ne 0 ]; then
    echo -e "${RED}[!] Run as root: sudo bash install.sh${NC}"
    exit 1
fi

print_status "Updating system packages..."
apt-get update -y > /dev/null 2>&1

# jq + tor-geoipdb lazeman-e V5.0 hastand:
#   jq        : parse kardan-e Onionoo / stopforumspam
#   tor-geoipdb: bedoone an, ExitNodes {cc} nadide gerefte mishavad
print_status "Installing dependencies (tor, tor-geoipdb, jq, socat, curl)..."
apt-get install -y tor tor-geoipdb jq socat curl > /dev/null 2>&1

print_status "Downloading Tor Automate Engine..."
if curl -fsSL "$REPO/tor-automate.sh" -o /usr/local/bin/tor-automate; then
    chmod +x /usr/local/bin/tor-automate
    echo -e "${GREEN}[+] Installation Complete!${NC}"
else
    echo -e "${RED}[!] Download failed. Please check your internet connection.${NC}"
    exit 1
fi

echo -e "\n${CYAN}[*] Launching program...${NC}\n"
sleep 1
/usr/local/bin/tor-automate
