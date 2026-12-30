# My neovim, built with nvf (https://github.com/notashelf/nvf). The settings are
# in config.nix. Try a change without installing it: nix run .#neovim
{
  pkgs,
  nvf,
}:
(nvf.lib.neovimConfiguration {
  inherit pkgs;
  modules = [./config.nix];
})
.neovim
