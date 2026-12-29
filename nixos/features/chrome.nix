# System policy for Google Chrome: extensions, telemetry and DNS. The browser
# itself is installed per user, in home-manager/gui/chrome.nix.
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

      # Always use the system's DNS resolver, so blocking there works.
      DnsOverHttpsMode = "off";

      # Telemetry. These lock the matching switches in Chrome's settings.
      #
      # No usage statistics or crash reports. This also skips the first-run
      # dialog, which offers them and "make Chrome the default" pre-ticked.
      MetricsReportingEnabled = false;
      # URLs of visited pages ("Make searches and browsing better").
      UrlKeyedAnonymizedDataCollectionEnabled = false;
      # Reports about failed connections to Google's own sites.
      DomainReliabilityAllowed = false;
      # What you type in the address bar, sent for search suggestions.
      # Suggestions from history and bookmarks still work.
      SearchSuggestEnabled = false;
      # Text you type, sent to Google's spell checker. The local one still works.
      SpellCheckServiceEnabled = false;
      # Connection logs from calls in Google Meet.
      WebRtcEventLogCollectionAllowed = false;
    };
  };
}
