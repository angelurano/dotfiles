#!/usr/bin/env bash
set -euo pipefail

# On-demand controller for any USB MIDI piano/keyboard on Arch + Hyprland + PipeWire.
# Isolates MIDI synth modes (FluidSynth / Dexed) from optional USB speaker/input modes
# so active outputs (Bluetooth headphones, internal speakers, HDMI) are never hijacked.

CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/piano"
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}"

SESSION_FILE="$STATE_DIR/session.json"
CONFIG_FILE="$STATE_DIR/config.json"
DEVICE_CONF="$CFG_DIR/piano/device.conf"
LOCK_FILE="$RUNTIME_DIR/piano-ctl.lock"
FLUID_FIFO="$RUNTIME_DIR/midi-piano.fifo"

ICON_DIR="$CFG_DIR/waybar/icons"
ROFI_THEME="$CFG_DIR/rofi/yorha-display.rasi"
DEXED_SETTINGS="$CFG_DIR/Dexed.settings"

SERVICE_NAME="midi-piano.service"
DEXED_SERVICE="midi-dexed.service"
SF2_FILE="/usr/share/soundfonts/FluidR3_GM.sf2"

# Optional user override: PIANO_USB_VID / PIANO_USB_PID
[[ -f "$DEVICE_CONF" ]] && source "$DEVICE_CONF"

# Curated General MIDI presets in FluidR3_GM.sf2 (id:label)
PRESETS=(
    "0:Grand Piano"
    "1:Bright Grand"
    "2:Electric Grand"
    "4:Rhodes EP"
    "5:DX7 Chorused EP"
    "6:Harpsichord"
    "16:Drawbar Organ"
    "19:Church Organ"
    "24:Nylon Guitar"
    "48:Strings"
)

preset_name() {
    local target="$1"
    local entry id name
    for entry in "${PRESETS[@]}"; do
        id="${entry%%:*}"
        name="${entry#*:}"
        if [[ "$id" == "$target" ]]; then
            printf '%s\n' "$name"
            return 0
        fi
    done
    printf 'Preset #%s\n' "$target"
}

mode_label() {
    case "$1" in
        piano)   printf 'Acoustic Piano\n' ;;
        dexed)   printf 'Dexed (DX7 FM)\n' ;;
        speaker) printf 'USB Speaker\n' ;;
        record)  printf 'USB Audio Input\n' ;;
        off|*)   printf 'Native Keyboard Only\n' ;;
    esac
}

mode_chip() {
    case "$1" in
        piano)   printf 'PIANO\n' ;;
        dexed)   printf 'DEXED\n' ;;
        speaker) printf 'USB\n' ;;
        record)  printf 'REC\n' ;;
        off|*)   printf 'OFF\n' ;;
    esac
}

write_json_atomic() {
    local path="$1"
    local content="$2"
    local tmp
    mkdir -p "$(dirname "$path")"
    tmp="$(mktemp "${path}.XXXXXX")"
    printf '%s\n' "$content" > "$tmp"
    mv -f "$tmp" "$path"
}

ensure_state() {
    mkdir -p "$STATE_DIR"
    if [[ ! -f "$CONFIG_FILE" ]] || ! jq -e 'type == "object"' "$CONFIG_FILE" >/dev/null 2>&1; then
        write_json_atomic "$CONFIG_FILE" '{"default_mode":"piano","program":0}'
    fi
    if [[ ! -f "$SESSION_FILE" ]] || ! jq -e 'type == "object"' "$SESSION_FILE" >/dev/null 2>&1; then
        write_json_atomic "$SESSION_FILE" \
            '{"mode":"off","prev_sink":"","prev_source":"","piano_sink":"","piano_source":""}'
    fi
}

config_get() {
    local key="$1"
    local fallback="$2"
    jq -r --arg k "$key" --arg d "$fallback" '.[$k] // $d' "$CONFIG_FILE" 2>/dev/null || printf '%s\n' "$fallback"
}

config_set() {
    local default_mode="$1"
    local program="$2"
    local updated
    updated="$(jq -nc --arg dm "$default_mode" --argjson p "$program" '{default_mode: $dm, program: $p}')"
    write_json_atomic "$CONFIG_FILE" "$updated"
}

session_get() {
    local key="$1"
    local fallback="${2:-}"
    jq -r --arg k "$key" --arg d "$fallback" '.[$k] // $d' "$SESSION_FILE" 2>/dev/null || printf '%s\n' "$fallback"
}

