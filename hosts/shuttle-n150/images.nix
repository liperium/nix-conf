# Container image references pinned by digest, from ./images.json.
#   images.unifi  ->  "docker.io/jacobalberty/unifi:latest@sha256:…"
# The tag is informational (what `nix run .#update` follows); the digest decides.
# Update: `nix run .#update` (flake inputs + images), review `git diff`, rebuild.
{ lib }:
lib.mapAttrs (_: i: "${i.image}:${i.track}@${i.digest}") (lib.importJSON ./images.json)
