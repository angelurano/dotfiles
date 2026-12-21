# Arch Linux + Hyprland

Lightweight **Arch Linux + Hyprland** configuration deployed directly into `$XDG_CONFIG_HOME` (`~/.config`) using **GNU Stow**, with a switchable Day/Night theme inspired by *NieR:Automata*.

---

## 1. Core Packages (`pacman`)

```bash
sudo pacman -S --needed \
  hyprland uwsm hypridle hyprlock hyprsunset hyprpolkitagent xdg-desktop-portal-hyprland \
  waybar rofi mako wob hyprpaper wl-clipboard cliphist grim slurp \
  kitty zsh fzf eza bat bat-extras fd ripgrep zoxide yazi btop fastfetch \
  impala bluetui wiremix brightnessctl playerctl stow jq \
  poppler ffmpegthumbnailer swayimg vlc vlc-plugin-ffmpeg vlc-plugin-freetype vlc-plugin-ass \
  ouch 7zip unrar mediainfo perl-image-exiftool duckdb glow \
  earlyoom pacman-contrib udiskie udisks2 exfatprogs
```

### Optional — USB MIDI Piano (Low-Latency PipeWire Audio)

```bash
sudo pacman -S --needed \
  fluidsynth soundfont-fluid dexed-standalone qpwgraph pipewire-alsa realtime-privileges
sudo usermod -aG realtime "$USER"   # log out/in for realtime audio limits
```

---

## 2. Deployment (GNU Stow)

All directories under `common/` and `arch/` map directly into `~/.config/<app>`.

### Step 1 — Pre-create Runtime Directories

Creating these directories before running `stow` prevents runtime state and machine-local files from folding into the Git repository:

```bash
mkdir -p \
  ~/.config/waybar \
  ~/.config/rofi \
  ~/.config/wob \
  ~/.config/gtk-3.0 \
  ~/.config/gtk-4.0 \
  ~/.config/pipewire/jack.conf.d \
  ~/.config/wireplumber/wireplumber.conf.d \
  ~/.config/herdr/plugins/config/tdi.worktree-setup
```

### Step 2 — Link Configurations & Initialize Theme State

```bash
stow --restow -d ~/dotfiles -t ~/.config common arch
~/.config/hypr/scripts/theme.sh init
ya pkg install
```

> [!NOTE]
> * `common/.stow-local-ignore` excludes overlapping presets (`ohmyposh`, `herdr`, `yazi`, `README.md`) so the `arch/` configurations take precedence automatically.
> * To load Zsh config directly from `~/.config/zsh` without a `~/.zshrc` stub, export `ZDOTDIR="${XDG_CONFIG_HOME:-$HOME/.config}/zsh"` in your system `zshenv`.
> * See [common/herdr/README.md](../common/herdr/README.md) for Herdr plugin setup.

---

## 3. Session & User Services (`UWSM` + `systemd --user`)

When launching Hyprland via **UWSM** (`Hyprland (uwsm-managed)`), `arch/uwsm/env` (including `SSH_AUTH_SOCK` and `SUDO_ASKPASS` via `yorha-askpass.sh`) and `arch/uwsm/env-hyprland` are loaded automatically. Enable the desired user units:

```bash
systemctl --user daemon-reload
systemctl --user enable \
  waybar.service \
  mako.service \
  hyprpolkitagent.service \
  hypridle.service \
  hyprpaper.service \
  hyprsunset.service
```

---

## 4. Keybindings Reference

* **`SUPER + ...`** → **Hyprland** (Window manager & launchers)
* **`CTRL + b`, `CTRL + h/j/k/l`** → **Herdr & Neovim** (pane/split navigation)
* **`ALT + h/j/k/l`** → **Neovim** (line/selection move)
* **`CTRL + SHIFT + ...`** → **Kitty** (clipboard, font zoom)

### Hyprland (`SUPER`)

| Shortcut | Action |
| :--- | :--- |
| `SUPER + Return` | Launch `Kitty` (`zsh`) |
| `SUPER + Shift + Return` | Launch `Kitty` attached to `Herdr` |
| `SUPER + Q` | Close active window |
| `SUPER + Space` / `SUPER + D` | Application launcher (`rofi -show drun`) |
| `SUPER + Tab` | Window switcher (`rofi -show window`) |
| `SUPER + Escape` | System menu (`Display Mode`, `HDMI`, `Piano / MIDI`, `Network`, `Wi-Fi Portal`, `Audio`, `Bluetooth`, `USB`, `Status Monitor`, `Lock`, power) |
| `SUPER + CTRL + L` | Lock screen (`loginctl lock-session` / `hyprlock`) |
| `CTRL + Shift + Escape` | Floating `btop` system monitor |
| `SUPER + Shift + T` | Toggle **Day** / **Night** theme |
| `SUPER + E` | Tiled `Yazi` file manager (remembers last folder) |
| `SUPER + Shift + E` | Floating `Yazi` file manager (remembers last folder) |
| `SUPER + B` | Launch browser (`$BROWSER`) |
| `SUPER + V` | Clipboard history (`cliphist` + `rofi`) |
| `SUPER + h / j / k / l` | Focus window Left / Down / Up / Right |
| `SUPER + Shift + h / j / k / l` | Move window Left / Down / Up / Right |
| `SUPER + Alt + h / j / k / l` | Direct window resize (`±36px`) |
| `SUPER + R` | Enter `RESIZE` submap (`Esc` / `Enter` to exit) |
| `SUPER + 1..0` | Switch to Workspace `1..10` |
| `SUPER + Shift + 1..0` | Move active window to Workspace `1..10` |
| `SUPER + S` / `SUPER + Shift + S` | Toggle / Move window to `bunker` scratchpad |
| `SUPER + F` / `SUPER + Shift + F` | Maximize (keep Waybar) / Fullscreen |
| `SUPER + T` / `SUPER + U` | Toggle Floating / Toggle split orientation |
| `Print` | Area screenshot (`grim` + `slurp`) to clipboard |
| `SUPER + Print` | Fullscreen screenshot to `~/downloads/screenshots/` + clipboard |
| `SUPER + M` | Display / HDMI menu |
| `SUPER + Shift + M` | Exit Hyprland session (`uwsm stop`) |

### Waybar Controls
* **Left accent bar** → Application launcher (`rofi -show drun`).
* **`[ DAY ]` / `[ NIGHT ]`** → Toggle Day/Night theme.
* **`■ PIANO`** *(when a USB MIDI keyboard is connected)* → Click for Piano / MIDI menu (`Acoustic Piano`, `Dexed`, `USB Speaker`, `USB Audio Input`); right-click toggles ON / OFF.
* **`■ HDMI`** *(when an external display is connected)* → Click for Display menu; right-click toggles HDMI audio.
* **`NET` / `BT` / `CPU` / `MEM` / `VOL`** → Floating `impala`, `bluetui`, `btop`, `wiremix` (right-click `VOL` toggles mute).
* **`■ SYSTEM`** → System operations menu.
