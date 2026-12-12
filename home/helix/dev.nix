# Helix language servers for work (MapGears: darcee = Python, evvue = TS/Vue,
# jura-infra = Terraform, ...). Desktop hosts only; merged into ./default.nix.
{ pkgs, ... }:

let
  # Vue 3: TypeScript in .vue files goes through typescript-language-server
  # with Vue's tsserver plugin; vue-language-server handles templates.
  vueTsPlugin = "${pkgs.vue-language-server}/lib/language-tools/packages/language-server/node_modules/@vue/typescript-plugin";

  # Prettier from the project's own node_modules (evvue pins it); files in
  # projects without prettier are passed through unchanged instead of failing.
  prettierIfProject = pkgs.writeShellScript "prettier-if-project" ''
    file=$(${pkgs.coreutils}/bin/realpath -m -- "$1")
    dir=$(${pkgs.coreutils}/bin/dirname -- "$file")
    while [ "$dir" != / ]; do
      if [ -x "$dir/node_modules/.bin/prettier" ]; then
        exec "$dir/node_modules/.bin/prettier" --stdin-filepath "$file"
      fi
      dir=$(${pkgs.coreutils}/bin/dirname -- "$dir")
    done
    exec ${pkgs.coreutils}/bin/cat
  '';
  prettier = {
    command = "${prettierIfProject}";
    args = [ "%{buffer_name}" ];
  };
in
{
  programs.helix = {
    languages = {
      language-server = {
        ruff = {
          command = "ruff";
          args = [ "server" ];
        };
        basedpyright = {
          command = "basedpyright-langserver";
          args = [ "--stdio" ];
        };
        typescript-language-server.config.plugins = [
          {
            name = "@vue/typescript-plugin";
            location = vueTsPlugin;
            languages = [ "vue" ];
          }
        ];
        # Uses the project's eslint (and its eslint.config.*).
        eslint = {
          command = "vscode-eslint-language-server";
          args = [ "--stdio" ];
          config = {
            validate = "on";
            run = "onType";
            format = false;
            quiet = false;
            nodePath = "";
            rulesCustomizations = [ ];
            workingDirectory.mode = "auto";
            problems.shortenToSingleLine = false;
            codeActionOnSave = {
              enable = false;
              mode = "all";
            };
          };
        };
      };

      language = [
        # darcee is not ruff-formatted (2211 files would change): lint only,
        # never format on save. ruff reads the project's pyproject.toml.
        {
          name = "python";
          language-servers = [
            "basedpyright"
            "ruff"
          ];
          auto-format = false;
          rulers = [ 80 ];
        }
        {
          name = "typescript";
          language-servers = [
            "typescript-language-server"
            "eslint"
          ];
          formatter = prettier;
          auto-format = true;
        }
        {
          name = "javascript";
          language-servers = [
            "typescript-language-server"
            "eslint"
          ];
          formatter = prettier;
          auto-format = true;
        }
        {
          name = "vue";
          language-servers = [
            "typescript-language-server"
            "vuels"
            "eslint"
          ];
          formatter = prettier;
          auto-format = true;
        }
      ];
    };

    extraPackages = with pkgs; [
      basedpyright
      ruff # fallback; darcee's devenv puts its own first on PATH
      typescript-language-server
      vue-language-server
      vscode-langservers-extracted # json, css, html, eslint
      terraform-ls
      marksman # markdown
      dockerfile-language-server
    ];
  };
}
