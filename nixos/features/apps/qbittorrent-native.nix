# qBittorrent as a native NixOS service (flix). qbittorrent.nix is the
# container variant, still used by seed. Updates arrive with the daily flake
# update. Does not start until scripts/migrate-flix-apps.sh has moved the data.
{pkgs, ...}: let
  unpack = pkgs.writeShellScript "qbittorrent-unpack" ''
    exec ${pkgs.findutils}/bin/find "$1" -name '*.rar' \
      -exec ${pkgs.unrar}/bin/unrar x -y {} "$1" \;
  '';
in {
  services.qbittorrent = {
    enable = true;
    openFirewall = true;
    webuiPort = 8080;
    torrentingPort = 5225;
    # kog owns the downloads on the NAS.
    user = "kog";
    group = "users";
  };

  # Stable path for the "run on completion" program in qBittorrent.conf.
  environment.etc."qbittorrent/unpack".source = unpack;

  systemd.services.qbittorrent = {
    unitConfig = {
      ConditionPathExists = "/var/lib/flix-migrated/qbittorrent";
      RequiresMountsFor = ["/mnt/media"];
    };
    serviceConfig = {
      # Every torrent's save path is below /data/torrent.
      BindPaths = ["/mnt/media/torrent:/data/torrent"];
      UMask = "0002";
    };
  };
}
