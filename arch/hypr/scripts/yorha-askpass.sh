#!/usr/bin/env bash
set -euo pipefail

# Never open a local Rofi popup on the Arch desktop if this command was invoked over SSH
if [[ -n "${SSH_CONNECTION:-}" && -z "${ASKPASS_ALLOW_LOCAL:-}" ]]; then
    exit 1
fi

CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
PROMPT_MSG="${1:-Authentication required}"

TITLE="AUTH"
SUB="—  Passphrase Required"
if [[ -n "${ASKPASS_REMOTE_HOST:-}" ]]; then
    TITLE="REMOTE SUDO"
    SUB="—  ${ASKPASS_REMOTE_HOST}"
elif [[ "$PROMPT_MSG" == *"sudo"* ]]; then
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
