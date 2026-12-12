# Helix everywhere (every host, liperium and root). Work-language servers
# (Python, TS/Vue, ...) live in ./dev.nix, imported by desktop hosts only.
# Theme: helix's built-in catppuccin_mocha, made transparent below. Not catppuccin.helix's
# catppuccin-mocha: root and console-only hosts don't get the catppuccin module, so it'd be missing.
{ lib, pkgs, ... }:

{
  programs.helix = {
    enable = true;
    defaultEditor = true;

    # catppuccin_mocha minus the background, so foot's alpha shows through.
    themes.catppuccin-mocha-transparent = {
      inherits = "catppuccin_mocha";
      "ui.background" = {
        fg = "text";
      };
    };
    settings.theme = lib.mkForce "catppuccin-mocha-transparent";

    settings.editor = {
      line-number = "relative";
      cursorline = true;
      color-modes = true;
      bufferline = "multiple";
      # Show dotfiles (.envrc, .github, ...); .gitignore is still respected.
      file-picker.hidden = false;
      # Diagnostics next to the code instead of only in the gutter.
      end-of-line-diagnostics = "hint";
      inline-diagnostics.cursor-line = "warning";
      cursor-shape = {
        insert = "bar";
        normal = "block";
        select = "underline";
      };
      indent-guides.render = true;
    };

    languages.language = [
      {
        name = "rust";
        auto-format = true;
        formatter.command = "rustfmt";
      }
      {
        name = "nix";
        auto-format = true;
        formatter.command = "nixfmt";
      }
      {
        name = "bash";
        auto-format = true;
        formatter.command = "shfmt";
      }
      # Go: gopls formats (gofmt rules) on its own, no formatter needed.
      {
        name = "go";
        auto-format = true;
      }
    ];

    # On hx's PATH only (appended, so a project's devenv/direnv tools win).
    extraPackages = with pkgs; [
      # Language servers
      rust-analyzer
      bash-language-server
      gopls
      taplo # toml
      yaml-language-server
      nil # nix

      # Formatters
      rustfmt
      nixfmt
      shfmt
    ];
  };

  home.packages = [ pkgs.wl-clipboard ];
}