session_set() {
    local mode="$1"
    local prev_sink="$2"
    local prev_source="$3"
    local piano_sink="${4:-}"
    local piano_source="${5:-}"
    local updated
    updated="$(jq -nc \
        --arg m "$mode" --arg sk "$prev_sink" --arg sr "$prev_source" \
        --arg psk "$piano_sink" --arg psr "$piano_source" \
        '{mode: $m, prev_sink: $sk, prev_source: $sr, piano_sink: $psk, piano_source: $psr}')"
    write_json_atomic "$SESSION_FILE" "$updated"
}

notify() {
    local summary="$1"
    local body="$2"
    notify-send -a "MIDI Piano" -i "$ICON_DIR/piano.svg" "$summary" "$body" >/dev/null 2>&1 || true
}

require_cmd() {
    local cmd="$1"
    local hint="$2"
    if ! command -v "$cmd" >/dev/null 2>&1; then
        notify "Missing Dependency" "$hint"
        return 1
    fi
}

refresh_waybar() {
    pkill -SIGRTMIN+10 -x waybar >/dev/null 2>&1 || true
}

rofi_menu() {
    local prompt="$1"
    local title="$2"
    local subtitle="$3"
    local hint="$4"
    local mesg="$5"
    local lines="$6"
    rofi -dmenu -i -no-custom -no-show-icons \
        -p "$prompt" \
        -mesg "$mesg" \
        -theme "$ROFI_THEME" \
        -theme-str "
            textbox-section-title { content: \"${title}\"; }
            textbox-section-sub { content: \"—  ${subtitle}\"; }
            textbox-hint { content: \"${hint}\"; }
            listview { lines: ${lines}; }
        "
}

# --- Generic USB MIDI Device Detection ---------------------------------------

detect_midi_card() {
    local dev base card_num sys_dev props vid pid
    for dev in /dev/snd/midiC*; do
        [[ -e "$dev" ]] || continue
        base="${dev##*/}"
        card_num="${base#midiC}"
        card_num="${card_num%%D*}"
        [[ "$card_num" =~ ^[0-9]+$ ]] || continue
        sys_dev="$(readlink -f "/sys/class/sound/card${card_num}/device" 2>/dev/null || true)"
        [[ "$sys_dev" == *"/usb"* ]] || continue
        if [[ -n "${PIANO_USB_VID:-}" || -n "${PIANO_USB_PID:-}" ]]; then
            props="$(udevadm info -q property "/dev/snd/controlC${card_num}" 2>/dev/null || true)"
            vid="$(printf '%s\n' "$props" | awk -F= '$1=="ID_USB_VENDOR_ID"{print $2; exit}')"
            pid="$(printf '%s\n' "$props" | awk -F= '$1=="ID_USB_MODEL_ID"{print $2; exit}')"
            [[ -z "${PIANO_USB_VID:-}" || "$vid" == "$PIANO_USB_VID" ]] || continue
            [[ -z "${PIANO_USB_PID:-}" || "$pid" == "$PIANO_USB_PID" ]] || continue
        fi
        printf '%s\n' "$card_num"
        return 0
    done
    return 1
}

get_card_id() {
    local card_num="$1"
    [[ -n "$card_num" && -r "/sys/class/sound/card${card_num}/id" ]] || return 0
    tr -d '\n' < "/sys/class/sound/card${card_num}/id"
}

get_device_label() {
    local card_num="$1"
    local desc="" card_id=""
    if [[ -n "$card_num" ]]; then
        desc="$(pactl --format=json list cards 2>/dev/null \
            | jq -r --arg c "$card_num" '.[] | select(.properties["alsa.card"] == $c) | .properties["device.description"] // empty' \
            | head -n1 || true)"
        card_id="$(get_card_id "$card_num")"
    fi
    if [[ -n "$desc" ]]; then
        printf '%s\n' "$desc"
    elif [[ -n "$card_id" ]]; then
        printf '%s\n' "$card_id"
    else
        printf 'USB MIDI Piano\n'
    fi
}

get_midi_capture_port() {
    local card_num="$1"
    local card_id port=""
    card_id="$(get_card_id "$card_num")"
    if [[ -n "$card_id" ]]; then
        port="$(pw-link -o 2>/dev/null | grep -F "Midi-Bridge:${card_id}:" | head -n1 || true)"
    fi
    if [[ -z "$port" ]]; then
        port="$(pw-link -o 2>/dev/null | grep '^Midi-Bridge:' | grep -v 'Midi Through' | head -n1 || true)"
    fi
    printf '%s\n' "$port"
}

get_midi_alsa_name() {
    local card_num="$1"
    local port card_id sub
    port="$(get_midi_capture_port "$card_num")"
    if [[ "$port" == Midi-Bridge:* ]]; then
        sub="${port#Midi-Bridge:}"
        sub="${sub% (capture)}"
        # Convert "CardName: MIDI 1" -> "CardName MIDI 1" (ALSA sequencer client/port name)
        printf '%s\n' "${sub/: / }"
        return 0
    fi
    card_id="$(get_card_id "$card_num")"
    [[ -n "$card_id" ]] && printf '%s MIDI 1\n' "$card_id"
}

# --- PipeWire / PulseAudio Routing Helpers -----------------------------------

get_piano_card() {
    local card_num="$1"
    [[ -n "$card_num" ]] || return 0
    pactl --format=json list cards 2>/dev/null \
        | jq -r --arg c "$card_num" '.[] | select(.properties["alsa.card"] == $c) | .name' \
        | head -n1
}

set_piano_profile() {
    local card_num="$1"
    local profile="$2"
    local card
    card="$(get_piano_card "$card_num")"
    [[ -n "$card" ]] || return 0
    pactl set-card-profile "$card" "$profile" >/dev/null 2>&1 || true
}

get_piano_node() {
    local kind="$1" # sink | source
    local card_num="$2"
    [[ -n "$card_num" ]] || return 0
    pactl --format=json list "${kind}s" 2>/dev/null \
        | jq -r --arg c "$card_num" \
            '.[] | select(.properties["alsa.card"] == $c and (.name | endswith(".monitor") | not)) | .name' \
        | head -n1
}

wait_for_piano_node() {
    local kind="$1"
    local card_num="$2"
    local i node=""
    for ((i = 0; i < 15; i++)); do
        node="$(get_piano_node "$kind" "$card_num")"
        if [[ -n "$node" ]]; then
            printf '%s\n' "$node"
            return 0
        fi
        sleep 0.1
    done
    return 1
}

get_default_node() {
    local kind="$1" # sink | source
    pactl "get-default-${kind}" 2>/dev/null || true
}

get_sink_description() {
    local sink_name="$1"
    local desc=""
    if [[ -n "$sink_name" ]]; then
        desc="$(pactl --format=json list sinks 2>/dev/null \
            | jq -r --arg n "$sink_name" '.[] | select(.name == $n) | .description' \
            | head -n1 || true)"
    fi
    if [[ -n "$desc" && "$desc" != "null" ]]; then
        printf '%s\n' "$desc"
    elif [[ -n "$sink_name" ]]; then
        printf '%s\n' "$sink_name"
    else
        printf 'No output\n'
    fi
}

move_streams() {
    local kind="$1" # sink | source
    local target="$2"
    local stream_type move_cmd id
    [[ -n "$target" ]] || return 0
    if [[ "$kind" == "sink" ]]; then
        stream_type="sink-inputs"
        move_cmd="move-sink-input"
    else
        stream_type="source-outputs"
        move_cmd="move-source-output"
    fi
    while IFS= read -r id; do
        [[ -n "$id" ]] || continue
        pactl "$move_cmd" "$id" "$target" >/dev/null 2>&1 || true
    done < <(pactl --format=json list "$stream_type" 2>/dev/null | jq -r '.[].index' 2>/dev/null || true)
}

find_non_piano_node() {
    local kind="$1" # sink | source
    local exclude="$2"
    local prev="$3"
    local pref_prefix="bluez_output."
    [[ "$kind" == "source" ]] && pref_prefix="alsa_input."
    pactl --format=json list "${kind}s" 2>/dev/null \
        | jq -r --arg ex "$exclude" --arg prev "$prev" --arg pref "$pref_prefix" '
            ([ .[] | select(.name == $prev and .name != $ex and (.name | endswith(".monitor") | not)) | .name ] +
             [ .[] | select(.name != $ex and (.name | endswith(".monitor") | not) and (.name | startswith($pref))) | .name ] +
             [ .[] | select(.name != $ex and (.name | endswith(".monitor") | not)) | .name ]) | .[0] // empty
        '
}

is_piano_node() {
    local kind="$1"
    local cur="$2"
    local card_num="$3"
    local live_node saved_node
    [[ -n "$cur" ]] || return 1
    live_node="$(get_piano_node "$kind" "$card_num")"
    saved_node="$(session_get "piano_${kind}" "")"
    [[ ( -n "$live_node" && "$cur" == "$live_node" ) || ( -n "$saved_node" && "$cur" == "$saved_node" ) ]]
}

# Only changes default sink/source if currently pointing at the piano USB audio node.
# Internal PCI audio uses wpctl clear-default instead of pactl set-default-* so
# WirePlumber never pins internal audio above Bluetooth headphones in default-nodes.
ensure_non_piano_default() {
    local kind="$1" # sink | source
    local card_num="$2"
    local cur prev target pci_glob
    cur="$(get_default_node "$kind")"
    is_piano_node "$kind" "$cur" "$card_num" || return 0

    prev="$(session_get "prev_${kind}" "")"
    target="$(find_non_piano_node "$kind" "$cur" "$prev")"
    pci_glob="alsa_output.pci-*.analog-stereo"
    [[ "$kind" == "source" ]] && pci_glob="alsa_input.pci-*.analog-stereo"

    if [[ -n "$prev" && "$target" == "$prev" && "$prev" != $pci_glob ]]; then
        pactl "set-default-${kind}" "$prev" >/dev/null 2>&1 || true
    else
        wpctl clear-default >/dev/null 2>&1 || true
        target="$(get_default_node "$kind")"
        if [[ -z "$target" ]] || is_piano_node "$kind" "$target" "$card_num"; then
            target="$(find_non_piano_node "$kind" "$cur" "$prev")"
            [[ -n "$target" ]] && pactl "set-default-${kind}" "$target" >/dev/null 2>&1 || true
        fi
    fi
    move_streams "$kind" "$target"
}

# --- Synth Lifecycle ---------------------------------------------------------

fluidsynth_running() {
    systemctl --user is-active --quiet "$SERVICE_NAME" 2>/dev/null
}

dexed_running() {
    pgrep -u "$USER" -x Dexed >/dev/null 2>&1
}

stop_unit() {
    local unit="$1"
    if systemctl --user is-active --quiet "$unit" 2>/dev/null; then
        systemctl --user stop "$unit" >/dev/null 2>&1 || true
    fi
    systemctl --user reset-failed "$unit" >/dev/null 2>&1 || true
}

stop_fluidsynth() {
    stop_unit "$SERVICE_NAME"
    rm -f "$FLUID_FIFO"
}

stop_dexed() {
    local i
    stop_unit "$DEXED_SERVICE"
    if ! dexed_running; then
        return 0
    fi
    pkill -TERM -u "$USER" -x Dexed >/dev/null 2>&1 || true
    for ((i = 0; i < 15; i++)); do
        dexed_running || return 0
        sleep 0.15
    done
    pkill -KILL -u "$USER" -x Dexed >/dev/null 2>&1 || true
}

stop_all_synths() {
    stop_fluidsynth
    stop_dexed
}

apply_fluidsynth_program() {
    local prog="$1"
    local i
    for ((i = 0; i < 20; i++)); do
        if [[ -p "$FLUID_FIFO" ]] && fluidsynth_running; then
            if timeout 1 sh -c 'printf "prog 0 %d\n" "$1" > "$2"' _ "$prog" "$FLUID_FIFO" 2>/dev/null; then
                return 0
            fi
        fi
        sleep 0.1
    done
    return 0
}

start_fluidsynth() {
    local prog="$1"
    require_cmd fluidsynth "Install fluidsynth and soundfont-fluid." || return 1
    if [[ ! -f "$SF2_FILE" ]]; then
        notify "Missing SoundFont" "File not found: $SF2_FILE"
        return 1
    fi
    if ! fluidsynth_running || [[ ! -p "$FLUID_FIFO" ]]; then
        stop_fluidsynth
        mkfifo -m 600 "$FLUID_FIFO"
        systemd-run --user --unit="$SERVICE_NAME" \
            --description="USB MIDI Piano (FluidSynth)" \
            -E PIPEWIRE_LATENCY=256/48000 \
            /bin/sh -c 'exec 3<>"$1"; exec fluidsynth -a pipewire -m alsa_seq -r 48000 -g 1.2 -o synth.polyphony=64 -o midi.realtime-prio=0 -o midi.autoconnect=1 "$2" <&3' \
            _ "$FLUID_FIFO" "$SF2_FILE" </dev/null >/dev/null 2>&1
    fi
    apply_fluidsynth_program "$prog"
}

ensure_dexed_settings() {
    local midi_name="$1"
    python3 - "$DEXED_SETTINGS" "$midi_name" <<'PY'
import os, sys, xml.etree.ElementTree as ET

path, midi_name = sys.argv[1], sys.argv[2]
os.makedirs(os.path.dirname(path), exist_ok=True)

def build_setup():
    setup = ET.Element("DEVICESETUP", {
        "deviceType": "ALSA",
        "audioOutputDeviceName": "default",
        "audioDeviceRate": "48000",
        "audioDeviceBufferSize": "256",
        "audioDeviceInChans": "0",
        "audioDeviceOutChans": "11",
    })
    if midi_name:
        ET.SubElement(setup, "MIDIINPUT", {"name": midi_name})
    return setup

if not os.path.exists(path):
    root = ET.Element("PROPERTIES")
    val = ET.SubElement(root, "VALUE", {"name": "audioSetup"})
    val.append(build_setup())
    ET.ElementTree(root).write(path, encoding="UTF-8", xml_declaration=True)
    sys.exit(0)

try:
    tree = ET.parse(path)
    root = tree.getroot()
    node = next((el for el in root.findall("VALUE") if el.get("name") == "audioSetup"), None)
    changed = False
    if node is None:
        node = ET.SubElement(root, "VALUE", {"name": "audioSetup"})
        node.append(build_setup())
        changed = True
    elif len(node) == 0 and not node.get("val"):
        node.attrib.pop("val", None)
        node.append(build_setup())
        changed = True
    elif midi_name:
        setup = node.find("DEVICESETUP")
        if setup is not None:
            existing = {m.get("name") for m in setup.findall("MIDIINPUT")}
            if midi_name not in existing:
                ET.SubElement(setup, "MIDIINPUT", {"name": midi_name})
                changed = True
    if changed:
        tree.write(path, encoding="UTF-8", xml_declaration=True)
except Exception:
    pass
PY
}

link_dexed_midi_fallback() {
    local card_num="$1"
    local src_port dexed_in
    src_port="$(get_midi_capture_port "$card_num")"
    dexed_in="$(pw-link -i 2>/dev/null | grep -iE 'Dexed.*MIDI|Dexed.*in' | head -n1 || true)"
    if [[ -n "$src_port" && -n "$dexed_in" ]]; then
        pw-link "$src_port" "$dexed_in" >/dev/null 2>&1 || true
    fi
}

start_dexed() {
    local card_num="$1"
    local dexed_bin midi_name i
    dexed_bin="$(command -v Dexed || command -v dexed || true)"
    if [[ -z "$dexed_bin" ]]; then
        notify "Missing Dependency" "Install dexed-standalone to use DX7 FM mode."
        return 1
    fi
    midi_name="$(get_midi_alsa_name "$card_num")"
    ensure_dexed_settings "$midi_name"
    if ! dexed_running; then
        stop_unit "$DEXED_SERVICE"
        systemd-run --user --unit="$DEXED_SERVICE" \
            --description="USB MIDI Piano (Dexed)" \
            -E PIPEWIRE_LATENCY=256/48000 \
            "$dexed_bin" </dev/null >/dev/null 2>&1
        for ((i = 0; i < 20; i++)); do
            if dexed_running && pw-link -o 2>/dev/null | grep -q 'Dexed'; then
                break
            fi
            sleep 0.15
        done
        link_dexed_midi_fallback "$card_num"
    fi
}

# --- Mode Transitions --------------------------------------------------------

apply_mode_locked() {
    local requested="$1"
    local quiet="${2:-0}"
    local card_num="" dev_label prev_sink prev_source prog sink_desc piano_sink piano_src cur_sink cur_src

    ensure_state
    card_num="$(detect_midi_card || true)"
    dev_label="$(get_device_label "$card_num")"
    prev_sink="$(session_get prev_sink "")"
    prev_source="$(session_get prev_source "")"
    prog="$(config_get program 0)"

    if [[ -z "$card_num" && "$requested" != "off" ]]; then
        stop_all_synths
        ensure_non_piano_default sink ""
        ensure_non_piano_default source ""
        session_set "off" "" "" "" ""
        refresh_waybar
        [[ "$quiet" == "1" ]] || notify "MIDI Piano Not Connected" "Connect a USB MIDI keyboard first."
        return 0
    fi

    case "$requested" in
        piano)
            stop_dexed
            ensure_non_piano_default sink "$card_num"
            ensure_non_piano_default source "$card_num"
            set_piano_profile "$card_num" "off"
            start_fluidsynth "$prog" || return 1
            session_set "piano" "" "" "" ""
            refresh_waybar
            if [[ "$quiet" != "1" ]]; then
                sink_desc="$(get_sink_description "$(get_default_node sink)")"
                notify "Acoustic Piano" "$(preset_name "$prog") · Output: $sink_desc"
            fi
            ;;
        dexed)
            stop_fluidsynth
            ensure_non_piano_default sink "$card_num"
            ensure_non_piano_default source "$card_num"
            set_piano_profile "$card_num" "off"
            start_dexed "$card_num" || return 1
            session_set "dexed" "" "" "" ""
            refresh_waybar
            if [[ "$quiet" != "1" ]]; then
                sink_desc="$(get_sink_description "$(get_default_node sink)")"
                notify "Dexed (DX7 FM)" "Output: $sink_desc"
            fi
            ;;
        speaker)
            stop_all_synths
            ensure_non_piano_default source "$card_num"
            cur_sink="$(get_default_node sink)"
            if [[ -n "$cur_sink" ]] && ! is_piano_node sink "$cur_sink" "$card_num"; then
                prev_sink="$cur_sink"
            fi
            set_piano_profile "$card_num" "output:analog-stereo"
            piano_sink="$(wait_for_piano_node sink "$card_num" || true)"
            if [[ -z "$piano_sink" ]]; then
                set_piano_profile "$card_num" "off"
                notify "USB Speaker Unavailable" "$dev_label does not expose a USB audio output."
                return 1
            fi
            pactl set-default-sink "$piano_sink" >/dev/null 2>&1 || true
            move_streams sink "$piano_sink"
            session_set "speaker" "$prev_sink" "" "$piano_sink" ""
            refresh_waybar
            [[ "$quiet" == "1" ]] || notify "USB Speaker ($dev_label)" "System audio routed to piano speakers."
            ;;
        record)
            stop_all_synths
            ensure_non_piano_default sink "$card_num"
            cur_src="$(get_default_node source)"
            if [[ -n "$cur_src" ]] && ! is_piano_node source "$cur_src" "$card_num"; then
                prev_source="$cur_src"
            fi
            set_piano_profile "$card_num" "input:analog-stereo"
            piano_src="$(wait_for_piano_node source "$card_num" || true)"
            if [[ -z "$piano_src" ]]; then
                set_piano_profile "$card_num" "off"
                notify "USB Audio Input Unavailable" "$dev_label does not expose a USB audio input."
                return 1
            fi
            pactl set-default-source "$piano_src" >/dev/null 2>&1 || true
            move_streams source "$piano_src"
            session_set "record" "" "$prev_source" "" "$piano_src"
            refresh_waybar
            if [[ "$quiet" != "1" ]]; then
                sink_desc="$(get_sink_description "$(get_default_node sink)")"
                notify "USB Audio Input ($dev_label)" "Input active · Monitor: $sink_desc"
            fi
            ;;
        off)
            stop_all_synths
            ensure_non_piano_default sink "$card_num"
            ensure_non_piano_default source "$card_num"
            [[ -n "$card_num" ]] && set_piano_profile "$card_num" "off"
            session_set "off" "" "" "" ""
            refresh_waybar
            [[ "$quiet" == "1" ]] || notify "Native Keyboard Only" "PC MIDI audio idle (0 synths running)."
            ;;
        *)
            printf 'Unknown mode: %s\n' "$requested" >&2
            return 1
            ;;
    esac
}

