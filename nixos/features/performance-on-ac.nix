# Performance power profile while plugged in.
#
# On AC this holds power-profiles-daemon's "performance" profile. Unplugging
# releases the hold, and the daemon goes back to the profile picked before
# ("balanced" unless changed).
#
# Picking another profile while plugged in (the battery menu in the bar, GNOME's
# quick settings or `powerprofilesctl set ...`) drops the hold, and that profile
# then applies on battery too. Performance comes back when you plug in again,
# reboot, or an update restarts this service. To get it back at once, run
# `systemctl restart performance-on-ac`; picking "performance" by hand would
# keep it on battery as well.
#
# Only for machines where `powerprofilesctl list` offers "performance". With
# power-profiles-daemon 0.30, Apple Silicon (nixbook) does not.
{
  config,
  lib,
  pkgs,
  ...
}: let
  unit = "performance-on-ac.service";
  systemctl = "${config.systemd.package}/bin/systemctl";
  ppd = pkgs.power-profiles-daemon;
in {
  services.power-profiles-daemon = {
    enable = true;
    # WORKAROUND: after a reboot, 0.30 goes back to "balanced" when a hold ends,
    # not to the saved profile. This is the startup part of upstream commit
    # 96e23f2b and turns itself off at the next release. See README "Temporary
    # workarounds".
    package =
      if lib.versionOlder "0.30" ppd.version
      then ppd
      else
        ppd.overrideAttrs (old: {
          postPatch =
            (old.postPatch or "")
            + ''
              substituteInPlace src/power-profiles-daemon.c --replace-fail \
                'data->active_profile = profile;' \
                'data->active_profile = data->selected_profile = profile;'
              # The tests wait about a second for the daemon, which is too short
              # while a big package builds next to it.
              substituteInPlace tests/integration_test.py \
                --replace-fail 'timeout=800,' 'timeout=8000,' \
                --replace-fail 'timeout=1200,' 'timeout=12000,'
            '';
        });
  };
  # The daemon refuses every change, root's included, when polkit is missing.
  security.polkit.enable = true;

  systemd.services.performance-on-ac = {
    description = "Hold the performance power profile while on AC power";
    wantedBy = ["graphical.target"];
    # Starts the daemon on battery too: NixOS ignores the [Install] section it
    # ships with, and the daemon is what restores the saved profile at boot.
    requires = ["power-profiles-daemon.service"];
    after = ["power-profiles-daemon.service"];
    unitConfig.ConditionACPower = true;
    # A loose plug can start this many times in a few seconds.
    startLimitIntervalSec = 0;
    serviceConfig = {
      ExecStart = lib.escapeShellArgs [
        "${config.services.power-profiles-daemon.package}/bin/powerprofilesctl"
        "launch"
        "--profile"
        "performance"
        "--reason"
        "Plugged in"
        "--appid"
        "performance-on-ac"
        "${pkgs.coreutils}/bin/sleep"
        "infinity"
      ];
      # The daemon drops the hold when its holder leaves the bus. On SIGTERM
      # powerprofilesctl would release it itself, and fail if the hold is
      # already gone because another profile was picked.
      KillSignal = "SIGHUP";
    };
  };

  # The condition above covers boot; this covers plugging in and unplugging.
  services.udev.extraRules = ''
    ACTION=="change", SUBSYSTEM=="power_supply", ATTR{type}=="Mains", ATTR{online}=="1", RUN+="${systemctl} --no-block start ${unit}"
    ACTION=="change", SUBSYSTEM=="power_supply", ATTR{type}=="Mains", ATTR{online}=="0", RUN+="${systemctl} --no-block stop ${unit}"
  '';
}
