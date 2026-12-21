# ❄️ Angel's Dotfiles

A modular, clean, and performance-focused multi-host developer environment spanning **Arch Linux + Hyprland**, **Linux on WSL2 (Debian 13 + Nix Home Manager)**, and **Windows 11 (PowerShell 7 + WezTerm)**.

---

## Repository Architecture

Configurations are separated by target platform so each machine deploys only what it needs—without hidden `.` directories—directly into `$XDG_CONFIG_HOME` (`~/.config`):

```mermaid
graph LR
    subgraph Repo ["Repository ($HOME/dotfiles)"]
        Common["common/<br/>git, herdr, nvim, ohmyposh, yazi"]
        Arch["arch/<br/>hypr, waybar, rofi, mako, kitty, zsh, swayimg, yazi, uwsm"]
        Win["windows/<br/>powershell, wezterm, winfetch"]
        Home["home/ + templates/<br/>Nix Flake, Home Manager, Devenv"]
    end

    ArchHost["Arch Linux + Hyprland<br/>(GNU Stow)"]
    WSLHost["WSL2 Debian 13<br/>(Nix Home Manager)"]
    WinHost["Windows 11<br/>(Sync-Dotfiles)"]

    Common --> ArchHost
    Arch --> ArchHost
    Common --> WSLHost
    Home --> WSLHost
    Common --> WinHost
    Win --> WinHost
```

| Directory | Target Host(s) | Deployment Mechanism | Contents |
| :--- | :--- | :--- | :--- |
| **`common/`** | Arch, WSL2, Windows | Stow / Home Manager / `Sync-Dotfiles` | [`nvim`](common/nvim/README.md), [`herdr`](common/herdr/README.md), `ohmyposh`, `yazi`, `git` |
| **`arch/`** | Arch Linux + Hyprland | GNU Stow (`stow -d ~/dotfiles -t ~/.config common arch`) | [`hypr`, `waybar`, `rofi`, `mako`, `kitty`, `zsh`, `swayimg`, `yazi`, `uwsm`](arch/README.md) |
| **`windows/`** | Windows 11 Host | PowerShell `Sync-Dotfiles` | `powershell`, `wezterm`, `winfetch` |
| **`home/`** | WSL2 (Debian 13) | Nix Flake (`26.11`) + Home Manager (`home-manager switch`) | Declarative packages, pinned `nix.registry`/`NIX_PATH`, AI/MCP tools (`home/ai.nix`), automatic `nix.gc`, XDG env, Zsh, Git, Neovim & Herdr links |
| **`templates/`** | WSL2 / Nix Projects | `nix flake init -t dotfiles#<template>` | Lightweight `devenv` project templates (`bun`, `c`, `cpp`, `node`, `python`) |

### Module Guides
*   **[Arch Linux + Hyprland Guide](arch/README.md)** — Package list, GNU Stow deployment, `UWSM` + `systemd --user` services, and keybindings reference.
*   **[Herdr Multiplexer Setup](common/herdr/README.md)** — Pinned plugin installation (`herdr-nvim-nav`, `worktree-setup`), host profiles, and multiplexer keybindings.
*   **[Neovim / VSCode Keymaps](common/nvim/README.md)** — Quick reference for editor navigation and sidebar shortcuts.

---

## 1. Arch Linux + Hyprland Setup (GNU Stow)

The portable **Arch Linux** environment uses **GNU Stow** to symlink `common/` and `arch/` directly into `~/.config` with a switchable Day/Night UI theme inspired by *NieR:Automata* and ultra-low RAM/CPU overhead:

```bash
mkdir -p \
  ~/.config/waybar \
  ~/.config/rofi \
  ~/.config/wob \
  ~/.config/gtk-3.0 \
  ~/.config/gtk-4.0 \
  ~/.config/herdr/plugins/config/tdi.worktree-setup

stow --restow -d ~/dotfiles -t ~/.config common arch
~/.config/hypr/scripts/theme.sh init
```

See **[arch/README.md](arch/README.md)** for full post-install steps (`systemd --user` units and keybindings).

---

## 2. WSL2 Linux Setup & Updates (Nix + Home Manager)

On **WSL2 (Debian + Nix Home Manager)**, user packages, XDG compliance, and links into `common/` are managed declaratively via **Nix** and **Home Manager**:

1.  **Backup legacy configuration** (if any exists):
    ```bash
    mv ~/.config/home-manager ~/.config/home-manager-backup
    ```
2.  **Synchronize via symbolic link (`ln -s`)**:
    ```bash
    ln -s ~/dotfiles ~/.config/home-manager
    ```

### Running Home Manager Switch

Because the repository is symlinked to `~/.config/home-manager`, configuration changes can be built and applied from any directory:

```bash
home-manager switch
```

To dry-run and verify the Nix configuration before applying changes:
```bash
home-manager build
```

### Nix Flake Update & Dependency Upgrades

