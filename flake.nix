{
  description = "angelurano's dotfiles configuration";

  nixConfig = {
    extra-substituters = [ "https://cache.numtide.com" ];
    extra-trusted-public-keys = [
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    ];
  };

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";

    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    llm-agents = {
      url = "github:numtide/llm-agents.nix";
    };

    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      # self,
      nixpkgs,
      home-manager,
      nixpkgs-unstable,
      llm-agents,
      nix-index-database,
      ...
    }@inputs:
    let
      system = "x86_64-linux";

      pkgs-unstable = import nixpkgs-unstable {
        inherit system;
        config.allowUnfree = true;
      };

      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
        overlays = [
          (final: prev: {
            unstable = pkgs-unstable;
            llm-pkgs = llm-agents.packages.${system};
          })
        ];
      };

      hm = home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        extraSpecialArgs = {
          inherit inputs;
        };

        modules = [
          nix-index-database.homeModules.nix-index

          ./home/home.nix
          {
            home.username = "angeldeb";
            home.homeDirectory = "/home/angeldeb";
            home.stateVersion = "26.05";
          }

          ./home/shell.nix
          ./home/zsh.nix
          ./home/git.nix
          ./home/nvim.nix
          ./home/node.nix
          ./home/ai.nix
        ];
      };

    in
    {
      homeConfigurations.angeldeb = hm;

      templates = {
        bun = {
          path = ./templates/bun;
          description = "Bun development environment (Devenv)";
        };
        c = {
          path = ./templates/c;
          description = "C development environment (Devenv)";
        };
        cpp = {
          path = ./templates/cpp;
          description = "C++ development environment (Devenv)";
        };
        python = {
          path = ./templates/python;
          description = "Python development environment (Devenv)";
        };
        node = {
          path = ./templates/node;
          description = "Node.js development environment (Devenv)";
        };
      };

      formatter.${system} = pkgs.nixfmt;
    };
}
