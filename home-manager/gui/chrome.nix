# Google Chrome, for the web app shortcuts in ../hyprland. Not on framebook,
# which opens them in Firefox (../framebook.nix).
{pkgs, ...}: {
  programs.google-chrome = {
    # Extensions come from a system policy: nixos/features/chrome.nix.
    enable = true;
    # Chrome's wrapper sets LD_LIBRARY_PATH, and every program Chrome opens
    # inherits it. Firefox needs a newer NSS than the default one in there and
    # does not start without it. Drop this once pkgs.nss is new enough.
    package = pkgs.google-chrome.override {nss = pkgs.nss_latest;};
  };

  # Native-messaging host so Mailvelope (Chrome) drives gpg via gpgme-json.
  # drduh YubiKey-Guide: gpgmejson.json. Path points at the nix store binary.
  # https://drduh.github.io/YubiKey-Guide/#mailvelope
  xdg.configFile."google-chrome/NativeMessagingHosts/gpgmejson.json".text = builtins.toJSON {
    name = "gpgmejson";
    description = "Integration with GnuPG";
    path = "${pkgs.gpgme.dev}/bin/gpgme-json";
    type = "stdio";
    allowed_origins = [
      "chrome-extension://kajibbejlbohfaggdiogboambcijhkke/"
    ];
  };
}
