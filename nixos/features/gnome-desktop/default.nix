# GNOME Shell as an *alternative* session alongside Hyprland.
#
# Deliberately does NOT enable a display manager of its own (no GDM): the
# greeter comes from ../desktop -> ../regreet.nix. GNOME only registers its
# session through services.displayManager.sessionPackages, so ReGreet lists
# "gnome" next to "hyprland" in its session dropdown and the pick happens at
# login.
{pkgs, ...}: {
  services.desktopManager.gnome.enable = true;
  # Remote desktop server; GNOME turns it on by default. Pulls in FreeRDP.
  services.gnome.gnome-remote-desktop.enable = false;
  # GNOME Settings only needs the server's settings schemas, but would keep the
  # whole package (and FreeRDP) installed. Give it a copy with just the schemas.
  nixpkgs.overlays = [
    (final: prev: {
      gnome-control-center = prev.gnome-control-center.override {
        gnome-remote-desktop = final.runCommand "gnome-remote-desktop-schemas" {} ''
          mkdir -p $out/share
          cp -r ${prev.gnome-remote-desktop}/share/gsettings-schemas $out/share/
        '';
      };
    })
  ];

  # GNOME keeps its settings in dconf.
  programs.dconf.enable = true;

  # Drop core-apps that duplicate what ../desktop and ../cli already install,
  # plus the first-run fluff.
  environment.gnome.excludePackages = with pkgs; [
    gnome-tour
    gnome-console # we bring our own terminal
    epiphany
    gnome-music
    showtime
    gnome-connections # remote desktop client, pulls in FreeRDP
  ];
}