run_locked() {
    local fn="$1"
    shift
    exec 8>"$LOCK_FILE"
    flock -w 10 8 || true
    "$fn" "$@"
}

effective_mode() {
    local mode
    mode="$(session_get mode "off")"
    if [[ "$mode" == "piano" ]] && ! fluidsynth_running; then
        printf 'off\n'
        return 0
    elif [[ "$mode" == "dexed" ]] && ! dexed_running; then
        printf 'off\n'
        return 0
    fi
    printf '%s\n' "$mode"
}

cmd_status() {
    local card_num="" dev_label mode="off" prog="0" class="disconnected" text=""
    local tooltip="USB MIDI Piano disconnected" sink_desc mlabel

    ensure_state
    card_num="$(detect_midi_card || true)"
    if [[ -n "$card_num" ]]; then
        dev_label="$(get_device_label "$card_num")"
        mode="$(effective_mode)"
        prog="$(config_get program 0)"
        class="active"
        [[ "$mode" == "off" ]] && class="off"

        text="$(mode_chip "$mode")"
        mlabel="$(mode_label "$mode")"
        sink_desc="$(get_sink_description "$(get_default_node sink)")"
        tooltip="$dev_label"$'\n'"Mode: $mlabel"
        [[ "$mode" == "piano" ]] && tooltip+=" ($(preset_name "$prog"))"
        tooltip+=$'\n'"Output: $sink_desc"$'\n\n'"Click: Piano menu"$'\n'"Right-click: Toggle ON / OFF"
    fi

    jq -nc --arg t "$text" --arg c "$class" --arg tt "$tooltip" \
        '{text: $t, class: $c, tooltip: $tt}'
}

