#!/usr/bin/env bash
set -euo pipefail

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/theme"
CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
MODE_FILE="$STATE_DIR/mode"

mkdir -p "$STATE_DIR"

get_mode() {
    if [[ -f "$MODE_FILE" ]]; then
        local m
        m="$(<"$MODE_FILE")"
        [[ "$m" == "day" ]] && { printf "day"; return; }
    fi
    # Default to Night mode
    printf "night"
}

apply_links() {
    local mode="$1"
    printf "%s" "$mode" >| "$MODE_FILE"

    if [[ -d "$CFG_DIR/waybar" ]]; then
        ln -sfn "tokens-${mode}.css" "$CFG_DIR/waybar/tokens.css"
        ln -sfn "icons-${mode}" "$CFG_DIR/waybar/icons"
    fi
    if [[ -d "$CFG_DIR/rofi" && ! -L "$CFG_DIR/rofi" ]]; then
        ln -sfn "tokens-${mode}.rasi" "$CFG_DIR/rofi/tokens.rasi"
        ln -sfn "pointer-${mode}.png" "$CFG_DIR/rofi/pointer.png"
        ln -sfn "vbar-${mode}.png" "$CFG_DIR/rofi/vbar.png"
        ln -sfn "sel-border-${mode}.png" "$CFG_DIR/rofi/sel-border.png"
    fi
    if [[ -d "$CFG_DIR/gtk-3.0" ]]; then
        ln -sfn "tokens-${mode}.css" "$CFG_DIR/gtk-3.0/tokens.css"
    fi
    if [[ -d "$CFG_DIR/gtk-4.0" ]]; then
        ln -sfn "tokens-${mode}.css" "$CFG_DIR/gtk-4.0/tokens.css"
    fi
    if [[ -d "$CFG_DIR/wob" ]]; then
        ln -sfn "wob-${mode}.ini" "$CFG_DIR/wob/wob.ini"
    fi
    # Active wallpaper & hyprlock token symlinks stored strictly in XDG_STATE_HOME to keep Git clean
    local wp_src="$CFG_DIR/hypr/wallpaper-${mode}.png"
    if [[ -f "$wp_src" ]]; then
        ln -sfn "$wp_src" "$STATE_DIR/wallpaper"
    fi
    local lock_src="$CFG_DIR/hypr/hyprlock-${mode}.conf"
    if [[ -f "$lock_src" ]]; then
        ln -sfn "$lock_src" "$STATE_DIR/hyprlock-tokens.conf"
    fi
}

apply_wallpaper() {
    local mode="$1"
    local wp="$CFG_DIR/hypr/wallpaper-${mode}.png"
    [[ -f "$wp" ]] || return 0

    # Single global IPC command for Hyprpaper
    if hyprctl hyprpaper listactive >/dev/null 2>&1; then
        hyprctl hyprpaper wallpaper ",$wp,cover" >/dev/null 2>&1 || true
    fi
}

apply_system_theme() {
    local mode="$1"
    if command -v gsettings >/dev/null 2>&1; then
        if [[ "$mode" == "night" ]]; then
            gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' >/dev/null 2>&1 || true
            gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita-dark' >/dev/null 2>&1 || true
        else
            gsettings set org.gnome.desktop.interface color-scheme 'prefer-light' >/dev/null 2>&1 || true
            gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita' >/dev/null 2>&1 || true
        fi
    fi
}

apply_runtime() {
    local mode="$1"
    apply_links "$mode"
    apply_wallpaper "$mode"
    apply_system_theme "$mode"

    if command -v makoctl >/dev/null 2>&1 && pgrep -x mako >/dev/null 2>&1; then
        if [[ "$mode" == "night" ]]; then
            makoctl mode -s default >/dev/null 2>&1 || true
        else
            makoctl mode -s day >/dev/null 2>&1 || true
        fi
    fi

    if command -v hyprctl >/dev/null 2>&1 && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
        hyprctl reload >/dev/null 2>&1 || true
    fi

    if pgrep -x waybar >/dev/null 2>&1; then
        pkill -RTMIN+8 -x waybar 2>/dev/null || true
        pkill -SIGUSR2 -x waybar 2>/dev/null || true
    fi

    if pgrep -x wob >/dev/null 2>&1; then
        pkill -x wob 2>/dev/null || true
        "$CFG_DIR/hypr/scripts/yorha-osd.sh" ensure >/dev/null 2>&1 || true
    fi
}

case "${1:-status}" in
    status)
        mode="$(get_mode)"
        if [[ "$mode" == "night" ]]; then
            printf '{"text":"NIGHT","tooltip":"Mode: NIGHT · Bunker Charcoal (#242220)\\nClick to switch to DAY mode","class":"night"}\n'
        else
            printf '{"text":"DAY","tooltip":"Mode: DAY · Parchment &amp; Olive (#d1cdb7)\\nClick to switch to NIGHT mode","class":"day"}\n'
        fi
        ;;
    init)
        mode="$(get_mode)"
        # Idempotent state synchronization on startup without redundant Hyprland/Waybar reloads
        apply_links "$mode"
        apply_system_theme "$mode"
        if command -v makoctl >/dev/null 2>&1 && pgrep -x mako >/dev/null 2>&1; then
            if [[ "$mode" == "night" ]]; then
                makoctl mode -s default >/dev/null 2>&1 || true
            else
                makoctl mode -s day >/dev/null 2>&1 || true
            fi
        fi
        ;;
    set)
        target="${2:-night}"
        [[ "$target" == "day" ]] || target="night"
        apply_runtime "$target"
        ;;
    toggle)
        current="$(get_mode)"
        if [[ "$current" == "day" ]]; then
            next="night"
            label="NIGHT · Bunker Charcoal"
        else
            next="day"
            label="DAY · Parchment & Olive"
        fi
        apply_runtime "$next"
        command -v notify-send >/dev/null 2>&1 && \
            notify-send -a "System" "Display Mode Updated" "Active profile: ${label}" || true
        ;;
esac
