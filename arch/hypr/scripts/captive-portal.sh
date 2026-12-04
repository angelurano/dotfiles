#!/usr/bin/env bash
set -euo pipefail

BROWSER_BIN="${BROWSER:-brave}"
PORTAL_PROBE="http://detectportal.firefox.com/canonical.html"
FALLBACK_URL="http://neverssl.com"

notify_portal() {
    command -v notify-send >/dev/null 2>&1 && notify-send -a "Network" "$1" "${2:-}" || true
}

iface="$(ip -4 route show default | awk 'NR==1 { for (i=1; i<=NF; i++) if ($i=="dev") { print $(i+1); exit } }')"
gateway="$(ip -4 route show default | awk 'NR==1 { for (i=1; i<=NF; i++) if ($i=="via") { print $(i+1); exit } }')"

if [[ -z "$iface" ]]; then
    notify_portal "Wi-Fi Portal" "No active IPv4 default route found."
    exit 0
fi

# Probe plain HTTP directly over the Wi-Fi interface to bypass Tailscale routing
probe_out="$(curl -sS -D - --max-time 4 --interface "$iface" "$PORTAL_PROBE" 2>/dev/null || true)"
location="$(printf '%s\n' "$probe_out" | awk -F': ' 'BEGIN{IGNORECASE=1} /^Location:/ { gsub(/\r/, "", $2); print $2; exit }')"
body="$(printf '%s\n' "$probe_out" | sed '1,/^\r*$/d' | tr -d '\r\n')"

if [[ -n "$location" ]]; then
    notify_portal "Wi-Fi Portal" "Opening captive login page..."
    nohup "$BROWSER_BIN" "$location" >/dev/null 2>&1 &
    exit 0
fi

if [[ "$body" == "success" ]]; then
    notify_portal "Wi-Fi Portal" "Internet connection is already open (no captive portal detected)."
    exit 0
fi

if [[ -n "$probe_out" ]]; then
    notify_portal "Wi-Fi Portal" "Opening captive portal page..."
    nohup "$BROWSER_BIN" "$FALLBACK_URL" >/dev/null 2>&1 &
    exit 0
fi

# DNS likely failed before authentication (e.g. Tailscale MagicDNS); try router IP directly
target="${gateway:+http://$gateway}"
[[ -z "$target" ]] && target="$FALLBACK_URL"

if command -v tailscale >/dev/null 2>&1 && tailscale status >/dev/null 2>&1; then
    notify_portal "Wi-Fi Portal" "Opening ${target}. If it won't load, pause Tailscale (tailscale down) while logging in."
else
    notify_portal "Wi-Fi Portal" "Opening ${target}..."
fi

nohup "$BROWSER_BIN" "$target" >/dev/null 2>&1 &