wait_for_midi_bridge() {
    local card_num="$1"
    local attempts="$2"
    local i
    for ((i = 0; i < attempts; i++)); do
        if [[ -n "$(get_midi_capture_port "$card_num")" ]]; then
            return 0
        fi
        sleep 0.25
    done
    return 0
}

init_locked() {
    local card_num default_mode
    ensure_state
    card_num="$(detect_midi_card || true)"
    if [[ -z "$card_num" ]]; then
        apply_mode_locked "off" 1
        return 0
    fi
    wait_for_midi_bridge "$card_num" 12
    default_mode="$(config_get default_mode "piano")"
    apply_mode_locked "$default_mode" 1
}

hotplug_add_locked() {
    local card_num="" default_mode i
    ensure_state
    for ((i = 0; i < 12; i++)); do
        card_num="$(detect_midi_card || true)"
        [[ -n "$card_num" ]] && break
        sleep 0.2
    done
    [[ -n "$card_num" ]] || return 0
    wait_for_midi_bridge "$card_num" 15
    default_mode="$(config_get default_mode "piano")"
    apply_mode_locked "$default_mode" 0
}

hotplug_remove_locked() {
    local was_active="0" cur_mode
    ensure_state
    if detect_midi_card >/dev/null 2>&1; then
        return 0
    fi
    cur_mode="$(session_get mode "off")"
    if [[ "$cur_mode" != "off" ]] || fluidsynth_running || dexed_running; then
        was_active="1"
    fi
    apply_mode_locked "off" 1
    if [[ "$was_active" == "1" ]]; then
        notify "MIDI Piano Disconnected" "Synths stopped."
    fi
}

