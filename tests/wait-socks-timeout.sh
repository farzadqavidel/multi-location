#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=/dev/null
source "$ROOT/bash.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# Simulate a network probe that consumes the timeout it is given.
probe_through() {
    printf '%s\n' "$PROBE_TIMEOUT" >> "$TMP/limits"
    sleep "$PROBE_TIMEOUT"
    return 1
}
start=$SECONDS
if PROBE_TIMEOUT=20 wait_socks 9104 3; then
    echo 'Expected timeout failure' >&2; exit 1
fi
elapsed=$((SECONDS-start))
[ "$elapsed" -ge 2 ] && [ "$elapsed" -le 5 ] || { echo "Bad elapsed time: $elapsed" >&2; exit 1; }
[ "$(cat "$TMP/limits")" = 3 ] || { echo 'Probe exceeded deadline' >&2; exit 1; }
probe_through() { return 0; }
wait_socks 9104 3
if wait_socks 9104 0; then echo 'Zero timeout accepted' >&2; exit 1; fi
echo 'Tor connection wait uses a bounded wall-clock deadline: PASS'
