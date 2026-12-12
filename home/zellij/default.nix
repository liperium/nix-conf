# Only overrides: every other option and keybind follows zellij's defaults.
# Theme: catppuccin.zellij (global catppuccin module) sets it.
{ ... }:

{
  programs.zellij = {
    enable = true;
    settings = {
      # foot opens a new session per window: closing the window ends it
      # instead of leaving a detached session behind.
      on_force_close = "quit";
      show_startup_tips = false;
      show_release_notes = false;
    };
    # Unlock-first: zellij starts locked so its keys don't collide with
    # helix (Ctrl o, Ctrl s, ...). Ctrl g, then the mode key (p, t, s, ...).
    extraConfig = ''
      keybinds preset="unlock-first" {}
    '';
  };
}