1.  **Update `flake.lock`**:
    ```bash
    nix flake update
    ```
2.  **Rebuild and apply**:
    ```bash
    home-manager switch
    ```

> [!NOTE]
> Update a single input (e.g., `nixpkgs`) with `nix flake update nixpkgs`.

### Local Flake Registry, `NIX_PATH` (`<nixpkgs>`) & `comma`

Home Manager ([home/home.nix](home/home.nix)) pins both the user flake registry (`~/.config/nix/registry.json`) and declarative Nix channels (`~/.local/state/nix/defexpr/50-home-manager` via `NIX_PATH`) directly to this repo's locked `flake.lock` inputs:

| Alias / Channel | Target | Usage Examples |
| :--- | :--- | :--- |
| **`nixpkgs`** / `<nixpkgs>` | Locked `nixos-26.11` | `nix shell nixpkgs#jq`, `, jq`, `nix-shell -p jq` |
| **`unstable`** / `<unstable>` | Locked `nixos-unstable` | `nix shell unstable#devenv`, `, -F unstable <cmd>`, `import <unstable> {}` |
| **`dotfiles`** | Live `~/dotfiles` (`type = "path"`) | `nix flake init -t dotfiles#python` |

*   **Running one-off tools with `,` (`comma`):** `, <cmd>` resolves against the local `nixpkgs` (`nixos-26.11`) registry entry by default (fast, offline-capable, and sharing store paths with Home Manager). Because `nix-index-database` is indexed against `nixpkgs-unstable`, if a brand-new tool is only available on unstable, run:
    ```bash
    , -F unstable <cmd>
    ```
*   **Async `command_not_found_handler` (Zsh):** When an unknown command is typed in Zsh ([home/zsh.nix](home/zsh.nix)), Debian APT (`apt-cache`) and Nix (`nix-locate`) are queried concurrently with a live cancelable status line (`Ctrl-C` immediately terminates background lookups). APT matches print as soon as they finish, and Nix matches are checked offline against local `nixpkgs` vs `unstable` so `, -F unstable <cmd>` and `nix shell unstable#<pkg>` are suggested automatically when needed.

### Declarative AI CLIs, MCP Servers & `uv tool` ([home/ai.nix](home/ai.nix))

*   **Shared MCPs (`programs.mcp.servers`):** `nixos` (`mcp-nixos`), `playwright` (`playwright-mcp --headless`), `context7` (`context7-mcp`), `notebooklm-mcp`, and `notion` (`https://mcp.notion.com/mcp`) are declared once with `mutableSettings = false` and propagated to both **Antigravity CLI** (`~/.gemini/config/mcp_config.json`) and **OpenCode** (`~/.config/opencode/opencode.json`).
*   **Client-specific MCPs & CLIs:** `fetch` (`mcp-server-fetch`) is scoped to `programs.opencode.settings.mcp`, and `mcp-remote` lives in `PATH`. Authenticate Notion on OpenCode when needed via `opencode mcp auth notion`.
*   **Declarative `uv` tools (`programs.uv`):** `notebooklm-mcp-cli` (`nlm` / `notebooklm-mcp`) is installed and upgraded on every `home-manager switch`. Because **`programs.uv.tool.prune = true`** is enabled, any tool installed manually with `uv tool install` outside [home/ai.nix](home/ai.nix) is automatically removed on switch—add new tools to `programs.uv.tool.packages` (or set `prune = false`) to keep them.

---

## 3. Core Shell Utilities

Traditional CLI tools are replaced across hosts with fast, modern alternatives:

| Command | Alternative | Description |
| :--- | :--- | :--- |
| `cat` | **`bat`** | `cat` clone with syntax highlighting and Git integration. |
| `man` | **`batman` / `bat`** | Manpage viewer styled with `bat` syntax highlighting. |
| `ls` | **`eza`** | Modern `ls` replacement with icons, colors, and Git status. |
| `cd` | **`zoxide`** | Smart directory jumper (`z`) that learns navigation habits. |
| `find` | **`fd`** | Fast, user-friendly alternative to `find`. |
| - | **`fzf` / `PSFzf`** | Fuzzy finder for files, command history, and completions. |
| `ranger` | **`yazi`** | Terminal file manager with Kitty graphics image previews. |
| `top` | **`btop`** | Interactive terminal resource monitor. |
| `curl` | **`xh`** | Fast, ergonomic HTTP client (WSL2/Windows). |
| `neofetch`| **`fastfetch`** | Ultra-fast system information tool. |
| `nix shell`| **`,` (comma)** | Run commands from local pinned `nixpkgs` (`26.11`) via `nix-index`, or `, -F unstable <cmd>` for `nixos-unstable` (WSL2). |
| `git diff` | **`delta`** | Syntax-highlighted, word-level Git diffs (`1337` theme, line numbers, `paging = "never"`) (WSL2). |

