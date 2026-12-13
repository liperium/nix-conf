{ ... }:
{
  # One folder per service; each declares everything it needs.
  imports = [
    ./sites.nix
    ./caddy
    ./wireguard
    ./nextcloud
    ./collabora
    ./jellyfin
    ./vpn-namespace
    ./qbittorrent
    ./nzbget
    ./homer
    ./mtg-scraper
    ./mtg-deck-tool
    ./authelia
    ./ml-production-website
    ./countdown
    ./construct3-hoster
    ./invoice-ninja
    ./adguardhome
    ./unifi
    ./home-assistant
    ./ddclient
    ./uptime-kuma
    ./arr
    ./immich
    ./samba
    ./stirling-pdf
    ./convertx
    ./pufferpanel
    ./stash
    ./metube
    ./attic
    ./backup
  ];
}
