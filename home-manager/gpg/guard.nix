# Puts pkgs/yubikey-guard between gpg-agent and everything that uses it, so that a
# notification says who wants the touch that the YubiKey is waiting for.
#
# The guard takes over gpg-agent's usual sockets, so programs need no changes.
# gpg-agent itself listens in a directory next to them. Machines that we connect to
# over SSH get sockets of their own (forward-gpg-agent.nix), which is how the guard
# knows their name and refuses what they have no business asking for.
#
# What was asked and how it ended: journalctl --user -u yubikey-guard
# To go around the guard:
#   SSH_AUTH_SOCK=$XDG_RUNTIME_DIR/gnupg/agent/S.gpg-agent.ssh <command>
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.local.yubikeyGuard;
  # Only where home-manager runs gpg-agent can its sockets be moved. Elsewhere the
  # guard serves just the other machines.
  ownAgent = config.services.gpg-agent.enable;
  agentDir =
    if ownAgent
    then "%t/gnupg/agent"
    else "%t/gnupg";

  systemctl = config.systemd.user.systemctlPath;

  # What each private key is for (s: sign, a: log in, e: decrypt), by keygrip.
  # The keys here are public.
  keys =
    pkgs.runCommand "yubikey-guard.json" {
      nativeBuildInputs = [pkgs.gnupg pkgs.jq];
      settings = builtins.toJSON {
        busctl = lib.getExe' pkgs.systemd "busctl";
        inherit routes;
      };
      passAsFile = ["settings"];
    } ''
      export GNUPGHOME=$(mktemp -d)
      gpg --batch --with-colons --with-keygrip --show-keys ${cfg.publicKey} \
        | awk -F: '$1 == "pub" || $1 == "sub" {use = $12; gsub(/[^a-z]/, "", use)}
                   $1 == "grp" {print $10, use}' \
        | jq -Rn '[inputs | split(" ") | {(.[0]): .[1]}] | add' > keys
      awk '{print $2}' ${cfg.sshKey} | base64 -d | od -An -v -tx1 | tr -d ' \n' \
        | jq -R '[.]' > ssh-keys
      jq --slurpfile keys keys --slurpfile ssh ssh-keys \
        '. + {keys: $keys[0], sshKeys: $ssh[0]}' "$settingsPath" > $out
      jq -e '([.keys[] | select(. == "s")] | length == 1) and (.sshKeys[0] | length > 50)' $out
    '';

  routes =
    lib.optionals ownAgent [
      {
        protocol = "gpg";
        listen = "%t/gnupg/S.gpg-agent";
        agent = "${agentDir}/S.gpg-agent";
      }
      {
        protocol = "ssh";
        listen = "%t/gnupg/S.gpg-agent.ssh";
        agent = "${agentDir}/S.gpg-agent.ssh";
      }
    ]
    ++ lib.concatMap (host: [
      {
        inherit host;
        protocol = "gpg";
        listen = "%t/yubikey-guard/${host}.gpg";
        # gpg-agent's restricted socket, which also refuses to manage keys.
        agent = "%t/gnupg/S.gpg-agent.extra";
      }
      {
        inherit host;
        protocol = "ssh";
        listen = "%t/yubikey-guard/${host}.ssh";
        agent = "${agentDir}/S.gpg-agent.ssh";
      }
    ])
    cfg.hosts;
in {
  options.local.yubikeyGuard = {
    hosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Names of the machines that may ask for signatures and sudo.";
    };
    publicKey = lib.mkOption {
      type = lib.types.path;
      default = ./pubkey.asc;
      description = "OpenPGP public key. Only its signing key is for other machines.";
    };
    sshKey = lib.mkOption {
      type = lib.types.path;
      default = ../../nixos/keys/openpgp.pub;
      description = "The same key's login key, which sudo accepts (nixos/features/yubikey-sudo.nix).";
    };
  };

  config = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    systemd.user.sockets = lib.mkMerge [
      {
        yubikey-guard = {
          Unit.Description = "Says who is asking for the YubiKey";
          Socket = {
            ListenStream = map (r: r.listen) routes;
            SocketMode = "0600";
            DirectoryMode = "0700";
          };
          Install.WantedBy = ["sockets.target"];
        };
      }
      (lib.mkIf ownAgent {
        gpg-agent.Socket.ListenStream = lib.mkForce "${agentDir}/S.gpg-agent";
        gpg-agent-ssh.Socket.ListenStream = lib.mkForce "${agentDir}/S.gpg-agent.ssh";
      })
    ];
    # After an upgrade with nobody logged in, the next login starts the old units, and
    # home-manager leaves systemd alone until the login is done. ssh would then look
    # for sockets that don't exist, and sudo on other machines would find no YubiKey.
    home.activation.yubikeyGuard = lib.hm.dag.entryAfter ["reloadSystemd"] ''
      if [[ $(${systemctl} --user is-system-running 2>/dev/null) == starting ]] &&
        ! ${systemctl} --user --quiet is-active yubikey-guard.socket; then
        ${lib.optionalString ownAgent ''
        # One that gpg started by itself would take the guard's sockets along.
        run ${lib.getExe' config.programs.gpg.package "gpgconf"} --kill gpg-agent || true
      ''}
        run ${systemctl} --user daemon-reload
        run ${systemctl} --user --no-block restart ${toString (lib.optionals ownAgent [
        "gpg-agent.socket"
        "gpg-agent-ssh.socket"
        "gpg-agent-extra.socket"
      ])} yubikey-guard.socket
      fi
    '';
    systemd.user.services.yubikey-guard = {
      Unit = {
        Description = "Says who is asking for the YubiKey";
        Requires = ["yubikey-guard.socket"];
        After = ["yubikey-guard.socket"];
      };
      Service = {
        ExecStart = "${lib.getExe pkgs.local-pkgs.yubikey-guard} ${keys}";
        Restart = "on-failure";
      };
    };
  };
}
