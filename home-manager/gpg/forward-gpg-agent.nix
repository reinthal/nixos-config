{
  lib,
  pkgs,
  ...
}: let
  # gpg-agent forwarding over SSH.
  #
  # Signs on a remote host using THIS machine's Yubikey. The remote holds no key
  # material: its gpg talks to a socket that ssh connects back to this machine.
  #
  # That socket belongs to yubikey-guard (guard.nix), one per machine. It shows
  # which machine asks for what, and passes on nothing but signatures and sudo.
  #
  # Local uid is kog=1000 on every host in this repo.
  guardSocket = host: protocol: "/run/user/1000/yubikey-guard/${host}.${protocol}";

  # gpg on the remote: bind its standard agent-socket to our socket.
  # Verify a remote uid with: gpgconf --list-dirs agent-socket
  forwardTo = host: remoteUid: {
    RemoteForward = [
      {
        bind.address = "/run/user/${toString remoteUid}/gnupg/S.gpg-agent";
        host.address = guardSocket host "gpg";
      }
    ];
    # Unlink a stale remote socket before binding. Only takes effect if the
    # remote sshd has `StreamLocalBindUnlink yes` (set for build via nixos;
    # on non-NixOS hosts bootstrap-home-manager.sh adds it to /etc/ssh/sshd_config.d/).
    StreamLocalBindUnlink = "yes";
  };

  # sudo on the remote, which takes only the YubiKey (nixos/features/yubikey-sudo.nix).
  # The guard runs on Linux only. Without its socket even `ssh -A` forwards nothing.
  sudoOn = host:
    lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
      ForwardAgent = guardSocket host "ssh";
    };
in {
  local.yubikeyGuard.hosts = ["aligned-intelligence" "build" "cw-login" "flix"];

  # `setup-gpg-forward <user@host>` — provision the remote + verify the forward.
  home.packages = [pkgs.local-pkgs.setup-gpg-forward];

  programs.ssh = {
    enable = true;
    # Opt out of the deprecated implicit defaults; set them explicitly below.
    enableDefaultConfig = false;
    settings = {
      "*" = {
        ForwardAgent = false;
        AddKeysToAgent = "no";
        Compression = false;
        ServerAliveInterval = 0;
        ServerAliveCountMax = 3;
        HashKnownHosts = false;
        UserKnownHostsFile = "~/.ssh/known_hosts";
        ControlMaster = "no";
        ControlPath = "~/.ssh/master-%r@%n:%p";
        ControlPersist = "no";
      };
      # cw-login — auth with the Yubikey OpenPGP key, same as build.
      # Remote uid assumed 1000; verify with: gpgconf --list-dirs agent-socket
      "cw-login" =
        forwardTo "cw-login" 1000
        // {
          HostName = "216.153.49.84";
          User = "q_alexander";
          IdentityFile = "~/.ssh/openpgp";
          IdentitiesOnly = true;
          PreferredAuthentications = "publickey";
          PubkeyAuthentication = true;
          IdentityAgent = "/run/user/1000/gnupg/S.gpg-agent.ssh";
          ServerAliveInterval = 30;
          ServerAliveCountMax = 3;
        };
      "build.reinthal.me" =
        forwardTo "build" 1000
        // sudoOn "build"
        // {
          User = "kog";
          # Authenticate with the Yubikey's OpenPGP auth key via gpg-agent's
          # ssh socket, not a private key file on disk.
          IdentityFile = "~/.ssh/openpgp";
          IdentitiesOnly = true;
          PreferredAuthentications = "publickey";
          PubkeyAuthentication = true;
          IdentityAgent = "/run/user/1000/gnupg/S.gpg-agent.ssh";
        };
      # Proxmox host fronting the aligned-intelligence VM; used only as a jump host.
      "pve.aligned-intelligence.eu" = {
        User = "root";
      };
      # aligned-intelligence (NixOS VM on pve) — reached via the PVE jump host on
      # its internal IP.
      # Same auth as build. The gpg-agent RemoteForward rides the end-to-end
      # session, so the jump host never sees the forwarded socket.
      # Also by address, for `ssh -J root@pve.aligned-intelligence.eu 10.99.1.50`.
      "aligned-intelligence 10.99.1.50" =
        forwardTo "aligned-intelligence" 1000
        // sudoOn "aligned-intelligence"
        // {
          HostName = "10.99.1.50";
          ProxyJump = "pve.aligned-intelligence.eu";
          User = "kog";
          IdentityFile = "~/.ssh/openpgp";
          IdentitiesOnly = true;
          PreferredAuthentications = "publickey";
          PubkeyAuthentication = true;
          IdentityAgent = "/run/user/1000/gnupg/S.gpg-agent.ssh";
        };
      # No commit signing here: nothing on flix needs it, and Jellyfin runs there as
      # the same user, so it could ask too.
      "flix flix.reinthal.me" = sudoOn "flix";
      # Oracle Cloud Ubuntu VM — auth with this host's id_ed25519 (kog@nixbook).
      "150.136.45.203" = {
        User = "ubuntu";
        IdentityFile = "~/.ssh/id_ed25519";
        IdentitiesOnly = true;
      };
    };
  };
}
