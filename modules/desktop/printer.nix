{
  config,
  pkgs,
  lib,
  ...
}:

{
  hardware.sane.enable = true;
  hardware.sane.extraBackends = [ pkgs.sane-airscan ];

  # GUI scanning app
  environment.systemPackages = with pkgs; [
    simple-scan # or gscan2pdf, or both
    kdePackages.skanlite
  ];

  users.users.liperium.extraGroups = [
    "scanner"
    "lp"
  ];

  # Individual Printer config. Not hardware.printers.ensurePrinters: that runs lpadmin in the
  # cups unit's postStart, so CUPS itself fails to start whenever the printer is off.
  # Here the printer is added once it is reachable (driverless setup has to query it); CUPS
  # keeps the queue after that.
  systemd.services.ensure-printers = {
    description = "Add the ET3958 printer to CUPS";
    after = [
      "network-online.target"
      "cups.socket"
      "cups.service"
    ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    path = [
      config.services.printing.package
      pkgs.netcat
    ];
    serviceConfig.Type = "oneshot";
    script = ''
      # mDNS name: its address changes (DHCP).
      host=EPSON1036A0.local
      uri=ipp://$host:631/ipp/print
      if [[ "$(lpstat -v ET3958 2>/dev/null)" != *"$uri" ]]; then
        if ! nc -z -w3 "$host" 631; then
          echo "ET3958 is unreachable (off, or not on the home LAN), will retry"
          exit 0
        fi
        lpadmin -p ET3958 -E -L Office -m everywhere -v "$uri"
      fi
      if [[ "$(LC_ALL=C lpstat -d)" != "system default destination: ET3958" ]]; then
        lpadmin -d ET3958
      fi
    '';
  };
  systemd.timers.ensure-printers = {
    wantedBy = [ "timers.target" ];
    timerConfig.OnCalendar = "*:0/10";
  };
  services.printing = {
    enable = true;
    drivers = [ ]; # empty if using pure IPP Everywhere / driverless
  };

  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };

}
