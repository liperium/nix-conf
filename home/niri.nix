{ ... }:

{
  imports = [
    ./desktop.nix
    ./niri/default.nix
    ./ssh.nix
  ];

  dconf.settings = {
    "org/gnome/desktop/interface" = {
      color-scheme = "prefer-dark";
    };
  };
}
