{
  config,
  pkgs,
  inputs,
  ...
}:
let
  # Fallback native runtime libraries needed by pyzmq/jupyter outside a project devenv
  notebookLibPath = pkgs.lib.makeLibraryPath [
    pkgs.stdenv.cc.cc.lib
    pkgs.zlib
  ];
in
{
  xdg.enable = true;
  home.preferXdgDirectories = true;

  home.packages = with pkgs; [
    neovim

    kitty.terminfo

    # git and gh in ./git.nix via programs.git and programs.gh
    # fastfetch, fzf, bat, direnv, yazi, fd, ripgrep, jq, and oh-my-posh in ./shell.nix via programs.*
    # oh-my-zsh in ./zsh.nix via programs.zsh.oh-my-zsh
    eza
    wget
    xh
    imagemagick

    unstable.devenv
    hyperfine

    wsl-open

    bun
    nodejs_24
    python314
    uv
    python314Packages.jupytext

    (writeScriptBin "xdg-open" ''
      #!${pkgs.python314}/bin/python3
      import os, socket, sys
      from urllib.parse import urlparse

      if len(sys.argv) >= 2:
          target = sys.argv[1]
          parsed = urlparse(target)
          if (
              parsed.scheme in ("http", "https")
              and parsed.netloc
              and not any(ord(c) <= 32 or ord(c) == 127 for c in target)
          ):
              runtime_dir = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
              sock_path = os.path.join(runtime_dir, "open.sock")
              try:
                  with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                      s.settimeout(3)
                      s.connect(sock_path)
                      s.sendall((target + "\n").encode("utf-8"))
                      s.shutdown(socket.SHUT_WR)
                      resp = s.recv(64)
                  if resp.startswith(b"OK"):
                      sys.exit(0)
              except OSError:
                  pass

      os.execvp("wsl-open", ["wsl-open", *sys.argv[1:]])
    '')

    (writeShellScriptBin "mlab" ''
      set -euo pipefail
      export LD_LIBRARY_PATH="''${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}${notebookLibPath}"
      port="''${MLAB_PORT:-2718}"
      target="."
      if [ "$#" -gt 0 ] && [ "''${1#-}" = "$1" ]; then
        target="$1"
        shift
      fi
      if [ -n "''${VIRTUAL_ENV:-}" ] || [ -f "pyproject.toml" ]; then
        exec uv run --with marimo marimo edit "$target" --watch --headless --no-token --host 127.0.0.1 --port "$port" "$@"
      else
        exec uvx marimo edit "$target" --watch --headless --no-token --host 127.0.0.1 --port "$port" "$@"
      fi
    '')

    (writeShellScriptBin "jlab" ''
      set -euo pipefail
      export LD_LIBRARY_PATH="''${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}${notebookLibPath}"
      port="''${JLAB_PORT:-8888}"
      if [ -n "''${VIRTUAL_ENV:-}" ] || [ -f "pyproject.toml" ]; then
        exec uv run --with jupyterlab --with jupytext jupyter-lab --no-browser --ServerApp.ip=127.0.0.1 --ServerApp.port="$port" --IdentityProvider.token="" "$@"
      else
        exec uvx --from jupyterlab --with jupytext jupyter-lab --no-browser --ServerApp.ip=127.0.0.1 --ServerApp.port="$port" --IdentityProvider.token="" "$@"
      fi
    '')

    (writeScriptBin "sudo-askpass" ''
      #!${pkgs.python314}/bin/python3
      import os, socket, sys

      runtime_dir = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
      sock_path = os.path.join(runtime_dir, "askpass.sock")
      if not os.path.exists(sock_path):
          sys.exit(1)

      prompt = sys.argv[1] if len(sys.argv) > 1 else f"[sudo] password for {os.environ.get('USER', 'user')}:"
      host = os.uname().nodename or "hp-wsl"
      try:
          with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
              s.settimeout(120)
              s.connect(sock_path)
              s.sendall(f"{host} (WSL Debian)\t{prompt}\n".encode("utf-8", "replace"))
              s.shutdown(socket.SHUT_WR)
              data = s.recv(4096).decode("utf-8", "replace").splitlines()
      except OSError:
          sys.exit(1)
      if not data or not data[0]:
          sys.exit(1)
      sys.stdout.write(data[0] + "\n")
    '')

    (writeScriptBin "wsl-clip" ''
      #!${pkgs.python314}/bin/python3
      import glob, os, shutil, socket, subprocess, sys

      mode = sys.argv[1] if len(sys.argv) > 1 else ""
      runtime_dir = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
      sock_path = os.path.join(runtime_dir, "clip.sock")

      def find_win32yank():
          found = shutil.which("win32yank.exe")
          if found:
              return found
          for pat in (
              "/mnt/c/Users/*/scoop/shims/win32yank.exe",
              "/mnt/c/Users/*/scoop/apps/win32yank/*/win32yank.exe",
          ):
              matches = sorted(glob.glob(pat), reverse=True)
              if matches:
                  return matches[0]
          return None

      if mode == "copy":
          data = sys.stdin.buffer.read()
          if os.path.exists(sock_path):
              try:
                  with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                      s.settimeout(3)
                      s.connect(sock_path)
                      s.sendall(b"COPY\n" + data)
                      s.shutdown(socket.SHUT_WR)
                      s.recv(16)
                  sys.exit(0)
              except OSError:
                  pass
          yank = find_win32yank()
          if yank:
              subprocess.run([yank, "-i", "--crlf"], input=data, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
          elif os.path.exists("/mnt/c/Windows/System32/clip.exe"):
              subprocess.run(["/mnt/c/Windows/System32/clip.exe"], input=data, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
          sys.exit(0)

      if mode == "paste":
          if os.path.exists(sock_path):
              try:
                  with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                      s.settimeout(3)
                      s.connect(sock_path)
                      s.sendall(b"PASTE\n")
                      s.shutdown(socket.SHUT_WR)
                      chunks = []
                      while True:
                          chunk = s.recv(65536)
                          if not chunk:
                              break
                          chunks.append(chunk)
                  sys.stdout.buffer.write(b"".join(chunks))
                  sys.exit(0)
              except OSError:
                  pass
          yank = find_win32yank()
          if yank:
              res = subprocess.run([yank, "-o", "--lf"], capture_output=True)
              if res.returncode == 0:
                  sys.stdout.buffer.write(res.stdout)
          else:
              ps = "/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe"
              if os.path.exists(ps):
                  res = subprocess.run(
                      [ps, "-NoProfile", "-Command", "Get-Clipboard -Raw"],
                      capture_output=True,
                  )
                  if res.returncode == 0:
                      sys.stdout.buffer.write(res.stdout.replace(b"\r\n", b"\n"))
          sys.exit(0)
    '')

    nil
    nixfmt

    unstable.herdr

    llm-pkgs.antigravity-cli
    llm-pkgs.opencode
  ];

  nix = {
    assumeXdg = true;
    registry = {
      nixpkgs.flake = inputs.nixpkgs;
      unstable.flake = inputs.nixpkgs-unstable;
      dotfiles.to = {
        type = "path";
        path = "${config.home.homeDirectory}/dotfiles";
      };
    };
    channels = {
      nixpkgs = inputs.nixpkgs;
      unstable = inputs.nixpkgs-unstable;
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
      persistent = true;
    };
  };

  home.sessionPath = [
    "${config.home.homeDirectory}/.local/bin"
  ];

  home.sessionVariables = {
    BROWSER = "xdg-open";
  };

  home.sessionVariablesExtra = ''
    if [ -e '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh' ]; then
      . '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh'
    fi 
  '';

  home.file.".ignore".text = ''
    .conda/
    .mamba/
    micromamba/
    env/
    venv/

    .direnv/

    .devenv/
    .direnv/devenv-profile*
    nix/
    .nix-mix/
    .nix-profile/
  '';

  programs.home-manager.enable = true;

  programs.nix-index = {
    enable = true;
    enableBashIntegration = true;
    enableZshIntegration = false;
  };

  programs.nix-index-database.comma.enable = true;
}
