# This file defines overlays
{inputs, ...}: {
  # This one brings our custom packages from the 'pkgs' directory
  additions = final: super: {
    # nest everything under a namespace that's not likely to collide
    # with anything in nixpkgs
    local-pkgs = import ../pkgs {
      pkgs = final;
      inherit (inputs) nvf;
    };
  };

  # When applied, the nixpkgs-unstable set (same branch as the main nixpkgs,
  # but independently pinned) will be accessible through 'pkgs.unstable'.
  # Use pkgs.unstable.<name> for packages that should update more frequently
  # than the rest of the system (e.g. fast-moving tools like claude-code, devenv).
  unstable-packages = final: _prev: {
    unstable = import inputs.nixpkgs-unstable {
      system = final.stdenv.hostPlatform.system;
      config.allowUnfree = true;
    };
  };

  # When applied, the nixpkgs master branch will be accessible through 'pkgs.master'.
  # Use pkgs.master.<name> for bleeding-edge packages from the master branch.
  master-packages = final: _prev: {
    master = import inputs.nixpkgs-master {
      system = final.stdenv.hostPlatform.system;
      config.allowUnfree = true;
    };
  };

  # Swap the nixos-apple-silicon kernel for the upstream "fairydust" branch
  # (USB-C DisplayPort alt-mode). nixos-apple-silicon applies its own overlay
  # with mkBefore and reads `linux-asahi` from the final package set, so
  # overriding the attribute here is enough for boot.kernelPackages to follow.
  # Apply only on Asahi hosts (see nixos/hosts/nixbook).
  asahi-fairydust = final: _prev: {
    linux-asahi = final.callPackage ../pkgs/linux-asahi-fairydust {};
  };

  # Package modifications (patches, version changes, per-platform fixes).
  modifications = final: prev: {
    # cyberstrike removed: the nixpkgs package is broken. Installed via
    # `bun add -g @cyberstrike-io/cyberstrike@latest` in
    # scripts/bootstrap-home-manager.sh instead.

    # nixpkgs still has 8.1.3-2, and ffmpeg 8.1.4 fixes about 150 CVEs. Applies
    # only while nixpkgs is older; see README "Temporary workarounds".
    jellyfin-ffmpeg = let
      version = "8.1.4-1";
      source = final.fetchFromGitHub {
        owner = "jellyfin";
        repo = "jellyfin-ffmpeg";
        tag = "v${version}";
        hash = "sha256-KuGYWDbpXewB2GoUaK1DSugSeUxj7Phvta9M/BOFf74=";
      };
      # ffmpeg picks its patches and flags by the `version` argument, so the
      # version has to go in through `override`, not `overrideAttrs`.
      ffmpeg = prev.ffmpeg_8-full;
      bumped = prev.jellyfin-ffmpeg.override {
        ffmpeg_8-full = ffmpeg // {override = args: ffmpeg.override (args // {inherit version source;});};
      };
      current =
        if prev.lib.versionOlder prev.jellyfin-ffmpeg.version version
        then
          bumped.overrideAttrs (old: {
            # nixpkgs adds this backport on top of 8.1.3-2; 8.1.4-1 includes it.
            patches = builtins.filter (p: !(prev.lib.hasInfix "preserve-display-matrix" (baseNameOf (toString p)))) old.patches;
          })
        else prev.jellyfin-ffmpeg;
    in
      # Fixes from FFmpeg master that are in no 8.1 release. This is outside the
      # check above, so that they stay when nixpkgs gets 8.1.4-1 too. They stop at
      # 8.1.5, where they may no longer apply; the CVE scan then shows what is
      # still open. vulnix reads the CVE ids from the file names.
      if prev.lib.versionOlder current.version "8.1.5"
      then
        current.overrideAttrs (old: {
          patches =
            old.patches
            ++ [
              # 107678: append pssh boxes in place. The "-1" file is d1434518fb
              # without its version and changelog hunks. Must come before "-2".
              ./jellyfin-ffmpeg/CVE-2026-107678-1.patch
              ./jellyfin-ffmpeg/CVE-2026-107678-2.patch # 71403a21b0
              ./jellyfin-ffmpeg/CVE-2026-125224.patch # 90f5e61a1d, adapted to 8.1
              ./jellyfin-ffmpeg/CVE-2026-125243.patch # 60bc31fcf6
              ./jellyfin-ffmpeg/CVE-2026-151033.patch # 24f8e5dc69
              ./jellyfin-ffmpeg/CVE-2026-107675.patch # 2b822b7fb6
              ./jellyfin-ffmpeg/CVE-2026-135733.patch # d3f2940e0e
            ];
        })
      else current;

    # On Linux the app does not update itself and shows a "please update" banner
    # as soon as Proton has a newer release, often weeks before nixpkgs. The daily
    # update keeps the version and hash in proton-mail.json at Proton's latest
    # release (scripts/update-proton-app.sh). Applies only while nixpkgs is older.
    protonmail-desktop = let
      pin = prev.lib.importJSON ../pkgs/proton-mail.json;
      old = prev.protonmail-desktop;
      # nixpkgs' build has the name of the app's main file for its own version.
      # Proton renamed it in 1.17.0, so take the name from package.json.
      mainFile = ''"tmp/$(jq -r .main tmp/package.json)"'';
    in
      if prev.stdenv.hostPlatform.isLinux && prev.lib.versionOlder old.version pin.version
      then
        old.overrideAttrs (attrs: {
          inherit (pin) version;
          src = final.fetchurl {
            url = "https://proton.me/download/mail/linux/${pin.version}/ProtonMail-desktop-beta.deb";
            inherit (pin) hash;
          };
          nativeBuildInputs = attrs.nativeBuildInputs ++ [final.jq];
          preInstall =
            builtins.replaceStrings
            ["tmp/.webpack/main/index.js" "tmp/.webpack/main/index.cjs"]
            [mainFile mainFile]
            attrs.preInstall;
        })
      else old;

    # Lets monitor-brightness show external monitors in wayle's on-screen bar.
    # Only for the version the patch was made for, so that a new wayle cannot
    # break the daily update; the brightness keys work without it too. x86_64
    # only, because nixbook has no DDC/CI and would compile wayle for nothing.
    # See README "Temporary workarounds".
    wayle =
      if prev.stdenv.hostPlatform.isx86_64 && prev.wayle.version == "0.7.1"
      then
        prev.wayle.overrideAttrs (old: {
          patches = (old.patches or []) ++ [./wayle/osd-slider.patch];
        })
      else prev.wayle;
  };
}
