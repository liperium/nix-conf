# Private Claude skills, decrypted by sops and linked into ~/.claude/skills on every rebuild.
# Edit one with `sops modules/secrets/claude-skills/<skill>/<file>`; add new files to the list below.
{ lib, ... }:

let
  files = [
    "phd-paper/SKILL.md"
    "phd-paper/scripts/liara.sh"
  ];
  secretName = file: "claude-skills/${file}";
in
{
  sops.secrets = lib.listToAttrs (
    map (
      file:
      lib.nameValuePair (secretName file) {
        sopsFile = ../../secrets/claude-skills + "/${file}";
        format = "binary";
        owner = "liperium";
      }
    ) files
  );

  home-manager.users.liperium =
    hm:
    {
      home.file = lib.listToAttrs (
        map (
          file:
          lib.nameValuePair ".claude/skills/${file}" {
            source = hm.config.lib.file.mkOutOfStoreSymlink "/run/secrets/${secretName file}";
            force = true; # sops always wins over a local copy
          }
        ) files
      );
    };
}
