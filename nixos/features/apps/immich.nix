# Immich as a native NixOS service; replaces the hand-started compose stack in
# ~/containers/immich on flix. Updates arrive with the daily flake update.
#
# Nothing starts until scripts/migrate-flix-apps.sh has moved the data and
# created the marker file. Without that gate a deploy would start Immich with
# an empty database on top of the existing photo library.
{
  lib,
  pkgs,
  ...
}: let
  photos = "/mnt/photos";
  migrated = "/var/lib/flix-migrated/immich";
in {
  services.immich = {
    enable = true;
    host = "0.0.0.0";
    port = 2283;
    openFirewall = true;
    # The database stores absolute paths below /data (the container's mount
    # point). The NFS share is bind-mounted there for the service only, so no
    # path has to be rewritten.
    mediaLocation = "/data";
  };

  # Pinned: a PostgreSQL major upgrade needs a manual dump and restore.
  services.postgresql.package = pkgs.postgresql_18;

  # The IDs that own the files on the NAS: uid/gid 1000 of the rootless
  # container, seen through kog's subuid range (100000 + 1000 - 1).
  users.users.immich.uid = 100999;
  users.groups.immich.gid = 100999;

  # The module would chmod /data on the host, where it is only an empty mount
  # point.
  systemd.tmpfiles.settings.immich = lib.mkForce {};

  systemd.services = {
    immich-server = {
      unitConfig = {
        ConditionPathExists = migrated;
        RequiresMountsFor = [photos];
      };
      serviceConfig.BindPaths = ["${photos}:/data"];
    };
    immich-machine-learning.unitConfig.ConditionPathExists = migrated;
  };
}
