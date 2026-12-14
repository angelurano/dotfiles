{
  config,
  pkgs,
  lib,
  ...
}:
let
  ompInit = pkgs.runCommand "oh-my-posh-init.zsh" { } ''
    export HOME="$TMPDIR"
    export XDG_CACHE_HOME="$TMPDIR/cache"
    ${lib.getExe config.programs.oh-my-posh.package} init zsh --print --config ${../common/ohmyposh/conf.toml} > raw.zsh
    head -n 1 raw.zsh | grep -q 'POSH_SESSION_ID'
    tail -n +2 raw.zsh > "$out"
  '';

  zoxideInit = pkgs.runCommand "zoxide-init.zsh" { } ''
    ${lib.getExe config.programs.zoxide.package} init zsh ${lib.concatStringsSep " " config.programs.zoxide.options} > "$out"
  '';

  direnvInit = pkgs.runCommand "direnv-hook.zsh" { } ''
    ${lib.getExe config.programs.direnv.package} hook zsh > "$out"
  '';
in
{

  xdg.configFile."ohmyposh/conf.toml".source = ../common/ohmyposh/conf.toml;

  programs.zsh = {
    enable = true;

    dotDir = "${config.xdg.configHome}/zsh"; # ".config/zsh";

    enableCompletion = true;
    completionInit = ''
      () {
        autoload -Uz compinit
        zmodload -F zsh/stat b:zstat 2>/dev/null
        zmodload zsh/datetime 2>/dev/null
        local dump="${config.xdg.cacheHome}/zsh/zcompdump-$HOST-$ZSH_VERSION"
        local -a st
        [[ -d "''${dump:h}" ]] || mkdir -p -- "''${dump:h}"
        if [[ -r "$dump" ]] && zstat -A st +mtime "$dump" 2>/dev/null && (( EPOCHSECONDS - st[1] < 86400 )); then
          compinit -C -d "$dump"
        else
          compinit -i -d "$dump"
          touch "$dump"
        fi
      }
    '';

    autosuggestion = {
      enable = true;
      strategy = [
        "history"
        "completion"
      ];
    };
    syntaxHighlighting.enable = true;

    history = {
      path = "${config.xdg.stateHome}/zsh/history";
      size = 10000;
      save = 10000;
      extended = true;
      ignoreDups = true;
      ignoreAllDups = true;
      findNoDups = true;
      saveNoDups = true;
      ignorePatterns = [
        "clear"
        "exit"
        "ls"
        "ll"
        "la"
        "pwd"
      ];
      share = true;
    };

    initContent = lib.mkMerge [
      (lib.mkOrder 851 ''
        source ${zoxideInit}

        # Completion & navigation ergonomics (replaces oh-my-zsh core libs at ~0ms)
        setopt AUTO_CD AUTO_PUSHD PUSHD_IGNORE_DUPS PUSHD_MINUS INTERACTIVE_COMMENTS
        zstyle ':completion:*' menu select
        zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*' 'l:|=* r:|=*'
        zstyle ':completion:*' list-colors "''${(s.:.)LS_COLORS}"

        # Keybindings (must run before zsh-syntax-highlighting wraps ZLE widgets)
        bindkey -e
        autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
        zle -N up-line-or-beginning-search
        zle -N down-line-or-beginning-search
        bindkey '^[[A' up-line-or-beginning-search
        bindkey '^[[B' down-line-or-beginning-search
        bindkey '^[OA' up-line-or-beginning-search
        bindkey '^[OB' down-line-or-beginning-search
        bindkey '^[[H' beginning-of-line
        bindkey '^[[F' end-of-line
        bindkey '^[OH' beginning-of-line
        bindkey '^[OF' end-of-line
        bindkey '^[[1~' beginning-of-line
        bindkey '^[[4~' end-of-line
        bindkey '^[[3~' delete-char
        bindkey '^[[1;5C' forward-word
        bindkey '^[[1;5D' backward-word
        bindkey '^[[Z' reverse-menu-complete

        # Standalone oh-my-zsh git plugin (keeps gst/gco/gp/ggpush/... without loading OMZ framework)
        git_current_branch() {
          local ref
          ref=$(command git symbolic-ref --quiet HEAD 2>/dev/null)
          local ret=$?
          if (( ret != 0 )); then
            (( ret == 128 )) && return
            ref=$(command git rev-parse --short HEAD 2>/dev/null) || return
          fi
          echo "''${ref#refs/heads/}"
        }
        source ${pkgs.oh-my-zsh}/share/oh-my-zsh/plugins/git/git.plugin.zsh

        # Pre-built oh-my-posh & direnv hooks (zero Go/binary fork on shell startup)
        export POSH_SESSION_ID="$(</proc/sys/kernel/random/uuid)"
        export POSH_CONFIG="${config.xdg.configHome}/ohmyposh/conf.toml"
        source ${ompInit}
        source ${direnvInit}
      '')

      (lib.mkOrder 1500 ''
          unsetopt BEEP
          path=("$HOME/.local/bin" $path)
          alias history='fc -t "%d/%m/%Y %H:%M" -l'

          herdr() {
          if [[ -t 1 && -z "$HERDR_PANE_ID" && ( $# -eq 0 || "$1" == -* || "$1" == "attach" ) ]]; then
            printf '\033]1337;SetUserVar=IS_HERDR=dHJ1ZQ==\033\\'
            command herdr "$@"
            local ret=$?
            printf '\033]1337;SetUserVar=IS_HERDR=\033\\'
            return $ret
          fi
          command herdr "$@"
        }

        command_not_found_handler() (
          _cnf_main() {
          setopt local_options local_traps no_monitor no_notify
          local cmd="$1"
          shift

          print -r -- "Command '$cmd' not found"

          local has_tty=0
          [[ -t 2 ]] && has_tty=1

          local tmp_dir=""
          local apt_pid="" nix_pid="" eval_pid=""
          local interrupted=0
          local status_shown=0

          _cnf_clear_status() {
            if (( has_tty && status_shown )); then
              print -u2 -Pn "\r\033[2K"
              status_shown=0
            fi
          }

          _cnf_show_status() {
            if (( has_tty )); then
              print -u2 -Pn "\r\033[2K%F{242}$1 (Ctrl-C to cancel)%f"
              status_shown=1
            fi
          }

          _cnf_cleanup() {
            local pid
            for pid in "$apt_pid" "$nix_pid" "$eval_pid"; do
              [[ -n "$pid" ]] && kill -TERM "$pid" 2>/dev/null
            done
            for pid in "$apt_pid" "$nix_pid" "$eval_pid"; do
              [[ -n "$pid" ]] && wait "$pid" 2>/dev/null
            done
            apt_pid=""
            nix_pid=""
            eval_pid=""
            _cnf_clear_status
            if [[ -n "$tmp_dir" ]]; then
              rm -rf "$tmp_dir"
              tmp_dir=""
            fi
          }

          trap 'interrupted=1; return 130' INT

          {
            tmp_dir=$(mktemp -d 2>/dev/null) || return 127

            if (( $+commands[apt-cache] || $+commands[nix-locate] )); then
              _cnf_show_status "Searching packages..."
            fi

            # Launch APT and Nix lookups concurrently
            if (( $+commands[apt-cache] )); then
              apt-cache show "$cmd" >/dev/null 2>&1 &
              apt_pid=$!
            fi

            if (( $+commands[nix-locate] )); then
              nix-locate --minimal --no-group --type x --type s --whole-name --at-root "/bin/$cmd" >| "$tmp_dir/nix" 2>/dev/null &
              nix_pid=$!
            fi

            # 1. APT finishes quickly (~30-135ms): print immediately while nix-locate runs
            if [[ -n "$apt_pid" ]]; then
              wait "$apt_pid" 2>/dev/null
              local apt_rc=$?
              apt_pid=""
              (( interrupted )) && return 130
              if (( apt_rc == 0 )); then
                _cnf_clear_status
                print -P "  %F{yellow}Debian (APT):%f"
                print -r -- "    sudo apt install $cmd"
                if [[ -n "$nix_pid" ]]; then
                  _cnf_show_status "Searching Nix packages..."
                fi
              fi
            fi

            # 2. Wait for nix-locate (already running in parallel)
            local -a nix_packages=()
            if [[ -n "$nix_pid" ]]; then
              wait "$nix_pid" 2>/dev/null
              nix_pid=""
              (( interrupted )) && return 130
              if [[ -s "$tmp_dir/nix" ]]; then
                local -aU raw_pkgs=(''${(o)''${''${(f)"$(<"$tmp_dir/nix")"}%.*}})
                local -a top_pkgs=() nested_pkgs=()
                local p
                for p in "''${raw_pkgs[@]}"; do
                  if [[ "$p" == "$cmd" ]]; then
                    top_pkgs=("$p" "''${top_pkgs[@]}")
                  elif [[ "$p" != *.* ]]; then
                    top_pkgs+=("$p")
                  else
                    nested_pkgs+=("$p")
                  fi
                done
                nix_packages=("''${top_pkgs[@]}" "''${nested_pkgs[@]}")
              fi
            fi

            # 3. Classify Nix matches against local nixpkgs (stable) vs unstable
            if (( ''${#nix_packages[@]} > 0 )); then
              local max_display=5
              local max_check=15
              local -a check_pkgs=("''${nix_packages[@]:0:$max_check}")
              local -a stable_pkgs=()
              local -a unstable_only_pkgs=()
              local -a missing_pkgs=()
              local eval_ok=0

              if (( $+commands[nix] )); then
                _cnf_show_status "Checking local nixpkgs / unstable..."

                local eval_prefix='p: let
                  hasPkg = attr: let
                    parts = builtins.filter builtins.isString (builtins.split "\\." attr);
                    go = ps: s:
                      if ps == [] then (builtins.tryEval (builtins.isAttrs s && (s ? drvPath || s ? name))).value
                      else if (builtins.tryEval (builtins.isAttrs s && builtins.hasAttr (builtins.head ps) s)).value then
                        let next = builtins.tryEval (builtins.getAttr (builtins.head ps) s);
                        in next.success && go (builtins.tail ps) next.value
                      else false;
                  in go parts p;
                in builtins.concatStringsSep "\n" (map (n: if hasPkg n then "1" else "0") '

                _cnf_to_nix_list() {
                  local out="[" item esc
                  for item in "$@"; do
                    esc="''${item//\\/\\\\}"
                    esc="''${esc//\"/\\\"}"
                    esc="''${esc//\$\{/\\\$\{}"
                    out+="\"$esc\" "
                  done
                  out+="]"
                  REPLY="$out"
                }

                local REPLY=""
                _cnf_to_nix_list "''${check_pkgs[@]}"
                local stable_list="$REPLY"

                nix eval --offline --raw "nixpkgs#legacyPackages.${pkgs.stdenv.hostPlatform.system}" \
                  --apply "''${eval_prefix}''${stable_list})" >| "$tmp_dir/stable" 2>/dev/null &
                eval_pid=$!
                wait "$eval_pid" 2>/dev/null
                local stable_rc=$?
                eval_pid=""
                (( interrupted )) && return 130

                if (( stable_rc == 0 )) && [[ -s "$tmp_dir/stable" ]]; then
                  local -a stable_flags=(''${(f)"$(<"$tmp_dir/stable")"})
                  if (( ''${#stable_flags[@]} == ''${#check_pkgs[@]} )); then
                    eval_ok=1
                    local -a non_stable=()
                    local i
                    for (( i = 1; i <= ''${#check_pkgs[@]}; i++ )); do
                      if [[ "''${stable_flags[$i]}" == "1" ]]; then
                        stable_pkgs+=("''${check_pkgs[$i]}")
                      else
                        non_stable+=("''${check_pkgs[$i]}")
                      fi
                    done

                    # Check local unstable only when displayed slots aren't already filled by stable nixpkgs
                    if (( ''${#non_stable[@]} > 0 && ''${#stable_pkgs[@]} < max_display )); then
                      _cnf_to_nix_list "''${non_stable[@]}"
                      local unstable_list="$REPLY"

                      nix eval --offline --raw "unstable#legacyPackages.${pkgs.stdenv.hostPlatform.system}" \
                        --apply "''${eval_prefix}''${unstable_list})" >| "$tmp_dir/unstable" 2>/dev/null &
                      eval_pid=$!
                      wait "$eval_pid" 2>/dev/null
                      local unstable_rc=$?
                      eval_pid=""
                      (( interrupted )) && return 130

                      if (( unstable_rc == 0 )) && [[ -s "$tmp_dir/unstable" ]]; then
                        local -a unstable_flags=(''${(f)"$(<"$tmp_dir/unstable")"})
                        if (( ''${#unstable_flags[@]} == ''${#non_stable[@]} )); then
                          for (( i = 1; i <= ''${#non_stable[@]}; i++ )); do
                            if [[ "''${unstable_flags[$i]}" == "1" ]]; then
                              unstable_only_pkgs+=("''${non_stable[$i]}")
                            else
                              missing_pkgs+=("''${non_stable[$i]}")
                            fi
                          done
                        else
                          missing_pkgs+=("''${non_stable[@]}")
                        fi
                      else
                        missing_pkgs+=("''${non_stable[@]}")
                      fi
                    fi
                  fi
                fi

                unfunction _cnf_to_nix_list 2>/dev/null
              fi

              _cnf_clear_status

              if (( eval_ok )); then
                if (( ''${#stable_pkgs[@]} > 0 || ''${#unstable_only_pkgs[@]} > 0 )); then
                  print -P "  %F{blue}Nix (run with comma):%f"
                  if (( ''${#stable_pkgs[@]} > 0 )); then
                    print -r -- "    , $cmd"
                  fi
                  if (( ''${#unstable_only_pkgs[@]} > 0 )); then
                    print -r -- "    , -F unstable $cmd"
                  fi
                else
                  print -P "  %F{blue}Nix (not in local flake.lock — run 'nix flake update'):%f"
                  print -r -- "    , -F github:NixOS/nixpkgs/nixpkgs-unstable $cmd"
                fi

                print -P "  %F{blue}Nix Shell (Flakes):%f"
                local shown=0
                local pkg
                for pkg in "''${stable_pkgs[@]}"; do
                  (( shown >= max_display )) && break
                  print -r -- "    nix shell nixpkgs#$pkg"
                  (( shown++ ))
                done
                for pkg in "''${unstable_only_pkgs[@]}"; do
                  (( shown >= max_display )) && break
                  print -r -- "    nix shell unstable#$pkg"
                  (( shown++ ))
                done
                if (( shown == 0 )); then
                  for pkg in "''${missing_pkgs[@]}"; do
                    (( shown >= max_display )) && break
                    print -rn -- "    nix shell github:NixOS/nixpkgs/nixpkgs-unstable#$pkg "
                    print -P "%F{242}(not in local lock)%f"
                    (( shown++ ))
                  done
                fi
                local total=''${#nix_packages[@]}
                if (( total > shown )); then
                  print -P "    %F{242}... (and $(( total - shown )) more packages)%f"
                fi
              else
                print -P "  %F{blue}Nix (run with comma):%f"
                print -r -- "    , $cmd"
                print -P "  %F{blue}Nix Shell (Flakes):%f"
                local shown=0
                local pkg
                for pkg in "''${nix_packages[@]}"; do
                  (( shown >= max_display )) && break
                  print -r -- "    nix shell nixpkgs#$pkg"
                  (( shown++ ))
                done
                if (( ''${#nix_packages[@]} > max_display )); then
                  print -P "    %F{242}... (and $(( ''${#nix_packages[@]} - max_display )) more packages)%f"
                fi
              fi
            else
              _cnf_clear_status
            fi
          } always {
            _cnf_cleanup
            unfunction _cnf_clear_status _cnf_show_status _cnf_cleanup _cnf_to_nix_list 2>/dev/null
          }

          return 127
          }
          _cnf_main "$@"
        )
      '')
    ];

    loginExtra = ''
      _state_dir="''${XDG_RUNTIME_DIR:-/tmp/user-runtime-$UID}/zlogin-fastfetch"
      mkdir -p -- "$_state_dir"
      if [ ! -e "$_state_dir/once" ]; then
        command -v fastfetch >/dev/null 2>&1 && fastfetch
        : >| "$_state_dir/once"
      fi
    '';
  };
}