toggle_locked() {
    local cur default_mode
    ensure_state
    if ! detect_midi_card >/dev/null 2>&1; then
        notify "MIDI Piano Not Connected" "Connect a USB MIDI keyboard first."
        refresh_waybar
        return 0
    fi
    cur="$(effective_mode)"
    if [[ "$cur" == "off" ]]; then
        default_mode="$(config_get default_mode "piano")"
        [[ "$default_mode" == "off" ]] && default_mode="piano"
        apply_mode_locked "$default_mode" 0
    else
        apply_mode_locked "off" 0
    fi
}

set_instrument_locked() {
    local new_prog="$1"
    local default_mode cur_mode
    ensure_state
    default_mode="$(config_get default_mode "piano")"
    config_set "$default_mode" "$new_prog"
    cur_mode="$(effective_mode)"
    if [[ "$cur_mode" == "piano" ]] && fluidsynth_running; then
        apply_fluidsynth_program "$new_prog"
        refresh_waybar
        notify "Sound Changed" "$(preset_name "$new_prog") (#$new_prog)"
    else
        apply_mode_locked "piano" 0
    fi
}

save_default_locked() {
    local cur_mode prog
    ensure_state
    cur_mode="$(effective_mode)"
    prog="$(config_get program 0)"
    config_set "$cur_mode" "$prog"
    notify "Default Mode Saved" "On plug-in: $(mode_label "$cur_mode")"
}

