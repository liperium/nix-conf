{ ... }:

# Desktops only. The shared user key (~/.ssh/id_ed25519) lives on battleship/frigate with a
# passphrase; the agent is GNOME Keyring's gcr-ssh-agent (services.gnome.gcr-ssh-agent).
# The server never stores it: hop there with agent forwarding when you need your identity.
{
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    matchBlocks = {
      "*" = {
        addKeysToAgent = "yes"; # passphrase once per session, then the agent holds it
      };
      shuttle = {
        host = "shuttle shuttle-n150";
        hostname = "192.168.1.10";
        forwardAgent = true; # git push to GitHub from shuttle uses the desktop's agent
      };
    };
  };
}
