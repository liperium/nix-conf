{ pkgs, lib, ... }:
{
  networking.firewall.allowedUDPPorts = [ 51820 ];
  networking.firewall.trustedInterfaces = [ "wg0" ];
  networking.nat.enable = true;
  networking.nat.externalInterface = "enp1s0";
  networking.nat.internalInterfaces = [ "wg0" ];
  sops.secrets."wireguard/privatekey" = {
    sopsFile = ../../../../modules/secrets/wg-privatekey;
    format = "binary";
    owner = "root";
  };
  networking.wireguard.interfaces = {
    # "wg0" is the network interface name. You can name the interface arbitrarily.
    wg0 = {
      # Determines the IP address and subnet of the server's end of the tunnel interface.
      ips = [ "10.100.0.1/24" ];

      # The port that WireGuard listens to. Must be accessible by the client.
      listenPort = 51820;

      # Clients' internet traffic is masqueraded by networking.nat above
      # (wg0 -> enp1s0). The old postSetup rule here targeted `end0`, an
      # interface this box doesn't have, so it never matched.

      # Path to the private key file.
      #
      # Note: The private key can also be included inline via the privateKey option,
      # but this makes the private key world-readable; thus, using privateKeyFile is
      # recommended.
      privateKeyFile = "/run/secrets/wireguard/privatekey";

      peers = [
        # List of allowed peers.
        {
          # Mattys Mobile          
          publicKey = "MuQSble61+N3axdIV6iqDTcbFQvtLkXRQ1h9R4Pug0s=";
          allowedIPs = [ "10.100.0.2/32" ];
        }
        {
          # Mattys Laptop 
          publicKey = "H33ZHf7AfxxRFZlHUmidwcf7YinHU3tLWuACl9Ag8iM=";
          allowedIPs = [ "10.100.0.3/32" ];
        }
        {
          # Marie Mobile
          publicKey = "N2TjOH0mHwg9v1tO20jwC8ehg4ro5uZaBezorvFYwTs=";
          allowedIPs = [ "10.100.0.4/32" ];
        }
        {
          # Marie Laptop
          publicKey = "Ie9j51MuX90K7WVLYkHo3Y2av5NLRZzcf1qJQ1zYhA0=";
          allowedIPs = [ "10.100.0.5/32" ];
        }
      ];
    };
  };
}
