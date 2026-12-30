# Navidrome as a native NixOS service. Updates arrive with the daily flake
# update. Does not start until scripts/migrate-flix-apps.sh has moved the data.
{...}: {
  services.navidrome = {
    enable = true;
    openFirewall = true;
    settings = {
      Address = "0.0.0.0";
      Port = 8095;
      BaseUrl = "https://music.reinthal.me";
      EnableSharing = true;
      LogLevel = "info";
      Scanner.Schedule = "@every 1h";
      ExtAuth.TrustedSources = "10.22.10.18";
    };
    # kog owns the music on the NAS.
    user = "kog";
    group = "reinthal";
  };

  systemd.services.navidrome = {
    # The database knows the library as /music (the old container's mount
    # point), so the service sees it there too. Set through the environment
    # because settings.MusicFolder would need /music to exist on the host.
    environment.ND_MUSICFOLDER = "/music";
    unitConfig = {
      ConditionPathExists = "/var/lib/flix-migrated/navidrome";
      RequiresMountsFor = ["/mnt/media"];
    };
    serviceConfig.BindReadOnlyPaths = ["/mnt/media/media/music:/music"];
  };
}
