# sudo takes a touch of the YubiKey, every time, and nothing else: no password, no
# fingerprint. On every NixOS host, in local sessions and over SSH (imported by
# users.nix).
#
# sudo sends a random challenge to the ssh agent and checks that the YubiKey's login
# key signed it. Over SSH that is the agent on the laptop, which has to be forwarded:
# home-manager/gpg/forward-gpg-agent.nix lists the machines. For one that isn't listed
# there is `ssh -A`, but that machine may then ask for logins to others as well.
#
# Without the YubiKey there is no way to root with sudo. Ways back in: push a fix,
# which framebook and flix deploy by themselves every night, or boot an older
# generation.
{
  config,
  lib,
  ...
}: {
  security.pam.rssh = {
    enable = true;
    # Fixed, and not the keys that may log in, so that a login key added later
    # doesn't get sudo as well.
    settings.auth_key_file = "${../keys/openpgp.pub}";
    # No `cue`: without a terminal sudo writes it into the output of the command.
    # The notification on the laptop says it (pkgs/yubikey-guard).
  };
  security.pam.services.sudo = {
    rssh = true;
    unixAuth = false;
  };
  # sudo normally asks again only after five minutes. Until then any program of the
  # same user can use it through that terminal (`tmux send-keys`), without a touch.
  #
  # The message replaces "Sorry, try again", which sounds like a wrong password.
  security.sudo.extraConfig = ''
    Defaults timestamp_timeout=0
    Defaults badpass_message="No answer from the YubiKey. Over SSH, connect from the laptop it is in."
  '';

  # A tmux window keeps the agent of the SSH connection it was opened in, which is
  # gone after reconnecting. Ask tmux for the newest one before each command, and
  # fall back on those seen before: the newest connection may have closed first.
  programs.zsh.interactiveShellInit = lib.mkIf config.programs.zsh.enable ''
    if [[ -n "$TMUX" && -n "$SSH_CONNECTION" ]]; then
      typeset -gU _ssh_agents=("$SSH_AUTH_SOCK")
      _tmux_ssh_agent() {
        local agent=$(tmux show-environment SSH_AUTH_SOCK 2>/dev/null)
        _ssh_agents=("''${agent#*=}" $_ssh_agents)
        for agent in $_ssh_agents; do
          [[ -S $agent ]] && export SSH_AUTH_SOCK=$agent && return
        done
      }
      autoload -Uz add-zsh-hook
      add-zsh-hook preexec _tmux_ssh_agent
    fi
  '';
}
