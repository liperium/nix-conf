{ config
, pkgs
, lib
, inputs
, ...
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
    categories = [ "Office" "Utility" ];
  };
in
{
  services.flatpak.enable = true; #Slack

  # Work identity (personal email stays the default) for repos under ~/Programming/MapGears,
  # or anywhere whose remote is a MapGears Phabricator (proj, proj2, ...; ssh or https).
  # A list is rendered after the attrset config in modules/default.nix, so these includeIf
  # sections come after [user] and override it.
  programs.git.config =
    let
      workIdentity = toString (pkgs.writeText "mapgears.gitconfig" ''
        [user]
        	email = mattys.gervais@mapgears.com
      '');
      conditions = [
        "gitdir:~/Programming/MapGears/"
        "hasconfig:remote.*.url:ssh://git@proj*.mapgears.com/**"
        "hasconfig:remote.*.url:git@proj*.mapgears.com:*/**" # scp-style: `**` alone stops at `/`
        "hasconfig:remote.*.url:https://proj*.mapgears.com/**"
      ];
    in
    [ { includeIf = lib.genAttrs conditions (_: { path = workIdentity; }); } ];

  environment.variables.TELEPORT_USER = "mgervais";
  environment.variables.TELEPORT_LOGIN = "mgervais";
  environment.variables.TELEPORT_PROXY = "tsh1.mapgears.com";
  environment.variables.JENKINS_USER = "mgervais";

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
    test -r ${config.sops.secrets."jenkins-api".path}; and set -gx JENKINS_API (string trim < ${config.sops.secrets."jenkins-api".path})
    test -r ${config.sops.secrets."clickup-api-token".path}; and set -gx CLICKUP_API_TOKEN (string trim < ${config.sops.secrets."clickup-api-token".path})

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
  '';

  users.users.liperium = {
    packages = with pkgs; [
      # General
      unstable.arcanist
      unstable.devenv
      teleport
      (callPackage ./arc-checkout.nix { arcanist = unstable.arcanist; })
      (callPackage ./phab-queue.nix { arcanist = unstable.arcanist; })

      inputs.evbuildnix.packages.${pkgs.stdenv.hostPlatform.system}.default

      khronos
      khronosDesktopItem
    ];
  };
}
