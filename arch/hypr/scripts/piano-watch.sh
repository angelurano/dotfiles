#!/usr/bin/env bash
set -euo pipefail

# Passive udev sound hotplug watcher for USB MIDI pianos/keyboards.
# Blocks inside kernel udevadm monitor (0% CPU idle) and wakes only on USB MIDI events.

CTL="$HOME/.config/hypr/scripts/piano-ctl.sh"
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/piano-watch.lock"
DEVICE_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/piano/device.conf"

# Optional user override: PIANO_USB_VID / PIANO_USB_PID
[[ -f "$DEVICE_CONF" ]] && source "$DEVICE_CONF"

exec 9>"$LOCK_FILE"
flock -n 9 || exit 0

trap 'exit 0' INT TERM

tracked_dev=""

matches_usb_filter() {
    local card_num="$1"
    local props vid pid
    [[ -n "${PIANO_USB_VID:-}" || -n "${PIANO_USB_PID:-}" ]] || return 0
    props="$(udevadm info -q property "/dev/snd/controlC${card_num}" 2>/dev/null || true)"
    vid="$(printf '%s\n' "$props" | awk -F= '$1=="ID_USB_VENDOR_ID"{print $2; exit}')"
    pid="$(printf '%s\n' "$props" | awk -F= '$1=="ID_USB_MODEL_ID"{print $2; exit}')"
    [[ -z "${PIANO_USB_VID:-}" || "$vid" == "$PIANO_USB_VID" ]] || return 1
    [[ -z "${PIANO_USB_PID:-}" || "$pid" == "$PIANO_USB_PID" ]] || return 1
    return 0
}

card_num_from_midi() {
    local base="${1##*/}"
    base="${base#midiC}"
    printf '%s\n' "${base%%D*}"
}

detect_initial_device() {
    local dev card_num sys_dev
    for dev in /dev/snd/midiC*; do
        [[ -e "$dev" ]] || continue
        card_num="$(card_num_from_midi "$dev")"
        [[ "$card_num" =~ ^[0-9]+$ ]] || continue
        sys_dev="$(readlink -f "/sys/class/sound/card${card_num}/device" 2>/dev/null || true)"
        [[ "$sys_dev" == *"/usb"* ]] || continue
        if matches_usb_filter "$card_num"; then
            tracked_dev="$dev"
            return 0
        fi
    done
}

handle_event() {
    local action="$1" subsystem="$2" devname="$3" devpath="$4"
    local card_num

    [[ "$subsystem" == "sound" ]] || return 0
    [[ "$devname" == /dev/snd/midiC* ]] || return 0

    if [[ "$action" == "add" ]]; then
        [[ "$devpath" == *"/usb"* ]] || return 0
        card_num="$(card_num_from_midi "$devname")"
        [[ "$card_num" =~ ^[0-9]+$ ]] || return 0
        if matches_usb_filter "$card_num"; then
            tracked_dev="$devname"
            "$CTL" hotplug-add 9>&-
        fi
    elif [[ "$action" == "remove" ]]; then
        if [[ -n "$tracked_dev" && "$devname" == "$tracked_dev" ]]; then
            tracked_dev=""
            "$CTL" hotplug-remove 9>&-
        fi
    fi
}

detect_initial_device

action=""
subsystem=""
devname=""
devpath=""

while IFS= read -r line; do
    if [[ -z "$line" ]]; then
        if [[ -n "$action" ]]; then
            handle_event "$action" "$subsystem" "$devname" "$devpath"
        fi
        action=""
        subsystem=""
        devname=""
        devpath=""
        continue
    fi

    case "$line" in
        ACTION=*)    action="${line#ACTION=}" ;;
        SUBSYSTEM=*) subsystem="${line#SUBSYSTEM=}" ;;
        DEVNAME=*)   devname="${line#DEVNAME=}" ;;
        DEVPATH=*)   devpath="${line#DEVPATH=}" ;;
    esac
done < <(udevadm monitor --udev --subsystem-match=sound --property 9>&- 2>/dev/null)
