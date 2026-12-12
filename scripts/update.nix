# `nix run .#update`: update flake inputs and the digest-pinned container images
# (hosts/shuttle-n150/images.json) together. Review `git diff`, then rebuild.
#   nix run .#update                 # flake inputs + images
#   nix run .#update -- --images     # images only
{ pkgs }:
pkgs.writeShellApplication {
  name = "update";
  runtimeInputs = with pkgs; [
    skopeo
    jq
    git
    coreutils
    nix
  ];
  text = ''
    root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
    images=$root/hosts/shuttle-n150/images.json
    [ -f "$images" ] || { echo "not in nix-conf (no $images)" >&2; exit 1; }

    if [ "''${1:-}" != --images ]; then
      echo "==> flake inputs"
      nix flake update --flake "$root"
    fi

    echo "==> container images"
    tmp=$(mktemp)
    cp "$images" "$tmp"
    changed=0
    for name in $(jq -r 'keys[]' "$images"); do
      img=$(jq -r --arg n "$name" '.[$n].image' "$images")
      track=$(jq -r --arg n "$name" '.[$n].track' "$images")
      env=$(jq -r --arg n "$name" '.[$n].versionEnv // ""' "$images")
      old_digest=$(jq -r --arg n "$name" '.[$n].digest' "$images")
      old_version=$(jq -r --arg n "$name" '.[$n].version' "$images")

      if ! info=$(skopeo inspect --no-tags --override-os linux --override-arch amd64 "docker://$img:$track"); then
        echo "  $name: could not query $img:$track, kept as is" >&2; continue
      fi
      digest=$(jq -r .Digest <<<"$info")
      version=$(jq -r --arg env "$env" '
        if $env != "" then ((.Env // [])[] | select(startswith($env + "=")) | sub("^[^=]*="; ""))
        else (.Labels["org.opencontainers.image.version"] // "") end' <<<"$info" | head -n1)

      if [ "$digest" != "$old_digest" ]; then
        changed=1
        echo "  $name: ''${old_version:-?} -> ''${version:-?}  ($track)"
        jq --arg n "$name" --arg d "$digest" --arg v "$version" \
          '.[$n].digest = $d | .[$n].version = $v' "$tmp" > "$tmp.new" && mv "$tmp.new" "$tmp"
      else
        echo "  $name: up to date (''${old_version})"
      fi
    done
    mv "$tmp" "$images"

    [ "$changed" = 1 ] && echo "Images changed: review with 'git diff', then rebuild." || true
  '';
}
