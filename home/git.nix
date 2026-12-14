{
  ...
}:
{
  programs.git = {
    enable = true;
    settings = {
      user = {
        email = "angelurano00@gmail.com";
        name = "Angel";
      };
      alias = {
        branches = "log --oneline --graph --decorate --all --color=always";
      };
      init = {
        defaultBranch = "main";
      };
      branch.sort = "-committerdate";
      diff = {
        algorithm = "histogram";
        colorMoved = "default";
      };
      merge.conflictStyle = "zdiff3";
      rerere.enabled = true;
      fetch.prune = true;
      push.autoSetupRemote = true;
      pull.rebase = true;
      rebase.autoStash = true;
      color.ui = "auto";
      core.pager = "cat";
    };
    ignores = [
      ".direnv"
      ".devenv"

      ".pre-commit-config.yaml"

      ".envrc"
      "flake.nix"
      "flake.lock"
      "devenv.nix"
      "devenv.lock"
      "devenv.yaml"
      # git add --intent-to-add -f flake.nix flake.lock && \
      # git update-index --assume-unchanged flake.nix flake.lock
    ];
  };

  programs.delta = {
    enable = true;
    enableGitIntegration = true;
    options = {
      paging = "never";
      line-numbers = true;
      syntax-theme = "1337";
    };
  };

  programs.gh = {
    enable = true;
    gitCredentialHelper = {
      enable = true;
    };
  };
}
