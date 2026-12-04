#!/usr/bin/env bash
set -euo pipefail

CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
PROMPT_MSG="${1:-Authentication required}"

TITLE="AUTH"
SUB="—  Passphrase Required"
if [[ "$PROMPT_MSG" == *"sudo"* ]]; then
    TITLE="SUDO"
    SUB="—  Elevated Privileges"
elif [[ "$PROMPT_MSG" == *"passphrase"* || "$PROMPT_MSG" == *"id_ed25519"* ]]; then
    TITLE="SSH AUTH"
    SUB="—  SSH Key Passphrase"
fi

rofi -dmenu -password -no-show-icons \
    -mesg "$PROMPT_MSG" \
    -theme "$CFG_DIR/rofi/yorha-askpass.rasi" \
    -theme-str "textbox-section-title { content: \"${TITLE}\"; }" \
    -theme-str "textbox-section-sub { content: \"${SUB}\"; }"
