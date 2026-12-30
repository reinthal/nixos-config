{
  lib,
  pkgs,
  ...
}: let
  # Packages used for interacting with OS
  shell-packages = with pkgs; [
    hyprshot
  ];
  # Apps every GUI host gets. Chat/office apps are picked per host:
  # ./default.nix (shared hosts) or ../framebook.nix.
  desktop-apps = with pkgs;
    [
      obsidian
      networkmanagerapplet
      keepassxc
      reaper
      mpv
      # gpgme-json: native-messaging host so Mailvelope (Chromium) talks to gpg.
      # Binary lives in the `dev` output, not `out`.
      gpgme.dev
    ]
    ++ lib.optionals (pkgs.stdenv.hostPlatform.system == "x86_64-linux") [pkgs.spotify];
in {
  imports = [
    ./waybar.nix
    ./wayle.nix
    ./kdeconnect.nix
    ./browser.nix
  ];
  programs = {
    # Extensions and settings come from a system policy:
    # nixos/features/chromium.nix.
    chromium.enable = true;
    ghostty = {
      enable = true;
      enableZshIntegration = true;
    };
  };

  home.packages = desktop-apps;
  xdg = {
    enable = true;
    # Native-messaging host so Mailvelope (Chromium) drives gpg via gpgme-json.
    # drduh YubiKey-Guide: gpgmejson.json. Path points at the nix store binary.
    # https://drduh.github.io/YubiKey-Guide/#mailvelope
    configFile."chromium/NativeMessagingHosts/gpgmejson.json".text = builtins.toJSON {
      name = "gpgmejson";
      description = "Integration with GnuPG";
      path = "${pkgs.gpgme.dev}/bin/gpgme-json";
      type = "stdio";
      allowed_origins = [
        "chrome-extension://kajibbejlbohfaggdiogboambcijhkke/"
      ];
    };
  };
}
