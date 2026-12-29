# GUI for the shared hosts (workstation, build, nixbook): base apps plus Chrome,
# PWA/third-party chat clients and LibreOffice. framebook uses
# ../framebook.nix with native clients instead.
{
  lib,
  pkgs,
  ...
}: {
  imports = [
    ./base.nix
    ./chrome.nix
  ];

  home.packages = with pkgs;
    [
      vesktop
      slacky
      libreoffice-qt6-fresh
    ]
    ++ lib.optionals (pkgs.stdenv.hostPlatform.system == "x86_64-linux") [
      pkgs.slack
      # pkgs.master until nixpkgs-unstable has NixOS/nixpkgs#596428
      # ("Cannot find module 'discord_desktop_core'" on 1.0.171).
      pkgs.master.discord
    ];
}
