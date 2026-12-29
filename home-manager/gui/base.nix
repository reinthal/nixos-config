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
      mpv
      # gpgme-json: native-messaging host so Mailvelope (Chrome) talks to gpg.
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
    google-chrome = {
      # Extensions come from a system policy: nixos/features/chrome.nix.
      enable = true;
      # Chrome's wrapper sets LD_LIBRARY_PATH, and every program Chrome opens
      # inherits it. Firefox needs a newer NSS than the default one in there and
      # does not start without it. Drop this once pkgs.nss is new enough.
      package = pkgs.google-chrome.override {nss = pkgs.nss_latest;};
    };
    ghostty = {
      enable = true;
      enableZshIntegration = true;
    };
  };

  home.packages = desktop-apps;
  xdg = {
    enable = true;
    # Native-messaging host so Mailvelope (Chrome) drives gpg via gpgme-json.
    # drduh YubiKey-Guide: gpgmejson.json. Path points at the nix store binary.
    # https://drduh.github.io/YubiKey-Guide/#mailvelope
    configFile."google-chrome/NativeMessagingHosts/gpgmejson.json".text = builtins.toJSON {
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
