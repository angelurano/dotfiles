{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.packages = with pkgs; [
    llm-pkgs.mcp-remote
  ];

  programs.uv = {
    enable = true;
    tool = {
      packages = [
        "notebooklm-mcp-cli"
      ];
      # Removes any `uv tool` not listed above on `home-manager switch`.
      prune = true;
    };
  };

  programs.mcp = {
    enable = true;
    servers = {
      nixos = {
        command = lib.getExe pkgs.mcp-nixos;
      };

      playwright = {
        command = lib.getExe pkgs.playwright-mcp;
        args = [ "--headless" ];
      };

      context7 = {
        command = lib.getExe pkgs.context7-mcp;
      };

      notebooklm-mcp = {
        command = "${config.home.homeDirectory}/.local/bin/notebooklm-mcp";
      };

      notion = {
        url = "https://mcp.notion.com/mcp";
      };
    };
  };

  programs.antigravity-cli = {
    enable = true;
    package = pkgs.llm-pkgs.antigravity-cli;
    enableMcpIntegration = true;
    mutableSettings = false;
  };

  programs.opencode = {
    enable = true;
    package = pkgs.llm-pkgs.opencode;
    enableMcpIntegration = true;
    mutableSettings = false;
    extraPackages = [ pkgs.llm-pkgs.mcp-remote ];
    settings = {
      model = "opencode/deepseek-v4.1-flash-free";
      small_model = "opencode/mimo-v2.6-flash-free";

      mcp = {
        fetch = {
          type = "local";
          command = [ (lib.getExe pkgs.mcp-server-fetch) ];
        };
      };
    };
  };
}
