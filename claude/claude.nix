{ pkgs, lib, unstable, ... }:
let
  # MCP binary from nixpkgs-unstable; tracks the channel on `nix flake update`.
  # Provides only the executable -- the discovery hook + skill are wired below.
  # Do NOT run `codebase-memory-mcp install`/`update`: it mutates ~/.claude
  # (hooks, skills) which this flake owns and would revert.
  inherit (unstable) codebase-memory-mcp;

  # Skills that are also linked under rules/ (same file), so a session outside
  # an agent that preloads them still gets each by path.
  testSkills = [ "test" "golang-test" "pytest" "vitest" "jest" ];
in {
  # npx, for `ccusage` (statusline session-spend reporting) -- no first-party
  # `claude usage` CLI exists yet.
  home.packages = [ pkgs.nodejs ];

  # Each directory maps to one Claude Code loading mechanism, so where a file
  # lives is the whole decision -- no list to keep in sync:
  #   rules/    always in context for a session that touches a matching file
  #             (each carries `paths:` frontmatter; without it a rule loads
  #             unconditionally, which is what CLAUDE.md is for)
  #   skills/   loaded only when invoked or when Claude judges it relevant
  #   agents/   dispatchable in their own context via the Agent tool
  #   commands/ slash commands
  #
  # `recursive = true` links each file individually instead of the directory, so
  # hand-installed entries under these paths survive activation. Load-bearing, not
  # tidiness: `sentry cli setup` writes ~/.claude/skills/sentry-cli/ and rewrites it
  # on every `sentry cli upgrade`. A plain directory source would replace the whole
  # skills directory and take it with it. Do not adopt such a skill into this repo --
  # nix would then fight the tool that generates it (see codebase-memory-mcp above).
  home.file = {
    ".claude/CLAUDE.md".source = ./CLAUDE.md;
    ".claude/rules" = {
      source = ./rules;
      recursive = true;
    };
    ".claude/skills" = {
      source = ./skills;
      recursive = true;
    };
    ".claude/agents" = {
      source = ./agents;
      recursive = true;
    };
    ".claude/commands" = {
      source = ./commands;
      recursive = true;
    };
  } // lib.listToAttrs (map (name: {
    name = ".claude/rules/${name}.md";
    value.source = ./skills/${name}/SKILL.md;
  }) testSkills);

  # Deploy hooks as executable copies (Nix store is read-only)
  home.activation.claudeHooks = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p "$HOME/.claude/hooks"
    install -m 755 ${
      ./hooks/cbm-code-discovery-gate
    } "$HOME/.claude/hooks/cbm-code-discovery-gate"
    install -m 755 ${
      ./hooks/cbm-session-reminder
    } "$HOME/.claude/hooks/cbm-session-reminder"
    # Imported by the hooks in this directory, which Python resolves from the
    # running script's own directory. Not executable: nothing runs it directly.
    install -m 644 ${./hooks/shellwords.py} "$HOME/.claude/hooks/shellwords.py"
    # gcloud-command-gate is named in settings.json but not shipped here: it is
    # linked into this directory by whatever owns the policy it enforces.
    install -m 755 ${
      ./hooks/commit-denylist-guard
    } "$HOME/.claude/hooks/commit-denylist-guard"
    install -m 755 ${
      ./hooks/log-assertion-check
    } "$HOME/.claude/hooks/log-assertion-check"
    install -m 755 ${
      ./hooks/toolchain-path-guard
    } "$HOME/.claude/hooks/toolchain-path-guard"
    install -m 755 ${
      ./hooks/git-local-path-guard
    } "$HOME/.claude/hooks/git-local-path-guard"
    install -m 755 ${
      ./hooks/gh-pr-body-guard
    } "$HOME/.claude/hooks/gh-pr-body-guard"
    install -m 755 ${
      ./hooks/protected-path-guard
    } "$HOME/.claude/hooks/protected-path-guard"
    install -m 755 ${
      ./hooks/plan-verified-guard
    } "$HOME/.claude/hooks/plan-verified-guard"
    install -m 755 ${
      ./hooks/plan-check-guard
    } "$HOME/.claude/hooks/plan-check-guard"
    install -m 755 ${
      ./hooks/edit-content-guard
    } "$HOME/.claude/hooks/edit-content-guard"
    install -m 755 ${
      ./hooks/format-after-edit
    } "$HOME/.claude/hooks/format-after-edit"
  '';

  # Status line script (referenced by settings.json statusLine.command)
  home.activation.claudeStatusLine = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    install -m 755 ${
      ./statusline-command.sh
    } "$HOME/.claude/statusline-command.sh"
  '';

  # Subagent status line script (referenced by settings.json subagentStatusLine.command)
  home.activation.claudeSubagentStatusLine = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    install -m 755 ${
      ./subagent-statusline.sh
    } "$HOME/.claude/subagent-statusline.sh"
  '';

  # Pin the MCP binary at the stable ~/.local/bin path that the MCP
  # registration (~/.claude.json) and the discovery hook both reference.
  home.activation.claudeCbmBinary = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p "$HOME/.local/bin"
    ln -sf ${codebase-memory-mcp}/bin/codebase-memory-mcp \
      "$HOME/.local/bin/codebase-memory-mcp"
  '';
}
