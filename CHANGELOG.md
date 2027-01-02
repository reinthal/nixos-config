## v1.0.8 (2027-01-02)

### Fixed

- let the nightly update wait for the network
- keep trying to reach GitHub when the nightly update starts on waking

## v1.0.7 (2027-01-02)

### Updated

- **flake**: update inputs

## v1.0.6 (2027-01-02)

### Action needed

- **framebook**: Nothing to do for the YubiKey yet: sudo takes your password or fingerprint as before, because the change in 1.0.4 is on hold.
- **aligned-intelligence**: Nothing to do for the YubiKey yet: sudo takes your password as before, because the change in 1.0.4 is on hold.
- **flix**: Nothing to do for the YubiKey yet: sudo takes your password as before, because the change in 1.0.4 is on hold.

### Fixed

- **framebook**: give the tests of power-profiles-daemon more time

### Changed

- keep the password for sudo until the YubiKey has been tried for it

## v1.0.5 (2027-01-01)

### Added

- **framebook**: show the external monitor's brightness in wayle's on-screen bar

## v1.0.4 (2027-01-01)

### Action needed

- **framebook**: From now on, sudo wants a touch of the YubiKey instead of your password or fingerprint.
- **aligned-intelligence**: From now on, sudo wants a touch of the YubiKey in the laptop you connect from; if it finds no YubiKey, run `switch` on the laptop first and connect again.
- **flix**: From now on, sudo wants a touch of the YubiKey in the laptop you connect from; if it finds no YubiKey, run `switch` on the laptop first and connect again.

### Added

- take sudo only with the YubiKey, and show who is asking for a touch

## v1.0.3 (2027-01-01)

### Added

- show the NixOS logo and the version of this config in new shells

## v1.0.2 (2027-01-01)

### Added

- **framebook**: use the performance power profile while plugged in

## v1.0.1 (2027-01-01)

### Added

- **framebook**: control the external monitor's brightness from the keyboard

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
