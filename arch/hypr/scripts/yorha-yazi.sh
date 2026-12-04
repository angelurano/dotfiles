#!/usr/bin/env bash
set -euo pipefail

mode="${1:-tile}"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/yazi"
cwd_file="$state_dir/last-cwd"
mkdir -p "$state_dir"

start_dir="$HOME"
if [[ -s "$cwd_file" ]]; then
    saved="$(<"$cwd_file")"
    if [[ -d "$saved" ]]; then
        start_dir="$saved"
    fi
fi

kitty_args=(--single-instance)
if [[ "$mode" == "float" ]]; then
    kitty_args+=(--class floating_tui)
fi

exec kitty "${kitty_args[@]}" -e env "YAZI_LAST_CWD_FILE=$cwd_file" yazi --cwd-file="$cwd_file" "$start_dir"
