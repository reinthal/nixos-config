# The NixOS logo with this config's version and the usual facts about the machine,
# in every new terminal and SSH login. On every NixOS host (imported by minimal.nix,
# and by relay directly). `fastfetch` shows it again; ~/.config/fastfetch/config.jsonc
# replaces the lines for one user.
{
  lib,
  pkgs,
  ...
}: let
  version = (lib.importTOML ../../.cz.toml).tool.commitizen.version;
  # Without the optional libraries (ImageMagick, Vulkan, ...), which only add
  # packages to the closure for lines that are not shown here.
  fastfetch = pkgs.fastfetch-unwrapped;
in {
  environment.systemPackages = [fastfetch];

  environment.etc."xdg/fastfetch/config.jsonc".text = builtins.toJSON {
    "$schema" = "https://github.com/fastfetch-cli/fastfetch/raw/master/doc/json_schema.json";
    modules = [
      "title"
      "separator"
      "os"
      {
        type = "custom";
        key = "Flake";
        format = "nixos-config ${version}";
      }
      "kernel"
      "uptime"
      "packages"
      "shell"
      "de"
      "wm"
      "terminal"
      "cpu"
      "gpu"
      "memory"
      {
        type = "disk";
        folders = "/";
      }
      "break"
      "colors"
    ];
  };

  # Once per terminal: shells started from that one (nix develop, tmux panes, the
  # terminal in an editor) inherit the variable. Not for root and not for scp or
  # `ssh <host> <command>`. The logo is smaller in a narrow terminal, such as one of
  # two side by side on the laptop, where the lines next to the big one don't fit.
  environment.interactiveShellInit = ''
    if [ -z "''${NIXOS_CONFIG_GREETED:-}" ] && [ -t 0 ] && [ -t 1 ] && [ "$EUID" != 0 ]; then
      export NIXOS_CONFIG_GREETED=1
      if [ "''${COLUMNS:-0}" -ge 100 ]; then
        ${lib.getExe fastfetch}
      else
        ${lib.getExe fastfetch} --logo nixos_small
      fi
    fi
  '';
}
