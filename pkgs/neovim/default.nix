# My neovim, built with nvf (https://github.com/notashelf/nvf). The settings are
# in config.nix. Try a change without installing it: nix run .#neovim
{
  pkgs,
  nvf,
}: let
  inherit (pkgs) lib;
  marksman = pkgs.callPackage ./marksman.nix {};
in
  (nvf.lib.neovimConfiguration {
    inherit pkgs;
    modules = [
      ./config.nix
      {vim.lsp.servers.marksman.cmd = lib.mkForce [(lib.getExe marksman) "server"];}
    ];
  })
  .neovim
