## v1.1.0 (2027-01-01)

### New releases

- **framebook**: Linux 7.3.9 → 7.4
- **framebook**: Linux 7.3.9 → 7.4

### Security

- unbound 1.26.2 is gone; it had 9 CVEs, the worst CVE-2026-133557 (scored 9.8)
- **framebook**: vscodium 1.143.17232 is gone; it had 24 CVEs, the worst CVE-2026-120779 (scored 9.6)
- **framebook**: hdf5-cpp 1.14.6 → 2.3.0 fixes 36 CVEs, the worst CVE-2025-44904 (scored 8.8)
- **framebook**: python3.14-urllib3 2.7.0 → 2.8.0 fixes 3 CVEs, the worst CVE-2026-97687 (scored 8.1)
- binutils 2.46 → 2.46.1 fixes 5 CVEs, the worst CVE-2026-6846 (scored 7.8)
- sox 14.4.2-unstable-2021-05-09 → 14.9.0.1 fixes CVE-2023-34432 (scored 7.8)
- **framebook**: 2 more packages with 3 fixed CVEs
- **framebook**: Firefox 162.0.1 → 162.0.2
- **flix**: ffmpeg 9.0.2 → 9.1 fixes 2 CVEs, the worst CVE-2026-125248 (scored 7.0)
- **flix**: cups 2.4.20 → 2.4.21 fixes CVE-2026-107885 (scored 3.3)
- **flix**: Linux 6.18.68 → 6.18.71
- unbound 1.26.2 is gone; it had 9 CVEs, the worst CVE-2026-133557 (scored 9.8)
- **framebook**: vscodium 1.143.17232 is gone; it had 24 CVEs, the worst CVE-2026-120779 (scored 9.6)
- **framebook**: hdf5-cpp 1.14.6 → 2.3.0 fixes 36 CVEs, the worst CVE-2025-44904 (scored 8.8)
- **framebook**: ffmpeg 8.1.3 → 8.1.4 fixes 168 CVEs, the worst CVE-2026-135736 (scored 8.1)
- **framebook**: ffmpeg 9.0.2 → 9.1 fixes 161 CVEs, the worst CVE-2026-135736 (scored 8.1)
- **framebook**: python3.14-urllib3 2.7.0 → 2.8.0 fixes 3 CVEs, the worst CVE-2026-97687 (scored 8.1)
- **framebook**: 5 more packages with 10 fixed CVEs
- **framebook**: Firefox 162.0.1 → 162.0.2
- **flix**: jellyfin-ffmpeg 8.1.3-2 → 8.1.4-1 fixes 167 CVEs, the worst CVE-2026-135736 (scored 8.1)
- **flix**: ffmpeg 9.0.2 → 9.1 fixes 160 CVEs, the worst CVE-2026-135736 (scored 8.1)
- **flix**: binutils 2.46 → 2.46.1 fixes 5 CVEs, the worst CVE-2026-6846 (scored 7.8)
- **flix**: sox 14.4.2-unstable-2021-05-09 → 14.9.0.1 fixes CVE-2023-34432 (scored 7.8)
- **flix**: glibc 2.44-79 → 2.44-94 fixes 2 CVEs, the worst CVE-2026-5435 (scored 7.3)
- **flix**: 2 more packages with 2 fixed CVEs
- **flix**: Linux 6.18.68 → 6.18.71

### Added

- version the config and show security news at login
- version the config and show security news at login
- open the volume control as a floating window
- open the volume control as a floating window
- keep Proton Mail current in the daily update
- keep Proton Mail current in the daily update
- add reaper
- enable nix-ld on flix
- turn off the X server on framebook
- turn off the X server on framebook
- show the keyboard layout in the bar
- scan packages that NVD lists under another name
- use Firefox instead of Chrome on framebook
- turn off DNS over HTTPS and telemetry in Chrome
- replace ungoogled-chromium with Google Chrome

### Fixed

- never use the Steinberg UR22 as the default input
- rm firefox on headless sytem
- update Proton Mail desktop to 1.17.0 ahead of nixpkgs
- update Proton Mail desktop to 1.17.0 ahead of nixpkgs
- container apps on flix
- let only root open avahi's socket on framebook
- patch 6 CVEs in jellyfin-ffmpeg
- run neovim's marksman on .NET 10
- update jellyfin-ffmpeg to 8.1.4-1 ahead of nixpkgs
- keep the vi and vim commands on flix
- let Firefox start from Chrome, keep Chrome's telemetry off
- use upstream's vulnix fix instead of filtering in the scan script
- make the vulnix scan retry, and leave out CVEs nixpkgs has patched
- update inputs, take devenv and proton-vpn from nixpkgs master

### Changed

- move the neovim config from reinthal/neovim into pkgs/neovim
- build GNOME Settings without gnome-remote-desktop

### Updated

- **flake**: update inputs
- **flake**: update inputs
- **flake**: update inputs

## v1.0.0 (2027-01-01)

The first numbered version. It has what changed since 29 December 2026.

### Security

- **flix**: Jellyfin's ffmpeg 8.1.3 → 8.1.4 fixes about 150 CVEs, and 6 more are patched
- **framebook**: the X server is off; X11 apps run in Xwayland
- **framebook**: remmina, GNOME Connections, GNOME Remote Desktop, wf-recorder and VSCodium are gone, because they had many CVEs
- **framebook**: only root can open avahi's socket (CVE-2025-59529)
- **framebook**: Chromium replaces ungoogled-chromium, with telemetry and DNS over HTTPS off
- **framebook**: neovim's marksman runs on .NET 10, because .NET 9 gets no more fixes

### Added

- **framebook**: the keyboard layout in the bar
- **framebook**: Reaper
- Versions, this changelog, and the security news at login

### Updated

- **framebook**: Proton Mail and Proton Meet follow Proton's own releases in the daily update
