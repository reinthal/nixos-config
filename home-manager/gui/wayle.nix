{
  pkgs,
  lib,
  ...
}: let
  timer-bar = "${pkgs.local-pkgs.timer-bar}/bin/timer-bar";
in {
  # wayle draws its bar through wlr-layer-shell, which GNOME Shell does not
  # implement. On hosts that offer a GNOME session next to Hyprland (framebook)
  # graphical-session.target is reached either way, so skip the unit when the
  # session is GNOME instead of letting it restart-loop into a failed state.
  # Upstream already sets ConditionEnvironment = "WAYLAND_DISPLAY"; both
  # conditions must hold.
  systemd.user.services.wayle.Unit.ConditionEnvironment = lib.mkForce [
    "WAYLAND_DISPLAY"
    "!XDG_CURRENT_DESKTOP=GNOME"
  ];

  # Wayle: Rust/GTK4 Wayland shell (successor to HyprPanel by the same author).
  # Runs as a systemd user service bound to the graphical session; no exec-once
  # needed. Package (pkgs.wayle) and this module both ship in nixpkgs-unstable /
  # home-manager master, so no extra flake input.
  services.wayle = {
    enable = true;

    # Pull in wallust/matugen/aww etc. only if the config below references them.
    autoInstallDependencies = true;

    settings = {
      bar = {
        background-opacity = 50;
        bg = "bg-base";
        scale = 0.8;
        layout = [
          {
            monitor = "*";
            show = true;
            left = ["dashboard" "hyprland-workspaces" "window-title" "media"];
            center = [];
            right = [
              {
                name = "sys";
                modules = [];
              }
              "custom-timer"
              "keyboard-input"
              "network"
              "battery"
              "notifications"
              "clock"
              "weather"
              "power"
            ];
          }
        ];
      };
      general = {
        font-mono = "0xProto Nerd Font";
        font-sans = "UbuntuSans Nerd Font";
      };
      modules = {
        # Countdown/pomodoro bar (pkgs/timer-bar.nix). Emits waybar-style JSON;
        # wayle uses its `text`/`tooltip` fields directly. Empty output when no
        # timer is running, so the module hides itself.
        custom = [
          {
            id = "timer";
            command = "${timer-bar} status";
            interval-ms = 1000;
            hide-if-empty = true;
            icon-show = false;
            class-format = "{{ class }}";
            left-click = "${timer-bar} menu";
            right-click = "${timer-bar} stop";
          }
        ];
        hyprland-workspaces = {
          app-icons-show = true;
          border-show = true;
        };
        # Current keyboard layout, as US/SE. The keys are xkb's names for the
        # layouts in kb_layout (hyprland/hyprland.nix); Alt+Space switches.
        keyboard-input.layout-alias-map = {
          "English (US)" = "US";
          "Swedish" = "SE";
        };
        weather = {
          # open-meteo geocodes this name. Disambiguate with "City, Country"
          # if a plain name resolves to the wrong place.
          location = "Gothenburg, Sweden";
          units = "metric";
          time-format = "24h";
        };
      };
      styling = {
        palette = {
          bg = "#333c43";
          blue = "#83c092";
          elevated = "#4d5960";
          fg = "#d3c6aa";
          fg-muted = "#859289";
          green = "#a7c080";
          primary = "#7fbbb3";
          red = "#e67e80";
          surface = "#3a464c";
          yellow = "#dbbc7f";
        };
      };
    };
  };
}
