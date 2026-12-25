# Mild undervolt and lower power limit for the RX 7800 XT, applied at boot by LACT.
#
# Game crashes, flicker or driver resets: raise voltage_offset by 10-20 mV (towards 0).
# These settings are read-only in the LACT window: change them here.
{
  # Unlocks voltage control in the driver (kernel parameter: needs a reboot).
  hardware.amdgpu.overdrive.enable = true;

  services.lact = {
    enable = true;
    settings = {
      version = 7; # config format of LACT 0.10; an older number makes it try to rewrite this file
      daemon = {
        log_level = "info"; # required
        admin_group = "wheel";
      };
      apply_settings_timer = 5;
      # <PCI id>-<subsystem id>-<slot>, see `lact cli list-gpus`.
      gpus."1002:747E-1458:2413-0000:03:00.0" = {
        voltage_offset = -50; # mV; stock is 0
        power_cap = 212.0; # W; the lowest this card allows, stock is 236
      };
    };
  };
}
