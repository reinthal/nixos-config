# gpg and git on a machine that is used over SSH with the YubiKey in the laptop
# (the socket itself is set up in nixos/hosts/aligned-intelligence and, on the
# laptop, in forward-gpg-agent.nix).
#
# gpg needs the public key here to find the matching private key behind the
# forwarded agent. Without it, signing fails with "No secret key" even though
# the forward itself works.
{
  programs.gpg = {
    enable = true;
    # Build the keyring into the configuration. Otherwise every activation runs
    # gpg, which waits on the forwarded agent and so hangs while a laptop that
    # went to sleep still has a connection open. To trust another key here, add
    # it to publicKeys; `gpg --import` can't write to this keyring.
    mutableKeys = false;
    mutableTrust = false;
    publicKeys = [
      {
        source = ./pubkey.asc;
        trust = "ultimate";
      }
    ];
  };

  # Never start an agent here: it would hold no keys and sit on the socket that
  # the laptop forwards to. This also stops gpg from starting its key server
  # client, so `gpg --recv-keys` needs `dirmngr --daemon` first. The file
  # replaces the one gpg writes by itself, which keeps the keys in a database
  # that only works with yet another background process.
  home.file.".gnupg/common.conf".text = ''
    no-autostart
  '';

  programs.git.signing = {
    signByDefault = true;
    key = "1B24ADB218CFB40E";
    format = "openpgp";
  };
}
