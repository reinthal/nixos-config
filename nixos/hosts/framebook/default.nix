# framebook - Framework laptop (x86_64, Intel Core Ultra)
#
# Two desktop sessions are available and picked at login in the ReGreet
# greeter: "hyprland" (primary, configured by home-manager) and "gnome".
#
# LUKS: unlocked with either YubiKey (FIDO2, PIN + touch). One-time setup,
# with the current passphrase still in place:
#
#   DEV=/dev/disk/by-uuid/e46d7c02-531e-425e-9c8a-e7230c3bf628
#   sudo systemd-cryptenroll $DEV --fido2-device=auto \
#     --fido2-with-client-pin=yes --fido2-with-user-presence=yes   # key 1, then key 2
#   sudo systemd-cryptenroll $DEV --recovery-key   # write down -> cold storage
#   # reboot and test: key 1, key 2, and the recovery key (no key plugged in:
#   # the passphrase prompt appears after the token timeout)
#   sudo systemd-cryptenroll $DEV --wipe-slot=password
#   sudo cryptsetup luksHeaderBackup $DEV --header-backup-file luks-header.img
#   # header backup -> cold storage, taken AFTER the password slot is gone
{
  config,
  lib,
  pkgs,
  inputs,
  outputs,
  ...
}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ../../common.nix
    ../../features/apps/podman.nix
    ../../features/apps/syncthing.nix
    # Hyprland + the ReGreet greeter (greetd)
    ../../features/desktop
    ../../features/ddc.nix
    # GNOME registered as a second session in that same greeter
    ../../features/gnome-desktop
    ../../features/sops.nix
    ../../features/cli
    (import ../../features/networking {
      hostname = "framebook";
      wifiBackend = "wpa_supplicant";
    })
    ../../features/nas.nix
    ../../features/sound.nix
    ../../features/bluetooth.nix
    # lanzaboote (signed UKIs); see the enrollment steps in the file
    ../../features/secure-boot.nix
    ../../features/fingerprint.nix
    # performance power profile while plugged in
    ../../features/performance-on-ac.nix
    # least-privilege: sudo (wheel-only), nix-daemon (wheel-only), no root login
    ../../features/hardening.nix

    # modules
    outputs.nixosModules.dual-function-keys

    # key mappings
    ../../features/key-mappings/caps-to-ctrl-esc.nix
  ];

  # systemd-boot settings; the installer itself is lanzaboote (secure-boot.nix).
  boot.loader.systemd-boot.configurationLimit = 50;
  boot.loader.efi.canTouchEfiVariables = true;

  # Use latest kernel.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Automatic garbage collection
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  # Automatic updates: daily rebuild from the root-owned /etc/nixos-config
  # checkout, which nixos-config-sync resets to origin/flaked right before
  # (features/deploy-checkout.nix sets `flake`). It applies whatever is
  # committed (including the pinned flake.lock) and never runs
  # `nix flake update` itself, so it can't auto-switch onto a broken pinned
  # input — new versions land only when you update + commit + push. The host is
  # picked by hostname (framebook). fwupd (above) covers firmware separately.
  system.autoUpgrade = {
    enable = true;
    dates = "daily";
    randomizedDelaySec = "45min";
    persistent = true; # catch up if the laptop was off at the scheduled time
    allowReboot = false; # kernel/initrd updates apply at the next manual reboot
  };

  hardware.graphics.enable = true;

  # libfido2's udev rules set GROUP="plugdev", which NixOS doesn't define.
  # Access comes from TAG+="uaccess"; the empty group only quiets udevd.
  users.groups.plugdev = {};

  # Preselected session in ReGreet; the dropdown also offers "gnome".
  services = {
    displayManager.defaultSession = "hyprland";

    # No X server: both sessions are Wayland, and X11 apps run in Xwayland, which
    # is a separate package. features/desktop turns it on for the other hosts.
    # This also removes X11 tools such as xrandr, setxkbmap, xprop and xterm.
    xserver.enable = lib.mkForce false;

    # YubiKeys: OpenPGP card (pcscd) for gpg, FIDO2 for LUKS.
    pcscd.enable = true;
    udev.packages = [pkgs.yubikey-personalization pkgs.libfido2];
    # gpg-agent is the only ssh agent (home-manager/gpg/agent.nix). GNOME's
    # gcr agent would otherwise claim SSH_AUTH_SOCK in both sessions.
    gnome.gcr-ssh-agent.enable = false;
    # Framework ships firmware updates through LVFS.
    fwupd.enable = true;
    upower.enable = true;
    # On AC, closing the lid locks the session but keeps the machine awake so
    # the overnight nixos-upgrade timer (system.autoUpgrade, below) can run. On
    # battery the lid still suspends (services.logind.lidSwitch default). The
    # idle-suspend path (hypridle, home-manager) is AC-aware the same way.
    logind.settings.Login.HandleLidSwitchExternalPower = "lock";
    # Pinned to Europe/Stockholm below. automatic-timezoned (geoclue) never
    # registered a client and failed every run, leaving the clock on UTC; all
    # of Sweden is one zone anyway. Flip back to true + time.timeZone = null to
    # retry location-based tz (e.g. if this laptop starts travelling).
    automatic-timezoned.enable = false;
    journald.settings.Journal = {
      SystemMaxUse = "500M";
      MaxRetentionSec = "7day";
    };
  };
  # On by default only with an X server.
  gtk.iconCache.enable = true;

  # Terminal for apps that need one, such as Neovim for text files opened from
  # Nautilus. GTK only looks for this and a fixed list of terminals without
  # Ghostty, and the xterm it used came with the X server.
  xdg.terminal-exec = {
    enable = true;
    settings.default = ["com.mitchellh.ghostty.desktop"];
  };

  time.timeZone = "Europe/Stockholm";

  # GNOME turns avahi-daemon on. CVE-2025-59529 (no fix upstream yet): any local
  # program can block mDNS by filling this socket. Only nss-mdns and
  # avahi-dnsconfd use it, and both are off here, so leave it to root. If you turn
  # on services.avahi.nssmdns4 or nssmdns6, remove this line and the avahi-0.8
  # entry in vulnix-whitelist.toml. Everything else talks to avahi over D-Bus.
  systemd.sockets.avahi-daemon.socketConfig.SocketMode = "0600";

  # WORKAROUND (remove when upstream lands): the Intel Lunar Lake Bluetooth
  # controller (btintel_pcie) fails its suspend D-state transition and returns
  # -EBUSY, which aborts the whole system suspend ("Failed to put system to
  # sleep. System resumed again: Device or resource busy"). The dirty resume
  # then wedges the Goodix fingerprint sensor, so hyprlock's unlock verify times
  # out (see docs/framebook-issues.md #3). Soft-blocking Bluetooth before sleep
  # quiesces the controller so suspend succeeds; unblock on resume, but only if
  # we were the ones who blocked it (a manual `rfkill block` survives a cycle).
  # Confirmed kernel regression, fix not yet merged: bluetooth-next PR #834
  # series. Tracking: README "Temporary workarounds" + docs/framebook-issues.md.
  powerManagement = {
    powerDownCommands = ''
      if ${pkgs.util-linux}/bin/rfkill list bluetooth \
         | ${pkgs.gnugrep}/bin/grep -q "Soft blocked: no"; then
        ${pkgs.coreutils}/bin/touch /run/bluetooth-unblock-on-resume
        ${pkgs.util-linux}/bin/rfkill block bluetooth
      fi
    '';
    resumeCommands = ''
      if [ -e /run/bluetooth-unblock-on-resume ]; then
        ${pkgs.coreutils}/bin/rm -f /run/bluetooth-unblock-on-resume
        ${pkgs.util-linux}/bin/rfkill unblock bluetooth
      fi
    '';
  };

  programs = {
    # On by default only with an X server: the password prompt and ssh -X.
    ssh = {
      enableAskPassword = true;
      setXAuthLocation = true;
    };
    # Keyring browser for the secrets apps keep in gnome-keyring.
    seahorse.enable = true;
    # Installs hyprlock and its PAM service (fprint config: fingerprint.nix).
    hyprlock.enable = true;
    ssh.startAgent = false;
    firefox = {
      enable = true;
      # Always use the system's DNS resolver, so blocking there works.
      policies.DNSOverHTTPS = {
        Enabled = false;
        Locked = true;
      };
    };
    zsh.enable = true;
    nix-ld.enable = true;
  };

  home-manager = {
    backupFileExtension = "hm-bkp";
    # Activate in the user session, not at boot: activation runs gpg, which
    # would otherwise spawn orphan keyboxd/gpg-agent/scdaemon that hold the
    # YubiKey before login.
    startAsUserService = true;
    extraSpecialArgs = {
      inherit pkgs inputs outputs;
      stateVersion = "25.05";
      isNvidia = false;
      secretsFile = ../../../secrets/shhh.yaml;
    };
    users = {
      kog = import ../../../home-manager/framebook.nix;
    };
  };

  system.stateVersion = "26.05"; # Did you read the comment?
}