cmd_instrument() {
    local selected_id="${1:-}"
    local cur_prog options=() entry id name mark choice
    ensure_state

    if [[ "$selected_id" =~ ^[0-9]+$ ]]; then
        run_locked set_instrument_locked "$selected_id"
        return 0
    fi

    cur_prog="$(config_get program 0)"
    for entry in "${PRESETS[@]}"; do
        id="${entry%%:*}"
        name="${entry#*:}"
        mark="  "
        [[ "$id" == "$cur_prog" ]] && mark="● "
        options+=("${mark}${id}: ${name}")
    done

    choice="$(printf '%s\n' "${options[@]}" | rofi_menu \
        "Sound" "SOUNDS" "FluidR3 General MIDI" \
        "Enter: apply sound live." \
        "Current sound: $(preset_name "$cur_prog") (#$cur_prog)" \
        "${#PRESETS[@]}" || true)"
    [[ -n "$choice" ]] || return 0
    choice="${choice#● }"
    choice="${choice#  }"
    selected_id="${choice%%:*}"
    [[ "$selected_id" =~ ^[0-9]+$ ]] || return 0

    run_locked set_instrument_locked "$selected_id"
}

cmd_patchbay() {
    require_cmd qpwgraph "Install qpwgraph to open the PipeWire patchbay." || return 1
    if command -v uwsm >/dev/null 2>&1 && uwsm check is-active >/dev/null 2>&1; then
        setsid -f uwsm app -- qpwgraph </dev/null >/dev/null 2>&1
    else
        setsid -f qpwgraph </dev/null >/dev/null 2>&1
    fi
}

