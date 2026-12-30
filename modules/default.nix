{
  config,
  pkgs,
  lib,
  inputs,
  ...
}:
let
  # The fish prompt (tide) for every user, applied by programs.fish.interactiveShellInit below.
  tideConfigure = lib.concatStringsSep " " [
    "tide configure --auto"
    "--style=Lean"
    "--prompt_colors='True color'"
    "--show_time='24-hour format'"
    "--lean_prompt_height='Two lines'"
    "--prompt_connection=Solid"
    "--prompt_connection_andor_frame_color=Dark"
    "--prompt_spacing=Compact"
    "--icons='Many icons'"
    "--transient=Yes"
  ];

  # `nhi` = nh with iets (https://github.com/numtide/iets), a Rust Nix client that evaluates these
  # hosts ~5x faster. It is young, so it only stands in for `nix` here; what it can't do it hands
  # to the real Nix, and plain `nh` never touches it. Update: version + hash from the GitHub release.
  nhi =
    let
      version = "0.5.1";
      iets = pkgs.fetchurl {
        url = "https://github.com/numtide/iets/releases/download/v${version}/iets-${version}-x86_64-linux";
        hash = "sha256-f/MX2xKYerRz9I/5vSpd/04HAKAzjzOJ4AgrPFCER9c=";
      };
      # iets acts as the command it is called as
      ietsAsNix = pkgs.runCommand "iets-as-nix-${version}" { } "install -Dm755 ${iets} $out/bin/nix";
    in
    pkgs.writeShellScriptBin "nhi" ''
      export PATH=${ietsAsNix}/bin:$PATH
      exec ${lib.getExe pkgs.nh} "$@"
    '';
