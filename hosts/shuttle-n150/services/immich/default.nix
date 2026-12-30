{ config, pkgs, ... }:
{
  # Off-site backup (see ../backup; the PostgreSQL dump is taken there).
  shuttle.backup = {
    paths = [ "/zfs-data/immich" ];
    exclude = [
      "/zfs-data/immich/thumbs"
      "/zfs-data/immich/encoded-video"
    ];
    units = [
      "immich-server"
      "immich-machine-learning"
    ];
    owners."/zfs-data/immich" = "immich";
  };

  shuttle.zfsData.units = [ "immich-server" ];

  services.immich = {
    enable = true;
    package = pkgs.unstable.immich;
    port = 2283;
    host = "0.0.0.0";
    accelerationDevices = [ "/dev/dri/renderD128" ];
    mediaLocation = "/zfs-data/immich";
    settings.server.externalDomain = "https://immich.mattysgervais.com";
    settings.ffmpeg.accel = "qsv";
    settings.ffmpeg.accelDecode = true;

    # "Login with Keycloak" next to the password login. A Keycloak user gets the
    # existing Immich account with the same email (linked on first login); without
    # one they are refused, so accounts are still created in Immich.
    settings.passwordLogin.enabled = true;
    settings.oauth = {
      enabled = true;
      autoRegister = false;
      buttonText = "Login with Keycloak";
      issuerUrl = "https://id.mattysgervais.com/realms/home";
      clientId = "immich";
      clientSecret._secret = config.sops.secrets."immich/oauth-client-secret".path;
    };

    # GPU-hang mitigation. The Alder Lake-N iGPU wedges during OpenVINO model
    # compilation and takes the whole box down with it (three hard freezes in
    # August, each with an OpenVINO compile as the last thing logged).
    #
    # immich picks OpenVINO over CPU automatically and has no env var to change
    # providers, so the levers are how *often* models get compiled and how
    # bounded their shapes are:
    #   - MODEL_TTL=0 keeps models resident instead of unloading them after 5
    #     minutes and recompiling to the GPU on the next request.
    #   - OCR runs a dynamic batch of 6, which matches the "dynamic shape
    #     without upper bound" error; pin it to 1. Facial recognition already
    #     pins to 1 under OpenVINO.
    machine-learning.environment = {
      MACHINE_LEARNING_MODEL_TTL = "0";
      MACHINE_LEARNING_MAX_BATCH_SIZE__OCR = "1";

      # Optional: preloading moves the one remaining compile to service start
      # rather than on-demand mid-transcode. Fill in the model names shown in
      # the immich admin UI (Settings -> Machine Learning) to enable.
      # MACHINE_LEARNING_PRELOAD__CLIP__VISUAL = "ViT-B-32__openai";
      # MACHINE_LEARNING_PRELOAD__CLIP__TEXTUAL = "ViT-B-32__openai";
      # MACHINE_LEARNING_PRELOAD__FACIAL_RECOGNITION__DETECTION = "buffalo_l";
      # MACHINE_LEARNING_PRELOAD__FACIAL_RECOGNITION__RECOGNITION = "buffalo_l";
    };
  };

  # Fallback if the freezes continue: hide /dev/dri from the ML unit only.
  # OpenVINO then reports no GPU and falls back to its CPU device, while
  # Jellyfin and immich *video* transcoding keep full GPU access.
  # systemd.services.immich-machine-learning.serviceConfig.PrivateDevices =
  #   lib.mkForce true;
  users.users.immich.extraGroups = [
    "video"
    "render"
  ];

  # Same value as in the Keycloak client.
  sops.secrets."immich/oauth-client-secret" = {
    sopsFile = ../../../../modules/secrets/immich.yaml;
    key = "oauth_client_secret";
    restartUnits = [ "immich-server.service" ];
  };
  # It looks the issuer up through Caddy.
  systemd.services.immich-server.after = [
    "keycloak.service"
    "caddy.service"
  ];

  # Wrong passwords.
  services.fail2ban.jails.immich = {
    filter.Definition = {
      journalmatch = "_SYSTEMD_UNIT=immich-server.service";
      failregex = ''^\s*\S+ immich\[\d+\]: \[Nest\] .* WARN \[Api:AuthService[^\]]*\] Failed login attempt for user .* from ip address <ADDR>$'';
    };
    settings = {
      port = "http,https";
      maxretry = 10; # room for a family member's typos
      findtime = "30m";
      "bantime.maxtime" = "24h";
    };
  };

  shuttle.sites.immich = {
    host = "immich.mattysgervais.com";
    exposure = "public";
    upstream = "127.0.0.1:${toString config.services.immich.port}";
    homer = {
      enable = true;
      group = "Media";
      order = 60;
      subtitle = "Photos";
      type = "Immich";
      proxy = {
        paths = [ "/api/server/statistics" ];
        # Admin API key with the server.statistics permission.
        headers.x-api-key = "{env.IMMICH_API_KEY}";
      };
      icon = "immich";
    };
    monitor.name = "Immich";
  };
}
