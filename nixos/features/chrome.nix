# System policy for Google Chrome: extensions and telemetry. The browser itself
# is installed per user, in home-manager/gui/base.nix.
#
# On Linux, Chrome takes extensions only from system-managed directories and
# policies, so home-manager can't install them. This writes a policy to
# /etc/opt/chrome/policies/managed; Chrome downloads the extensions from the Web
# Store and keeps them updated. "normal_installed" means you can still turn one
# off in the browser. To add one, use the id from its Web Store URL.
{lib, ...}: let
  extensions = {
    mailvelope = "kajibbejlbohfaggdiogboambcijhkke";
    get-cookies-txt-locally = "cclelndahbckbenkjhflpdbgdldlbecc";
    i-dont-care-about-cookies = "fihnjjcciajhdojfnbdddfaoknhalnja";
    ublock-origin-lite = "ddkjiahejlhfcafbddmgiahcphecmpfh";
    dark-reader = "eimadpbcbfnmbkopoojfekhnkhdbieeh";
    sponsorblock = "mnjggcdmjocbbbhaepdhchncahnbgone";
    bitwarden = "nngceckbapebfimnlniiiahkandclblb";
    claude = "fcoeoabgfenejglbffodgkkbkcdhcgfn";
    elevenreader = "mahgnmmldchnmmdfkfcoindpgkadhhhc";
  };
in {
  # Only writes the policy files; it does not install a browser.
  programs.chromium = {
    enable = true;
    extraOpts = {
      ExtensionSettings =
        lib.mapAttrs' (_: id:
          lib.nameValuePair id {
            installation_mode = "normal_installed";
            update_url = "https://clients2.google.com/service/update2/crx";
          })
        extensions;
      # No usage statistics or crash reports. This also skips the first-run
      # dialog, which offers them and "make Chrome the default" pre-ticked.
      MetricsReportingEnabled = false;
    };
  };
}
