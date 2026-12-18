{
  description = "Dotfiles";

  inputs = {
    # Track the nixpkgs-unstable *channel* rather than the repository's default
    # branch. An unpinned github:nixos/nixpkgs resolves to master, which carries
    # the same package versions but is not a channel: the channel branch only
    # advances once Hydra has built and cached a jobset, so substitutes exist
    # instead of every closure being rebuilt locally.
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    # codebase-memory-mcp alone comes from this pin, so bumping the package
    # does not move the main nixpkgs lock (and every package with it).
    nixpkgs-codebase-memory.url =
      "github:nixos/nixpkgs/1e69be93f90631933f1b6cb823bc985c152d2575";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, nixpkgs-codebase-memory, home-manager, flake-utils, ... }:
    let
      # The same nixpkgs, re-imported to permit the unfree packages opted into
      # by name. Modules receive this as `unstable`; it is no longer a newer
      # nixpkgs than `pkgs`, only a less restrictive one.
      unfreePkgs = system:
        import nixpkgs {
          inherit system;
          config.allowUnfreePredicate = pkg:
            builtins.elem (nixpkgs.lib.getName pkg) [ "copilot.vim" ];
        };
      archSystem = "x86_64-linux";
      archPkgs = nixpkgs.legacyPackages.${archSystem};
      archUnstable = unfreePkgs archSystem;
    in {
      # The Linux-personal target deliberately starts small.  It must remain
      # independent of the pass-backed and work-only macOS configuration below.
      homeConfigurations.arch = home-manager.lib.homeManagerConfiguration {
        pkgs = archPkgs;
        extraSpecialArgs = {
          isWork = false;
          unstable = archUnstable;
          codebase-memory-mcp =
            nixpkgs-codebase-memory.legacyPackages.${archSystem}.codebase-memory-mcp;
        };
        modules = [
          ./arch.nix
          ./claude/claude.nix
          ./codex/codex.nix
          ./fish/fish.nix
          ./git/git.nix
          ./i3/i3.nix
          ./nvim/nvim.nix
        ];
      };
    } // flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
        unstable = unfreePkgs system;
        luarcJsonContent = builtins.toJSON {
          diagnostics.globals = [ "vim" ];
          workspace = {
            ignoreDir = [ ".direnv" ".git" ];
            library =
              [ "${pkgs.neovim}/share/nvim/runtime" "$HOME/.config/nvim" ];
          };
        };
      in {
        packages.homeConfigurations."petter.friberg" =
          home-manager.lib.homeManagerConfiguration {
            inherit pkgs;
            extraSpecialArgs = {
              unstable = unstable;
              codebase-memory-mcp =
                nixpkgs-codebase-memory.legacyPackages.${system}.codebase-memory-mcp;
              isWork = true;
            };
            modules = [
              ./darwin.nix
              ./claude/claude.nix
              ./codex/codex.nix
              ./fish/fish.nix
              ./git/git.nix
              ./go-cache/go-cache.nix
              ./nix-gc/nix-gc.nix
              ./nvim/nvim.nix
            ];
          };
        devShell = pkgs.mkShell {
          buildInputs = [
            pkgs.lua-language-server
            pkgs.nodejs # Runtime pyright executes on
            pkgs.python3 # Interpreter uv builds the tool environment against
            pkgs.stylua # Formatter for Lua code
            pkgs.uv
          ];
          # ruff and pyright come from pyproject.toml, which is also where their
          # configuration lives, so there is one pinned version of each rather
          # than a nixpkgs copy and a locked copy that drift. Editor LSPs resolve
          # them by name, hence the venv on PATH.
          shellHook = ''
            echo '${luarcJsonContent}' > ./.luarc.json
            uv sync --quiet
            PATH="$PWD/.venv/bin:$PATH"
          '';
        };
      });
}
