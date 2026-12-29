# Home-manager config for framebook (Framework laptop, Hyprland).
#
# Same base as ./default.nix, except:
#   - native clients instead of PWAs / third-party clients:
#     Slack, Discord, Proton Mail (+ Calendar), Proton Pass, Proton VPN,
#     Proton Authenticator, Proton Meet
#   - no Chrome: the web app shortcuts open in Firefox
#   - no LibreOffice
#   - gpg-agent comes from home-manager (drduh setup, ./gpg/agent.nix)
#   - hyprlock with fingerprint unlock + hypridle auto-lock
#   - Electron apps keep their secrets in gnome-keyring
{
  lib,
  pkgs,
  outputs,
  stateVersion,
  ...
}: let
  # Under Hyprland, Chromium/Electron can't detect a keyring from
  # XDG_CURRENT_DESKTOP and fall back to the "basic" store, which keeps
  # session tokens on disk in plaintext. Force the libsecret
  # (gnome-keyring) backend.
  passwordStoreFlag = "--password-store=gnome-libsecret";
  withKeyring = pkg:
    pkgs.symlinkJoin {
      name = "${pkg.pname or pkg.name}-keyring";
      paths = [pkg];
      nativeBuildInputs = [pkgs.makeWrapper];
      postBuild = ''
        for b in $out/bin/*; do
          wrapProgram "$b" --add-flags ${passwordStoreFlag}
        done
        # .desktop files point at the unwrapped binary; repoint them.
        # (share/applications may itself be a read-only symlink: rebuild it)
        if [ -d ${pkg}/share/applications ]; then
          if [ -L $out/share ]; then
            t=$(readlink -f $out/share)
            rm $out/share
            mkdir $out/share
            ln -s $t/* $out/share/
          fi
          rm -rf $out/share/applications
          mkdir -p $out/share/applications
          for d in ${pkg}/share/applications/*.desktop; do
            sed "s|${pkg}/bin/|$out/bin/|g" "$d" > "$out/share/applications/$(basename "$d")"
          done
        fi
      '';
      inherit (pkg) meta;
    };

  slack = withKeyring pkgs.slack;
  # pkgs.master: nixpkgs-unstable's discord 1.0.171 fails with "Cannot find
  # module 'discord_desktop_core'" (NixOS/nixpkgs#587050, fixed by #596428).
  # Revert to pkgs.discord once nixpkgs-unstable contains that fix.
  discord = withKeyring pkgs.master.discord;
  proton-mail = withKeyring pkgs.protonmail-desktop;
  proton-pass = withKeyring pkgs.proton-pass;
  # Not in nixpkgs: pkgs/proton-meet.nix (via the `additions` overlay).
  proton-meet = withKeyring pkgs.local-pkgs.proton-meet;

  # Opens a site in an app window of the normal Firefox profile: no tabs, and
  # the logins and extensions are the ones you already have. These are Firefox's
  # own web apps, switched on in nixos/hosts/framebook. The id "shortcut" does
  # not exist, so Firefox finds the app by hostname and creates it the first
  # time. It always opens the front page of the site; a path would be ignored.
  webApp = host: "firefox -taskbar-tab shortcut -new-window https://${host} -container 0";

  # Idle-suspend only on battery. On AC the machine stays awake so the overnight
  # nixos-upgrade timer (system.autoUpgrade, daily) can run. Scans every
  # Mains-type power supply and bails out (no suspend) if any is online.
  suspendUnlessCharging = pkgs.writeShellScript "suspend-unless-charging" ''
    for ps in /sys/class/power_supply/*; do
      [ -r "$ps/type" ] || continue
      read -r t < "$ps/type"
      [ "$t" = "Mains" ] || continue
      if [ -r "$ps/online" ] && read -r o < "$ps/online" && [ "$o" = "1" ]; then
        exit 0
      fi
    done
    exec ${pkgs.systemd}/bin/systemctl suspend
  '';
in {
  imports = [
    ./gpg
    ./gpg/agent.nix
    ./cli
    ./email
    ./yubikey
    ./scripts
    ./hyprland
    ./theme.nix
    ./sops.nix
    ./gui/base.nix
  ];

  # gnome-keyring is started by PAM at the ReGreet login (nixos regreet.nix)
  # and unlocked with the login password. Don't run a second daemon here.
  #
  # But the PAM-started daemon (`--login`) exits after 120 s (LOGIN_TIMEOUT in
  # gkd-main.c) unless something runs `--start` to finish initializing it.
  # GNOME does that via the gnome-keyring-secrets XDG autostart entry; Hyprland
  # doesn't run XDG autostart. Without it, the first secret lookup after 2 min
  # D-Bus-activates a fresh, *locked* daemon and prompts for the password.
  systemd.user.services.gnome-keyring-init = {
    Unit = {
      Description = "Finish initializing the PAM-started gnome-keyring daemon";
      PartOf = ["graphical-session.target"];
      After = ["graphical-session.target"];
    };
    Service = {
      Type = "oneshot";
      # Keeps the cgroup alive in case --start had to spawn a daemon itself.
      RemainAfterExit = true;
      # Same command as gnome-keyring's own XDG autostart entry.
      ExecStart = "/run/wrappers/bin/gnome-keyring-daemon --start --components=secrets";
    };
    Install.WantedBy = ["graphical-session.target"];
  };

  home.packages = [
    slack
    discord
    proton-mail
    proton-pass
    proton-meet
    # pkgs.master: proton-vpn 4.22.0 fails nixpkgs-unstable's new Python
    # metadata check. Fixed on master; see README "Temporary workarounds".
    pkgs.master.proton-vpn
    pkgs.proton-authenticator
  ];

  # Lets Mailvelope in Firefox drive gpg; ./gui/chrome.nix has the Chrome one.
  programs.firefox.nativeMessagingHosts = [
    (pkgs.writeTextDir "lib/mozilla/native-messaging-hosts/gpgmejson.json" (builtins.toJSON {
      name = "gpgmejson";
      description = "Integration with GnuPG";
      path = "${pkgs.gpgme.dev}/bin/gpgme-json";
      type = "stdio";
      allowed_extensions = ["jid1-AQqSMBYb0a8ADg@jetpack"];
    }))
  ];

  local.hyprland = {
    apps = {
      slack = "slack";
      discord = "discord";
      # Proton Mail desktop also contains Calendar (switch from the app).
      email = "proton-mail";
      calendar = "proton-mail";
      tasks = webApp "linear.app";
      toggl = webApp "track.toggl.com";
      vault = webApp "vault.reinthal.me";
    };
    locker = "hyprlock";
  };

  # Fingerprint is read by hyprlock itself (fprintd over D-Bus), in parallel
  # with the password field. PAM's fprintd is off for hyprlock on the NixOS
  # side so the two don't race.
  xdg.configFile."hypr/hyprlock.conf".text = lib.mkAfter ''
    auth {
        pam:enabled = true
        fingerprint:enabled = true
        fingerprint:ready_message = Scan fingerprint to unlock
        fingerprint:present_message = Scanning...
    }
  '';

  services.hypridle = {
    enable = true;
    settings = {
      general = {
        lock_cmd = "pidof hyprlock || hyprlock";
        before_sleep_cmd = "loginctl lock-session";
      };
      listener = [
        {
          timeout = 300;
          on-timeout = "loginctl lock-session";
        }
        {
          timeout = 600;
          # Suspend only on battery; stay awake on AC for overnight updates.
          on-timeout = "${suspendUnlessCharging}";
        }
      ];
    };
  };
  # Same guard as wayle / hyprctl-reload: GNOME brings its own idle + lock.
  systemd.user.services.hypridle.Unit.ConditionEnvironment = lib.mkForce [
    "WAYLAND_DISPLAY"
    "!XDG_CURRENT_DESKTOP=GNOME"
  ];

  nixpkgs = {
    overlays = [
      outputs.overlays.additions
      outputs.overlays.unstable-packages
      outputs.overlays.master-packages
      outputs.overlays.modifications
    ];
    config = {
      allowUnfree = true;
      # Workaround for https://github.com/nix-community/home-manager/issues/2942
      allowUnfreePredicate = _: true;
    };
  };
  # Don"t change this when you change package input. Leave it alone.
  home = {
    stateVersion = stateVersion;
  };
}
