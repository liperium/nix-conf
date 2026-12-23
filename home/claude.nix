{
  config,
  pkgs,
  lib,
  inputs,
  system,
  ...
}:

let
  # Read-only commands safe to run without a permission prompt, everywhere.
  globalAllowPatterns = [
    "Bash(grep *)"
    "Bash(git status*)"
    "Bash(git diff*)"
    "Bash(git log*)"
    "Bash(ls *)"
    "Bash(find *)"
    "Bash(nix eval *)"
    "Bash(go test*)"
    "Bash(go build*)"
    "Bash(go vet*)"
    "Bash(journalctl *)"
    "Bash(bootctl list *)"
    "Bash(jenkins-get *)"
    "Bash(phab-queue*)"
  ];
  # Always prompt for these, even in auto mode (ask rules beat allow rules and the classifier).
  globalAskPatterns = [
    "Bash(tsh)"
    "Bash(tsh *)"
  ];
  # Catches tsh anywhere in the command (nix-shell --run, bash -c, pipes...). Word match,
  # so it over-matches e.g. `echo tsh`; that only costs an extra prompt.
  askTshHook = pkgs.writeShellScript "claude-ask-tsh" ''
    if ${pkgs.jq}/bin/jq -r '.tool_input.command // ""' | ${pkgs.gnugrep}/bin/grep -qw tsh; then
      echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"tsh command: always ask"}}'
    fi
  '';
  # MapGears team skills (phabricator, clickup, ... plugins), with their helpers (jenkins-get,
  # phab-queue, arc-checkout, clickup-api) and token-guard hooks, come from the agent-skills
  # marketplace. Claude reads a dedicated checkout that agent-skills-sync keeps on origin/master
  # (hourly), so the dev clone in ~/Programming/MapGears/agent-skills can sit on any branch.
  # To try a branch: claude --plugin-dir ~/Programming/MapGears/agent-skills/<plugin>
  agentSkillsDir = "${config.home.homeDirectory}/.local/share/claude/agent-skills";
  agentSkillsRepo = "ssh://git@proj.mapgears.com/source/agent-skills.git";
  mapgearsMarketplace = {
    source = {
      source = "directory";
      path = agentSkillsDir;
    };
  };
  agentSkillsStamp = "${config.home.homeDirectory}/.local/state/agent-skills-sync/last-success";
  # Succeeds only if the git server answers. Offline (no wifi, VPN down...) is not a sync problem,
  # so nothing below warns about it.
  agentSkillsReachable = pkgs.writeShellScript "agent-skills-reachable" ''
    ${pkgs.coreutils}/bin/timeout 3 ${pkgs.runtimeShell} -c '</dev/tcp/proj.mapgears.com/22' 2>/dev/null
  '';
  # Clone/reset the checkout to origin/master, then enable every plugin its marketplace.json
  # lists, so new team plugins show up without touching this file.
  agentSkillsSync = pkgs.writeShellApplication {
    name = "agent-skills-sync";
    runtimeInputs = [
      pkgs.git
      pkgs.openssh
      pkgs.jq
      pkgs.coreutils
    ];
    text = ''
      dir=${lib.escapeShellArg agentSkillsDir}
      if ! ${agentSkillsReachable}; then
        echo "proj.mapgears.com unreachable, skipping sync"
        exit 0
      fi
      # Fail instead of hanging on a passphrase/host-key prompt (no TTY under systemd).
      export GIT_SSH_COMMAND="ssh -o BatchMode=yes"
      if [ ! -d "$dir/.git" ]; then
        mkdir -p "$(dirname "$dir")"
        git clone --branch master ${agentSkillsRepo} "$dir"
      fi
      git -C "$dir" fetch --prune origin master
      git -C "$dir" checkout -q -B master origin/master
      git -C "$dir" reset -q --hard origin/master
      git -C "$dir" clean -qfd

      settings="$HOME/.claude/settings.json"
      mkdir -p "$HOME/.claude"
      [ -f "$settings" ] || echo '{}' > "$settings"
      plugins=$(jq '[.plugins[].name | {key: "\(.)@mapgears", value: true}] | from_entries' \
        "$dir/.claude-plugin/marketplace.json")
      jq --argjson p "$plugins" '.enabledPlugins = ((.enabledPlugins // {}) + $p)' \
        "$settings" > "$settings.tmp"
      if cmp -s "$settings" "$settings.tmp"; then rm "$settings.tmp"; else mv "$settings.tmp" "$settings"; fi

      mkdir -p "$(dirname ${lib.escapeShellArg agentSkillsStamp})"
      touch ${lib.escapeShellArg agentSkillsStamp}
    '';
  };
  # Run by systemd when the sync fails. Checks the network again in case it dropped mid-sync.
  agentSkillsNotify = pkgs.writeShellScript "agent-skills-sync-notify" ''
    ${agentSkillsReachable} || exit 0
    ${pkgs.libnotify}/bin/notify-send -a "Claude plugins" "MapGears plugin sync failed" \
      "Claude keeps using the last synced version. See: journalctl --user -u agent-skills-sync" || true
  '';
  # SessionStart hook: warn when the last successful sync is over 3 hours old.
  agentSkillsStaleHook = pkgs.writeShellScript "claude-agent-skills-stale" ''
    now=$(${pkgs.coreutils}/bin/date +%s)
    last=$(${pkgs.coreutils}/bin/stat -c %Y ${lib.escapeShellArg agentSkillsStamp} 2>/dev/null || echo 0)
    age=$(( (now - last) / 3600 ))
    [ "$age" -ge 3 ] || exit 0
    ${agentSkillsReachable} || exit 0
    if [ "$last" -eq 0 ]; then when="never synced"; else when="last synced ''${age}h ago"; fi
    echo "{\"systemMessage\":\"MapGears plugins may be outdated ($when). Run agent-skills-sync, then restart Claude.\"}"
  '';
  staticClaudeMd = pkgs.writeText "claude-md-header" ''
    # User-level Claude Instructions

    ## Running Code and CLI Tools

    This is a NixOS system: run interpreters and tools (python3, node, cargo, pip, etc.) through Nix,
    not directly. Binaries only exist in PATH if declared in the NixOS configuration.

    - One-off commands: `nix-shell -p <package> --run "<command>"`
    - Projects: use the project's devenv or `flake.nix` devShell (`nix develop -c <command>`); where
      `.envrc` is active, run commands normally after `direnv allow`.
    - Never start a full system closure build (`nixos-rebuild switch/build`, or building a host's
      `system.build.toplevel`) without asking first. Build only the specific package/flake output
      you need; deploys are the user's call.
    - Claude Code / MCP / plugin config lives declaratively in `~/nix-conf` (see `home/claude.nix`).
      Prefer editing that config over imperative `claude mcp add/remove` or plugin install/uninstall
      commands, then ask the user to rebuild.

    ## Planning

    For a change touching 3+ files or a new feature area, share a short plan (files to touch, order
    of work, how you'll verify) and wait for approval before editing.

    ## Verification

    Don't declare a fix done from reading code alone. Show the command you ran and its real output.
    If you can't verify something (e.g. it needs a GUI or a browser), say UNVERIFIED explicitly.

    ## Debugging Discipline

    Before proposing a fix for an environment/config issue, confirm the actual state (filesystem
    type, hardware, existing entries) instead of assuming a default.

    ## Notes and Docs

    Every note or doc the user asks for goes in `~/Documents/Notes` (a tolaria vault), never in
    `~/Documents/Nextcloud/MapGears`. Start each note with YAML frontmatter (`type: Reference`,
    `status: Reference`, and `belongs_to`), then a `# <Title>` line. Set `belongs_to` by subject:
    `"[[MapGears]]"` for MapGears work, `"[[Doctorat]]"` for PhD work (papers, experiments, speech
    research); for anything else, use the value similar notes in the vault have. For the Python 3.14
    migration, `tracking-python.md` (state), `tracking-python-log.md` (history) and `workflow-python314.md` in
    that folder are canonical; the
    Nextcloud copies are stale.
  '';

  realClaude = inputs.claude-code.packages.${system}.default;
  claudeWrapped = pkgs.symlinkJoin {
    name = "claude-with-plugins";
    paths = [ realClaude ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    # --suffix, not --prefix: fallbacks only, so a project's devenv/direnv
    # python and node still win inside Claude's shell. No LD_LIBRARY_PATH —
    # it leaked into project envs (glibc mismatches) and only mempalace/graphify
    # needed it.
    postBuild = ''
      wrapProgram $out/bin/claude \
        --suffix PATH : ${pkgs.nodejs}/bin \
        --suffix PATH : ${pkgs.python3}/bin
    '';
  };
in
{
  home.packages = [
    claudeWrapped
    pkgs.unstable.uv
    agentSkillsSync
  ];
  # Plugin helpers (arc-checkout, phab-queue...) in the user's own shell too, not just Claude's.
  home.sessionPath = [ "${agentSkillsDir}/phabricator/bin" ];

  systemd.user.services.agent-skills-sync = {
    Unit = {
      Description = "Keep the MapGears agent-skills checkout on origin/master";
      OnFailure = [ "agent-skills-sync-notify.service" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${agentSkillsSync}/bin/agent-skills-sync";
    };
  };
  systemd.user.services.agent-skills-sync-notify = {
    Unit.Description = "Notify that the agent-skills sync failed";
    Service = {
      Type = "oneshot";
      ExecStart = "${agentSkillsNotify}";
    };
  };
  systemd.user.timers.agent-skills-sync = {
    Unit.Description = "Hourly agent-skills sync";
    Timer = {
      OnStartupSec = "1min";
      OnUnitActiveSec = "1h";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };

  # Sync CLAUDE.md: write static header
  home.activation.syncClaudeMd = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p "$HOME/.claude"
    $DRY_RUN_CMD cp ${staticClaudeMd} "$HOME/.claude/CLAUDE.md"
    $DRY_RUN_CMD chmod u+w "$HOME/.claude/CLAUDE.md"
  '';

  # Merge the read-only allowlist into ~/.claude/settings.json without touching anything else in it
  home.activation.mergeClaudeAllowlist = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    SETTINGS="$HOME/.claude/settings.json"
    mkdir -p "$HOME/.claude"
    [ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
    ${pkgs.jq}/bin/jq \
      --argjson allow '${builtins.toJSON globalAllowPatterns}' \
      --argjson ask '${builtins.toJSON globalAskPatterns}' \
      --argjson mkt '${builtins.toJSON mapgearsMarketplace}' \
      '.permissions.allow = ((.permissions.allow // []) + $allow | map(select(startswith("Bash(rtk ") | not)) | unique)
       | .permissions.ask = ((.permissions.ask // []) + $ask | unique)
       | .extraKnownMarketplaces.mapgears = $mkt
       | .hooks.PreToolUse = ([(.hooks.PreToolUse // [])[] | select(tostring | test("claude-ask-tsh|claude-guard-jenkins") | not)]
           + [{matcher: "Bash", hooks: [{type: "command", command: "${askTshHook}"}]}])
       | .hooks.SessionStart = ([(.hooks.SessionStart // [])[] | select(tostring | test("claude-agent-skills-stale") | not)]
           + [{matcher: "startup|resume", hooks: [{type: "command", command: "${agentSkillsStaleHook}", timeout: 10}]}])' \
      "$SETTINGS" > "$SETTINGS.tmp" && mv "$SETTINGS.tmp" "$SETTINGS"
  '';
}