in
{
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 7d";
  };
  # Keep flake input sources (incl. nested ones) alive across GC, otherwise the
  # next rebuild re-downloads every nixpkgs tarball (~1 min).
  # Private git+ssh and local path: inputs are skipped: hosts that don't use them
  # may lack access (or the directory), and inputs are otherwise fetched lazily.
  system.extraDependencies =
    let
      lock = (builtins.fromJSON (builtins.readFile "${inputs.self}/flake.lock")).nodes;
      isHostSpecific =
        n:
        builtins.elem (lock.${lock.root.inputs.${n}}.locked.type or "") [
          "git"
          "path"
        ];
      public = lib.filterAttrs (n: _: !isHostSpecific n) (removeAttrs inputs [ "self" ]);
      collect = i: [ i.outPath ] ++ lib.concatMap collect (lib.attrValues (i.inputs or { }));
    in
    lib.unique (lib.concatMap collect (lib.attrValues public));
  # Dedupe on a nightly timer (03:45) instead of on every store write, which adds disk I/O to
  # every build and stalls the desktop on a busy disk.
  nix.optimise.automatic = true;
  nix.settings.download-buffer-size = 524288000;
  nix.settings.accept-flake-config = true;
  # Here rather than in flake.nix's nixConfig, which iets (`nhi`) ignores.
  nix.settings.extra-substituters = [
    "https://noctalia.cachix.org"
    "https://nix-community.cachix.org"
    "https://claude-code.cachix.org"
  ];
  nix.settings.extra-trusted-public-keys = [
    "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    "claude-code.cachix.org-1:YeXf2aNu7UTX8Vwrze0za1WEDS+4DuI2kVeWEE4fsRk="
  ];

  # Read-only fine-grained GitHub token (Contents: read on the private flake inputs only), so
  # `github:liperium/...` inputs fetch without any SSH key. One line: `access-tokens = github.com=...`.
  # `!include` skips the file if it's missing (first activation, before sops installs it).
  sops.secrets.nix-access-tokens = {
    sopsFile = ./secrets/nix-access-tokens;
    format = "binary";
    mode = "0440";
    group = "wheel"; # root + liperium (nix runs as both: sudo rebuilds, plain `nix eval`)
  };
  nix.extraOptions = ''
    !include ${config.sops.secrets.nix-access-tokens.path}
  '';

  # Enable networking
  networking = {
    firewall.enable = lib.mkDefault false;
    networkmanager.enable = true;
  };

  # Set your time zone.
  time.timeZone = "America/Montreal";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_CA.UTF-8";
  i18n.extraLocales = [ "fr_CA.UTF-8/UTF-8" ];
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_CA.UTF-8";
    LC_IDENTIFICATION = "en_CA.UTF-8";
    LC_MEASUREMENT = "en_CA.UTF-8";
    LC_MONETARY = "en_CA.UTF-8";
    LC_NAME = "en_CA.UTF-8";
    LC_NUMERIC = "en_CA.UTF-8";
    LC_PAPER = "en_CA.UTF-8";
    LC_TELEPHONE = "en_CA.UTF-8";
    LC_TIME = "en_CA.UTF-8";
  };

  # Enables microcode updates
  hardware.enableRedistributableFirmware = true;
  nix.settings.trusted-users = [
    "root"
    "liperium"
  ];

  users.users.liperium = {
    isNormalUser = true;
    description = "Mattys Gervais";
    extraGroups = [
      "networkmanager"
      "wheel"
      "video"
      "audio"
    ];
    openssh.authorizedKeys.keys = [
      # Shared user key of the desktops (battleship, frigate). Passphrase-protected; never
      # stored on shuttle (see home/ssh.nix).
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPaXteVeooXltzsHdBDfjwBzqLV+NGcNJ3O25ZbmIKdL liperium-desktops"
    ];
  };

  nixpkgs.config.allowUnfree = true;

  environment.systemPackages = with pkgs; [
    util-linux
    #lshw # Debugging nvidia prime
    #libva-utils # Debugging vaapi
    gcc
    tree

    # Utils
    nh # Better nixos manager
    nhi # nh with the faster iets evaluator
    btop
    #ranger
    yazi # more features, preview, etc
    zoxide
    jq
    yq-go
    ripgrep
    fd
    bat
    eza
    delta
    xh
    fx
    dust
    duf
    procs
    tealdeer
    hyperfine
    choose
    sd
    watchexec
    lnav
    mtr
    doggo

    # Networking - Basics
    wget
    curl
    dig

    # Helix
    helix

    lsd # Better ls
    sops # Secret encryption/decryption

    #Terminal
    any-nix-shell

    # Fish plugins
    fishPlugins.z
    fishPlugins.tide
    fishPlugins.done
    fishPlugins.forgit
    fishPlugins.fzf
    fzf
  ];
  programs.git = {
    enable = true;
    lfs.enable = true;
    config = {
      init = {
        defaultBranch = "main";
      };
      user.email = "mattysgervais@gmail.com";
      user.name = "Mattys Gervais";

      fetch = {
        prune = "true";
        auto = 1;
      };
      submodule.recurse = true;
      url = {
        "git@github.com:liperium/" = {
          insteadOf = "https://github.com/liperium/";
        };
      };

    };
  };

  environment.variables.EDITOR = "hx";

  # fish is the login shell; bash stays installed, so `bash script.sh` / shebang scripts still work.
  programs.fish.enable = true;
  # Translate the NixOS shell init to fish at build time instead of replaying it
  # through bash (foreign-env) on every shell start (~28 ms).
  programs.fish.useBabelfish = true;
  # Hook script is static: generate it at build time instead of on every start.
  programs.fish.interactiveShellInit = ''
    source ${
      pkgs.runCommand "any-nix-shell-hook.fish" { }
        "${pkgs.any-nix-shell}/bin/any-nix-shell fish --info-right > $out"
    }
    set fish_greeting # Disables shell greeting

    # tide keeps its config in per-user universal variables, written by `tide configure`; the
    # Nix package never fires tide's install event, so a user who never ran it (root, a fresh
    # host) gets a broken prompt. The prompt is defined here instead: every user re-runs
    # `tide configure` whenever these flags change (hash stored in a universal variable).
    # Change the prompt by editing the flags; a manual `tide configure` lasts until they change.
    if test "$__nix_tide_config" != ${builtins.hashString "sha256" tideConfigure}
      ${tideConfigure} >/dev/null
      set -U __nix_tide_config ${builtins.hashString "sha256" tideConfigure}
    end
  '';
  programs.fish.shellAliases = {
    ll = "lsd -l";
    ls = "lsd";
  };

  users.defaultUserShell = pkgs.fish;

  # Key-only SSH everywhere (keys: users.users.liperium.openssh.authorizedKeys above).
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
  };

  # Root holds no SSH keys: `sudo nixos-rebuild` fetches the private git+ssh flake inputs
  # through the invoking user's agent (local on desktops, forwarded with `ssh shuttle`).
  security.sudo.extraConfig = ''
    Defaults:root,%wheel env_keep+=SSH_AUTH_SOCK
  '';

  nixpkgs.overlays = [
    (final: _: {
      # this allows you to access `pkgs.unstable` anywhere in your config
      unstable = import inputs.nixpkgs-unstable {
        inherit (final.stdenv.hostPlatform) system;
        inherit (final) config;
      };
    })
  ];

  # SOPS
  sops.defaultSopsFile = ./secrets/secrets.yaml;
  sops.defaultSopsFormat = "yaml";
  # Each host decrypts with its SSH host key (recipients in .sops.yaml). These host keys are
  # sops identities now: never regenerate them; on reinstall restore them or re-key with
  # `sops updatekeys` using the personal key.
  # The personal key (~/.config/sops/age/keys.txt) is for editing on the desktops only; hosts
  # don't use it.
  sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
  #sops.secrets.example-key = { };

}