cmd_menu() {
    local card_num="" dev_label mode default_mode prog cur_preset sink_desc cur_label def_chip mesg choice
    local mark_piano=" " mark_dexed=" " mark_spk=" " mark_rec=" " mark_off=" "

    ensure_state
    card_num="$(detect_midi_card || true)"
    if [[ -z "$card_num" ]]; then
        choice="$(printf '%s\n' \
            "■  Waiting for USB MIDI keyboard" \
            "■  PipeWire Patchbay (qpwgraph)" \
            | rofi_menu "Piano" "PIANO" "USB MIDI Control" \
                "Connect a USB MIDI keyboard." \
                "No USB MIDI device detected" 2 || true)"
        case "$choice" in
            *"Patchbay"*) cmd_patchbay ;;
        esac
        return 0
    fi

    dev_label="$(get_device_label "$card_num")"
    mode="$(effective_mode)"
    default_mode="$(config_get default_mode "piano")"
    prog="$(config_get program 0)"
    cur_preset="$(preset_name "$prog")"
    sink_desc="$(get_sink_description "$(get_default_node sink)")"
    cur_label="$(mode_label "$mode")"
    def_chip="$(mode_chip "$default_mode")"

    case "$mode" in
        piano)   mark_piano="●"; mesg="Active: Acoustic Piano ($cur_preset)   ·   Output: $sink_desc" ;;
        dexed)   mark_dexed="●"; mesg="Active: Dexed FM (DX7)   ·   Output: $sink_desc" ;;
        speaker) mark_spk="●";   mesg="Active: USB Speaker (PC audio routed to $dev_label)" ;;
        record)  mark_rec="●";   mesg="Active: USB Audio Input ($dev_label IN)   ·   Monitor: $sink_desc" ;;
        off)     mark_off="●";   mesg="Idle: Native Keyboard Only   ·   Output: $sink_desc" ;;
    esac

    choice="$(printf '%s\n' \
        "$mark_piano  Acoustic Piano · $cur_preset" \
        "■  Select GM Sound..." \
        "$mark_dexed  Dexed · FM Synth (DX7)" \
        "$mark_spk  USB Speaker (PC Audio -> Piano)" \
        "$mark_rec  USB Audio Input (Record Piano)" \
        "$mark_off  Native Keyboard Only (Idle)" \
        "■  On Plug-in: Use '$cur_label' [now: $def_chip]" \
        "■  PipeWire Patchbay (qpwgraph)" \
        | rofi_menu "Piano" "PIANO" "$dev_label" \
            "Enter: apply mode   ·   Bar right-click: ON / OFF" \
            "$mesg" 8 || true)"

    [[ -n "$choice" ]] || return 0
    case "$choice" in
        *"Acoustic Piano"*)       run_locked apply_mode_locked "piano" 0 ;;
        *"Select GM Sound"*)      cmd_instrument ;;
        *"Dexed"*)                run_locked apply_mode_locked "dexed" 0 ;;
        *"USB Speaker"*)          run_locked apply_mode_locked "speaker" 0 ;;
        *"USB Audio Input"*)      run_locked apply_mode_locked "record" 0 ;;
        *"Native Keyboard Only"*) run_locked apply_mode_locked "off" 0 ;;
        *"On Plug-in"*)           run_locked save_default_locked ;;
        *"Patchbay"*)             cmd_patchbay ;;
    esac
}

usage() {
    cat <<'EOF'
Usage: piano-ctl.sh <command>
Commands:
  init | status | menu | toggle | instrument [id] | save-default | patchbay
  mode <piano|dexed|speaker|record|off> [--quiet]
  hotplug-add | hotplug-remove
EOF
}

cmd="${1:-status}"
shift || true

case "$cmd" in
    status)         cmd_status ;;
    menu)           cmd_menu ;;
    instrument)     cmd_instrument "${1:-}" ;;
    patchbay)       cmd_patchbay ;;
    init)           run_locked init_locked ;;
    hotplug-add)    run_locked hotplug_add_locked ;;
    hotplug-remove) run_locked hotplug_remove_locked ;;
    toggle)         run_locked toggle_locked ;;
    save-default)   run_locked save_default_locked ;;
    mode)
        target_mode="${1:-}"
        [[ -n "$target_mode" ]] || { usage >&2; exit 1; }
        quiet="0"
        [[ "${2:-}" == "--quiet" ]] && quiet="1"
        run_locked apply_mode_locked "$target_mode" "$quiet"
        ;;
    -h|--help)
        usage
        ;;
    *)
        usage >&2
        exit 1
        ;;
esac
