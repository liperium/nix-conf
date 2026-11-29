# Pinned Stash community scrapers/plugins and the Python they run with.
#
# Not passed through services.stash.{plugins,scrapers}: that option relinks only
# directories holding a .yml, which drops the shared scrapers/py_common package,
# and serves everything from the read-only store, while scrapers and plugins
# write config.ini / cache.json / logs next to themselves. Instead default.nix
# syncs these trees into writable dirs under /var/lib/stash on every start.
#
# To update: bump `rev`, set `hash = lib.fakeHash`, build, paste the real hash.
{ lib, pkgs }:
let
  communityScrapers = pkgs.fetchFromGitHub {
    owner = "stashapp";
    repo = "CommunityScrapers";
    rev = "93de7433ed438ea3583bb1e3c46367368507a25b"; # 2026-11-29
    hash = "sha256-eAJ4W5rVcuZF/mAgYt55pqREoWWPR5g0vVpyGmwnwE4=";
  };

  communityScripts = pkgs.fetchFromGitHub {
    owner = "stashapp";
    repo = "CommunityScripts";
    rev = "8a8855fbfdc953491e4fea9cb2fbdbc32d7ca647"; # 2026-11-29
    hash = "sha256-A0gQho+OKnyUODq12k6fsbZJplGNkwlwpGtVeYW2GQ8=";
  };

  # Plugin directories taken from CommunityScripts/plugins.
  enabledPlugins = [
    "sceneRename" # renames files to "Studio #Code - Title [Resolution].ext" on scene update
    "untagRedundantTags" # drops a parent tag when a more specific child tag is present
    "tagCopyPaste" # copy/paste buttons on tag fields
    "CommunityScriptsUILibrary" # UI dependency of tagCopyPaste
    "FileMonitor" # watches the library (incl. MeTube downloads) and scans new files
  ];

  # `stashapi`, used by most CommunityScripts plugins; not in nixpkgs.
  stashapp-tools = pkgs.python3Packages.buildPythonPackage rec {
    pname = "stashapp-tools";
    version = "0.2.59";
    pyproject = true;
    src = pkgs.fetchPypi {
      inherit pname version;
      hash = "sha256-Y52YueWHp8C2FsnJ01YMBkz4O2z4d7RBeCswWGr8SjY=";
    };
    build-system = [ pkgs.python3Packages.setuptools ];
    dependencies = [ pkgs.python3Packages.requests ];
    pythonImportsCheck = [ "stashapi" ];
  };
in
{
  # Must provide `python`: scraper and plugin .yml files exec it by that name.
  python = pkgs.python3.withPackages (ps: [
    ps.requests
    ps.lxml
    ps.beautifulsoup4
    ps.cloudscraper
    ps.pycountry
    ps.pillow
    ps.pycryptodome
    ps.watchdog # FileMonitor
    ps.schedule # FileMonitor
    ps.pyyaml # FileMonitor
    stashapp-tools
  ]);

  scrapers = "${communityScrapers}/scrapers";

  plugins = pkgs.runCommand "stash-community-plugins" { } ''
    mkdir -p $out
    ${lib.concatMapStringsSep "\n" (p: "cp -r ${communityScripts}/plugins/${p} $out/") enabledPlugins}
  '';
}
