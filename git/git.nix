{ pkgs, lib, isWork ? false, ... }:
{
  # Work-only configuration and signing must not leak into a personal machine.
  xdg.configFile = lib.optionalAttrs isWork {
    "git/work".source = ./work.conf;
  };

  # Which directory tree counts as "work" is machine-local
  # (~/.config/git-work-gitdir, never committed) so that path never appears in
  # this public repo. Regenerates ~/.config/git/local-includes (included
  # unconditionally by programs.git.includes below) on every switch; absent or
  # empty pointer file -> empty output -> git treats the include as a no-op.
  home.activation = lib.optionalAttrs isWork {
    gitWorkGitdirInclude = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      GITDIR_FILE="$HOME/.config/git-work-gitdir"
      OUT="$HOME/.config/git/local-includes"
      mkdir -p "$(dirname "$OUT")"
      if [ -s "$GITDIR_FILE" ]; then
        printf '[includeIf "gitdir:%s"]\n\tpath = ~/.config/git/work\n' \
          "$(cat "$GITDIR_FILE")" > "$OUT"
      else
        : > "$OUT"
      fi
    '';
  };

  programs = {
    diff-so-fancy = { enableGitIntegration = true; };
    git = {
      enable = true;

      settings = {
        user = {
          name = "Petter Friberg";
          email = "3703560+flaeppe@users.noreply.github.com";
        };
        # Core
        init = { defaultBranch = "main"; };
        pager = { show = "bat"; };
        # Core -- UI
        color = { ui = "auto"; };
        # Core commands -- status
        status = { showStash = true; };
        # Core commands -- network
        push = { default = "simple"; };
        pull = { ff = "only"; };
        # A remote-tracking ref outlives the branch it tracks, so a branch deleted upstream
        # is indistinguishable from one still being worked on and reads as live forever.
        # Pruning is what turns it into `gone`, which is the only signal a squash merge
        # leaves behind.
        fetch = { prune = true; };
        # Core commands -- diff
        diff = {
          colorMoved = true;
          colorMovedWS = "allow-indentation-change";
        };
        # Core commands -- rebase
        rebase = {
          # Show stat output on rebase to show what changed
          stat = true;
          # Be more verbose than the default "ignore" about potentially
          # dropping data.
          missingCommitsCheck = "warn";
          # When using 'git rebase -i --exec "make test"' I want the
          # "make test" to run again on "git rebase --continue", the
          # default behaviour is to omit it.
          rescheduleFailedExec = true;
        };
        # Core commands -- [creating] objects
        commit = { verbose = true; };
        tag = { sort = "version:refname"; };
        alias = {
          up = "pull --rebase --autostash";
          slog = "log --pretty=oneline";
          local = "log origin..HEAD --pretty=oneline";
          lg =
            "log --color --graph --pretty=format:'%Cred%h%Creset -%C(yellow)%d%Creset %s %Cgreen(%cr) %C(bold blue)<%an>%Creset' --abbrev-commit";
          prcheck = ''
            !f() { if [ $# -lt 1 ]; then echo "Usage: git pr <id> [<remote>]  # assuming <remote>[=origin] is on GitHub"; else git checkout -q "$(git rev-parse --verify HEAD)" && git fetch -fv "''${2:-origin}" pull/"$1"/head:pr/"$1" && git checkout pr/"$1"; fi; }; f
          '';
        };

      };

      # Denylisted terms live in a machine-local file (~/.config/git-banned-words,
      # never committed): a list of them checked into this repo would be the leak
      # it exists to catch, in a new shape. Absent that file, both hooks no-op.
      hooks = {
        pre-commit = pkgs.writeShellScript "pre-commit" (builtins.readFile ./hooks/pre-commit);
        commit-msg = pkgs.writeShellScript "commit-msg" (builtins.readFile ./hooks/commit-msg);
        pre-push = pkgs.writeShellScript "pre-push" (builtins.readFile ./hooks/pre-push);
      };

      ignores = [
        ".DS_STORE"
        ".venv"
        ".tags"
        ".tags.lock"
        ".nvimlog"
        "_private/"
        # direnv, where local project configuration resides
        ".envrc"
        ".direnv/"
        # Directory specific ctags config
        ".ctags.d/"
        # Per-project fzf-lua file-picker excludes (fd/rg's git-independent
        # ignore convention); user-specific, never committed
        ".ignore"
        ".worktrees"
        # Local review session cache: review order, harvested findings, ship
        # artifacts. Every file in it is either regenerable from the PR or
        # already promoted into the suggestions PR, so it is never worth keeping.
        ".review/"
        # codebase-memory-mcp per-repo exclude (cbm ignores the global gitignore,
        # so .direnv must be re-excluded per repo); user-specific, never committed
        ".cbmignore"
        # Per-repo sqruff dialect. The editor picks the nearest .sqruff and falls
        # back to the shared one, so this is a local override of which SQL
        # dialect a repo is read as, not part of the repo's build.
        ".sqruff"
        # Marks a repo as one the Postgres language server should attach to, and
        # carries local database connection details; opt-in per machine.
        "postgres-language-server.jsonc"
        # Paths the review diff view hides on <Leader>rT, on top of test files;
        # gitignore syntax, one repo's own list, never part of its build.
        ".reviewignore"
        # Per-repo optimizer state (session prep notes, structural context);
        # machine-local, never part of any repo's build.
        ".me/"
      ];
    } // (if isWork then {
      signing = {
        key = "F188F74B056474E8";
        signByDefault = true;
      };
      # Unconditional include of a machine-local file whose *content* (the
      # includeIf stanza, keyed on the work-repo directory) is generated by
      # the gitWorkGitdirInclude activation script below -- git silently
      # ignores an include path that doesn't exist, so this is a no-op until
      # that script has run.
      includes = [{ path = "~/.config/git/local-includes"; }];
    } else {
      # Personal key, generated 2026-07-19 on this arch machine; UID matches
      # the GitHub-noreply email above so commits show as Verified.
      signing = {
        key = "241A4D1D445179C7";
        signByDefault = true;
      };
    });
  };
}
