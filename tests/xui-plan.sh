#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
plan=$(xui_build_plan US 'United States' 9082 32001 /cert.pem /key.pem example.org)
jq -e '.inbound.remark == "🇺🇸 United States" and .inbound.settings.clients == [] and .inbound.protocol == "vless" and .inbound.streamSettings.security == "tls" and .inbound.streamSettings.tlsSettings.certificates[0].certificateFile == "/cert.pem" and .outbound.settings.servers[0].address == "127.0.0.1" and .outbound.settings.servers[0].port == 9082 and .rule.outboundTag == .outbound.tag and .rule.inboundTag[0] == .inbound.tag' <<< "$plan" > /dev/null
if xui_build_plan XX Unknown 9082 32001 /cert /key example.org >/dev/null; then exit 1; fi
if xui_build_plan US USA 9082 9082 /cert /key example.org >/dev/null; then exit 1; fi
if xui_build_plan US USA 9082 70000 /cert /key example.org >/dev/null; then exit 1; fi
if xui_build_plan US USA 9082 32001 '' /key example.org >/dev/null; then exit 1; fi
echo '3x-ui plan tests PASS'
config='{"outbounds":[{"tag":"direct","protocol":"freedom"},{"tag":"blocked","protocol":"blackhole"}],"routing":{"domainStrategy":"AsIs","rules":[{"type":"field","ip":["geoip:private"],"outboundTag":"blocked"}]}}'
merged=$(xui_plan_merge "$config" "$plan")
jq -e '.outbounds | map(.tag) == ["direct","blocked","node-app-US"]' <<< "$merged" > /dev/null
jq -e '.routing.rules[0].outboundTag == "blocked" and .routing.rules[1].outboundTag == "node-app-US"' <<< "$merged" > /dev/null
if xui_plan_merge "$merged" "$plan" >/dev/null 2>&1; then echo 'collision should fail' >&2; exit 1; fi
catchall=$(jq '.routing.rules += [{"type":"field","outboundTag":"direct"}]' <<< "$config")
if xui_plan_merge "$catchall" "$plan" >/dev/null 2>&1; then echo 'catch-all should fail' >&2; exit 1; fi
networkall=$(jq '.routing.rules += [{"type":"field","network":"tcp,udp","outboundTag":"direct"}]' <<< "$config")
if xui_plan_merge "$networkall" "$plan" >/dev/null 2>&1; then echo 'network catch-all should fail' >&2; exit 1; fi
old='{"latency":[100,110,120],"throughput":[1000,1100,1200]}'
fast='{"latency":[95,100,105],"throughput":[1500,1600,1700]}'
slow='{"latency":[100,110,120],"throughput":[1100,1150,1200]}'
optimizer_is_better "$old" "$fast" >/dev/null
if optimizer_is_better "$old" "$slow" >/dev/null; then echo 'insignificant gain should fail' >&2; exit 1; fi
if optimizer_is_better "$old" '{"latency":[1],"throughput":[1]}' >/dev/null; then echo 'insufficient samples should fail' >&2; exit 1; fi
echo 'Merge safety and optimizer decision tests PASS'