---

## 4. Nix Flake Templates (Devenv — WSL2)

To keep project-level development environments clean and isolated, this repository exports lightweight **Devenv templates**:

*   `bun`: Bun runtime, lockfiles, and environment checks.
*   `c`: C development environment (`gcc`).
*   `cpp`: C++ development environment (`g++`).
*   `node`: Node.js development (pinned to Node 24).
*   `python`: Python interpreter and virtual environment tooling.

### Bootstrapping a New Project
Run inside the target project directory:
```bash
nix flake init -t dotfiles#<template>
```

> [!TIP]
> Before applying Home Manager (when the `dotfiles` registry entry is not yet configured), use `nix flake init -t path:$HOME/dotfiles#<template>`.

This initializes `devenv.nix`, `devenv.yaml`, and `.envrc`. Activate automatically with `direnv allow` or manually inside an isolated subshell with `devenv shell`. Run formatting/git hooks manually with:
```bash
devenv tasks run devenv:git-hooks:run
```

---

## 5. Windows & PowerShell Sync System

On Windows 11, dotfiles live under `$HOME\dotfiles` and symlink `common/` (`nvim`, `ohmyposh`, `yazi`) plus `windows/` (`powershell`, `wezterm`, `winfetch`) into `$HOME\.config`:

```mermaid
graph TD
    subgraph Repo ["Repository ($HOME/dotfiles)"]
        Profile["windows/powershell/Microsoft.PowerShell_profile.ps1"]
        Entry["windows/powershell/entry.ps1"]
        Aliases["windows/powershell/aliases.ps1"]
        CommonDirs["common/{nvim, ohmyposh, yazi}"]
        WinDirs["windows/{powershell, wezterm, winfetch}"]
    end

    subgraph Windows ["Windows System Paths"]
        RealProfile["$PROFILE"]
        XDGDirs["$HOME/.config/{nvim, ohmyposh, yazi, powershell, wezterm, winfetch}"]
    end

    Sync["Sync-Dotfiles Command"] -->|1. Copy| RealProfile
    Sync -->|2. Symlink| XDGDirs
    RealProfile -.->|Loads| Entry
    Entry -.->|Sets XDG Env & Loads| Aliases
    CommonDirs -.->|Source| XDGDirs
    WinDirs -.->|Source| XDGDirs
```

### Initial Setup Steps on Windows
1.  Clone this repository to `$HOME\dotfiles` (`C:\Users\<username>\dotfiles`).
2.  Open **PowerShell 7+** (loaded by default in [wezterm.lua](windows/wezterm/wezterm.lua)):
    ```powershell
    cd ~/dotfiles
    Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force
    . .\windows\powershell\aliases.ps1
    Sync-Dotfiles
    ```
3.  *(Optional, for OpenSSH + standalone Docker CLI over WSL2)* Configure Scoop without `current` junctions so shims work under Windows 11 OpenSSH RedirectionGuard:
    ```powershell
    scoop config no_junction true
    scoop reset *
    ```
    The `docker` helper in [aliases.ps1](windows/powershell/aliases.ps1) automatically wakes WSL2 Debian's socket-activated `docker.socket` (`127.0.0.1:2376`) when needed.

---

## 6. XDG Base Directory Compliance

XDG compliance is enforced both in [home/shell.nix](home/shell.nix) (WSL2) and in [arch/uwsm/env](arch/uwsm/env) + [arch/zsh/.zshenv](arch/zsh/.zshenv) (Arch Linux), keeping `$HOME` clean by redirecting caches, state, and histories (`ZDOTDIR`, `HISTFILE`, Git config, NPM, Cargo, Go, Python) into `$XDG_CONFIG_HOME`, `$XDG_DATA_HOME`, `$XDG_STATE_HOME`, and `$XDG_CACHE_HOME`.

---

## 7. Maintenance & Disk Cleanup

### Arch Linux (`pacman` & Journal)
*   **Clean uninstalled package cache & keep last 2 versions**:
    ```bash
    sudo pacman -Sc
    ```
*   **Remove orphaned dependencies**:
    ```bash
    sudo pacman -Rns $(pacman -Qdtq)
    ```

### Nix & Home Manager (WSL2)
*   **Automatic weekly garbage collection** is managed declaratively by Home Manager (`nix.gc` in [home/home.nix](home/home.nix): weekly, `--delete-older-than 14d`, `persistent = true`), complemented by `auto-optimise-store = true` in `/etc/nix/nix.conf`:
    ```bash
    systemctl --user status nix-gc.timer
    ```
*   **Manual cleanup (immediate)** — expire old generations and collect garbage:
    ```bash
    home-manager expire-generations "-14 days"
    nix-collect-garbage -d
    nix store optimise
    ```
*   **Garbage collect old Devenv shells** (and remove `.devenv/` inside finished project directories before running GC):
    ```bash
    devenv gc
    ```
