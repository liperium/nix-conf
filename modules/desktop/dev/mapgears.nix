{
  config,
  pkgs,
  lib,
  inputs,
  ...
}:

let
  # Native-window build; add `liteBuild = true;` for the browser-only one.
  khronos = pkgs.callPackage ./khronos.nix { src = inputs.khronos-go; };

  khronosDesktopItem = pkgs.makeDesktopItem {
    name = "khronos";
    desktopName = "Khronos";
    comment = "Mapgears timesheet tracker";
    icon = "${inputs.khronos-go}/internal/icons/idle.png";
    # --open: a menu click shows the window, whether that starts khronos or
    # finds it already in the tray.
    exec = "${khronos}/bin/khronos --open";
    # The window's Wayland app_id / WM_CLASS, so it groups under this entry.
    startupWMClass = "khronos-go";
    terminal = false;
    categories = [
      "Office"
      "Utility"
    ];
  };
in
{
  imports = [
    inputs.nix-flatpak.nixosModules.nix-flatpak
    inputs.liperium-workstation.nixosModules.default
  ];

  # http://localhost:7717. "Workstation" in the menu starts it, nothing does at login.
  services.liperium-workstation.enable = true;
  # My own Claude sessions can ask it about their change, and start its checks.
  home-manager.users.liperium =
    { config, lib, ... }:
    {
      home.activation.addWorkstationMcp = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if ! ${pkgs.jq}/bin/jq -e '.mcpServers.workstation' "$HOME/.claude.json" >/dev/null 2>&1; then
          $DRY_RUN_CMD ${config.home.path}/bin/claude mcp add --transport http --scope user workstation http://localhost:7717/mcp || true
        fi
      '';
    };

  services.flatpak = {
    enable = true;
    packages = [ "com.slack.Slack" ];
  };

  # Work identity (personal email stays the default) for repos under ~/Programming/MapGears,
  # or anywhere whose remote is a MapGears Phabricator (proj, proj2, ...; ssh or https).
  # A list is rendered after the attrset config in modules/default.nix, so these includeIf
  # sections come after [user] and override it.
  programs.git.config =
    let
      workIdentity = toString (
        pkgs.writeText "mapgears.gitconfig" ''
          [user]
          	email = mattys.gervais@mapgears.com
        ''
      );
      conditions = [
        "gitdir:~/Programming/MapGears/"
        "hasconfig:remote.*.url:ssh://git@proj*.mapgears.com/**"
        "hasconfig:remote.*.url:git@proj*.mapgears.com:*/**" # scp-style: `**` alone stops at `/`
        "hasconfig:remote.*.url:https://proj*.mapgears.com/**"
      ];
    in
    [
      {
        includeIf = lib.genAttrs conditions (_: {
          path = workIdentity;
        });
      }
    ];

  environment.variables.TELEPORT_USER = "mgervais";
  environment.variables.TELEPORT_LOGIN = "mgervais";
  environment.variables.TELEPORT_PROXY = "tsh1.mapgears.com";
  environment.variables.JENKINS_USER = "mgervais";
  # The darcee checkout evouala-worktree makes its worktrees from (agent-skills, devtools).
  environment.variables.EVOUALA_DEV = "${config.users.users.liperium.home}/Programming/MapGears/darcee";

  sops.secrets."jenkins-api" = {
    sopsFile = ../../secrets/jenkins;
    format = "binary";
    owner = "liperium";
  };

  sops.secrets."clickup-api-token" = {
    sopsFile = ../../secrets/clickup;
    format = "binary";
    owner = "liperium";
  };

  programs.fish.interactiveShellInit = ''
    # Read at shell start: sops secrets only exist at runtime, not in the Nix store.
    test -r ${config.sops.secrets."jenkins-api".path}; and set -gx JENKINS_API (string trim < ${
      config.sops.secrets."jenkins-api".path
    })
    test -r ${
      config.sops.secrets."clickup-api-token".path
    }; and set -gx CLICKUP_API_TOKEN (string trim < ${config.sops.secrets."clickup-api-token".path})

    function tshssh
      set -l nodes (command tsh --proxy=tsh1.mapgears.com ls --format=names)
      or return $status

      if test (count $nodes) -gt 0
        set -l host (printf '%s\n' $nodes | ${pkgs.fzf}/bin/fzf)

        if test -n "$host"
          command tsh --proxy=tsh1.mapgears.com ssh "$host"
        end
      end
    end

    # Loads nix/completions/mx.fish once the devenv environment is active (direnv).
    function __mx_load --on-variable DEVENV_ROOT
      test -r "$DEVENV_ROOT/nix/completions/mx.fish"; and source $DEVENV_ROOT/nix/completions/mx.fish
    end
    # Already set when fish starts (tmux, devenv shell): the event won't fire.
    set -q DEVENV_ROOT; and __mx_load

    # Kubernetes: merge every cluster file dropped in ~/.kube (e.g. jura-dev.yaml) with the
    # default config, so new clusters only need their kubeconfig copied there.
    # (`set` tolerates globs with no match; other commands would error out.)
    set -l __kubeconfigs ~/.kube/config ~/.kube/*.yaml ~/.kube/*.yml
    set -gx KUBECONFIG (string join : $__kubeconfigs)
    abbr -a k kubectl
  '';

  users.users.liperium = {
    packages = with pkgs; [
      # General
      unstable.arcanist
      unstable.devenv
      teleport
      jq # arc-checkout / phab-queue (agent-skills phabricator plugin) need it on PATH

      inputs.evbuild.packages.${pkgs.stdenv.hostPlatform.system}.default

      khronos
      khronosDesktopItem

      # Kubernetes (OVH managed clusters, kubeconfigs in ~/.kube)
      kubectl
      kubernetes-helm
      kubectx # also provides kubens
      k9s
      argocd
    ];
  };
}
