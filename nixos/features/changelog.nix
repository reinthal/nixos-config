# Shows what changed for security since you last logged in, from CHANGELOG.md.
# On every NixOS host (imported by minimal.nix, and by relay directly).
#
#   - login shell (SSH, console): a banner above the first prompt
#   - Hyprland and GNOME: a window after login
#
# Only the sections "Action needed", "New releases" and "Security" are shown, and
# of those only the entries for this host (the scope of an entry can be a host,
# see .cz.toml). Each release is shown once per user; `changelog` has them all.
#
# The banner comes after authentication, not in the SSH banner before it: that
# would tell everyone who connects which fixes this machine has.
{
  config,
  lib,
  pkgs,
  outputs,
  ...
}: let
  version = (lib.importTOML ../../.cz.toml).tool.commitizen.version;
  host = config.networking.hostName;
  desktop = config.programs.hyprland.enable || config.services.desktopManager.gnome.enable;
  # Hyprland floats this class (home-manager/hyprland/hyprland.nix).
  windowClass = "me.reinthal.changelog";

  changelog = pkgs.writeShellApplication {
    name = "changelog";
    runtimeInputs = [pkgs.coreutils pkgs.gawk pkgs.less];
    text = ''
      file=${../../CHANGELOG.md}
      version=${version}
      kernel=${config.boot.kernelPackages.kernel.modDirVersion}
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/nixos-config"

      bold="" dim="" red="" reset=""
      if [ -t 1 ]; then
        bold=$'\e[1m' dim=$'\e[2m' red=$'\e[1;31m' reset=$'\e[0m'
      fi

      # Prints the notes of the releases after the last seen one, or of all of them
      # on a first login.
      notes() {
        awk -v seen="$(cat "$state/changelog-seen" 2>/dev/null || true)" \
          -v host=${lib.escapeShellArg host} \
          -v hosts=${lib.escapeShellArg (toString (lib.attrNames (outputs.nixosConfigurations // outputs.darwinConfigurations)))} \
          -v width="$(($(stty size 2>/dev/null | cut -d" " -f2) - 4))" \
          -v bold="$bold" -v reset="$reset" -v max=12 '
          function newer(a, b,  x, y, i) {
            split(a, x, "."); split(b, y, ".")
            for (i = 1; i <= 3; i++) if (x[i] + 0 != y[i] + 0) return x[i] + 0 > y[i] + 0
            return 0
          }
          function flush_entry(  scope) {
            if (entry == "") return
            # "**scope**: text". The scope is dropped if it is this host.
            if (match(entry, /^\*\*[^*]+\*\*: /)) {
              scope = substr(entry, 3, RLENGTH - 6)
              if (scope in is_host) {
                if (scope != host) { entry = ""; return }
                entry = substr(entry, RLENGTH + 1)
              }
            }
            gsub(/\*\*|`/, "", entry)
            items[section, ++count[section]] = entry
            entry = ""
          }
          function wrap(text,  words, n, i, line, out) {
            if (width < 40) width = 76 # not a terminal
            if (width > 96) width = 96
            n = split(text, words, " ")
            line = "  •"
            for (i = 1; i <= n; i++) {
              if (length(line) + 1 + length(words[i]) > width && line != "  •") {
                out = out line "\n"
                line = "   "
              }
              line = line " " words[i]
            }
            return out line
          }
          BEGIN {
            n = split(hosts, h, " ")
            for (i = 1; i <= n; i++) is_host[h[i]] = 1
            sections = split("Action needed|New releases|Security", title, "|")
            for (i = 1; i <= sections; i++) wanted[title[i]] = 1
          }
          /^## / {
            flush_entry()
            v = $2; sub(/^v/, "", v)
            if (!newer(v, seen)) exit
            section = ""
            next
          }
          /^### / { flush_entry(); section = substr($0, 5); next }
          /^- / { flush_entry(); if (section in wanted) entry = substr($0, 3); next }
          /^ *$/ { next }
          # The rest of an entry that has several lines.
          entry != "" { sub(/^ +/, ""); entry = entry " " $0 }
          END {
            flush_entry()
            for (i = 1; i <= sections; i++) {
              s = title[i]
              if (!count[s]) continue
              print "\n  " bold s reset
              for (j = 1; j <= count[s] && j <= max; j++) print wrap(items[s, j])
              if (count[s] > max) print "  • and " count[s] - max " more"
            }
          }' "$file"
      }

      notice() {
        local text
        text="$(notes)"
        [ -n "$text" ] || return 1
        printf '\n  %s\n' "''${bold}Security news for ${host}$reset ''${dim}nixos-config $version$reset"
        printf '%s\n' "$text"
        if [ "$(uname -r)" != "$kernel" ]; then
          printf '\n  %s\n' "''${red}Restart to finish the update.$reset Linux $(uname -r) is running, $kernel is installed."
        fi
        printf '\n  %s\n\n' "''${dim}All changes: changelog$reset"
      }

      seen() {
        mkdir -p "$state"
        printf '%s\n' "$version" > "$state/changelog-seen"
      }

      case "''${1:-}" in
        "") less "$file" ;;
        version) echo "$version" ;;
        # Is there something to show?
        check) [ -n "$(notes)" ] ;;
        # Login shells.
        banner) notice && seen ;;
        # In the window. The service runs `closed` when the window is gone.
        window)
          notice || true
          mkdir -p "$state"
          printf '%s\n' "$version" > "$state/changelog-open"
          read -rsn 1 -p "  Press any key to close. " || true
          ;;
        # Seen if the user closed the window, in any way. Not if the session ended or
        # Ghostty crashed: then the notes come back at the next login. The version is
        # the one in the window, which a deploy can have replaced since.
        closed)
          if [ "''${EXIT_CODE:-}" = exited ] && [ "''${EXIT_STATUS:-}" = 0 ]; then
            mv -f "$state/changelog-open" "$state/changelog-seen"
          fi
          ;;
        *) echo "usage: changelog [version|check|banner|window|closed]" >&2; exit 1 ;;
      esac
    '';
  };
in {
  environment.systemPackages = [changelog];

  # Shows up in the boot menu and in `nixos-rebuild list-generations`.
  system.nixos.tags = ["v${version}"];

  # For bash and zsh. Not for scp, `ssh <host> <command>` or a desktop session,
  # which has the window. The news takes the place of the logo (./fastfetch.nix),
  # which could push it off the screen.
  environment.loginShellInit = ''
    case $- in
      *i*)
        if [ -t 0 ] && [ -t 1 ] && [ "$(id -u)" != 0 ] && [ -z "''${WAYLAND_DISPLAY:-}''${DISPLAY:-}" ]; then
          if ${lib.getExe changelog} banner; then
            export NIXOS_CONFIG_GREETED=1
          fi
        fi
        ;;
    esac
  '';

  systemd.user.services.changelog = lib.mkIf desktop {
    # A deploy must not close a window that nobody has read yet.
    restartIfChanged = false;
    description = "Show the security news of new nixos-config releases";
    wantedBy = ["graphical-session.target"];
    partOf = ["graphical-session.target"];
    after = ["graphical-session.target"];
    unitConfig = {
      ConditionEnvironment = "WAYLAND_DISPLAY";
      # Not for the greeter.
      ConditionUser = "!@system";
    };
    serviceConfig = {
      Type = "exec";
      ExecCondition = "${lib.getExe changelog} check";
      ExecStart = lib.escapeShellArgs [
        (lib.getExe pkgs.ghostty)
        "--class=${windowClass}"
        "--title=Security news"
        "--window-width=100"
        "--window-height=26"
        "--confirm-close-surface=false"
        "-e"
        (lib.getExe changelog)
        "window"
      ];
      ExecStopPost = "-${lib.getExe changelog} closed";
    };
  };
}
