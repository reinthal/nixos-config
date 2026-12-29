# System policy for Chromium: extensions, telemetry and DNS. The browser itself
# is installed per user, in home-manager/gui/base.nix.
#
# Chromium downloads the extensions from the Web Store and keeps them updated. To
# add one, use the id from its Web Store URL.
#
# "force_installed" keeps the extensions' data (Bitwarden login, Mailvelope keys,
# settings) from the ungoogled-chromium profile. It also means that the browser
# can't turn an extension off (remove it here instead), and that an update can
# get new permissions without asking.
#
# "normal_installed" has neither limit, but at the first start after switching to
# it, Chromium deletes every extension together with its data. So does going back
# to a system from before this file. Export what you need first.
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
            installation_mode = "force_installed";
            update_url = "https://clients2.google.com/service/update2/crx";
          })
        extensions;

      # Always use the system's DNS resolver, so blocking there works.
      DnsOverHttpsMode = "off";

      # Telemetry. These lock the matching switches in Chromium's settings.
      #
      # No usage statistics or crash reports.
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
