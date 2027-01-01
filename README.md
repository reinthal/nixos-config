# NixOS Configuration

<div align="center">

![Built with Nix](https://img.shields.io/badge/Built_With-Nix-5277C3.svg?style=for-the-badge&logo=nixos&logoColor=white)
![NixOS](https://img.shields.io/badge/NixOS-unstable-5277C3.svg?style=for-the-badge&logo=nixos&logoColor=white)
![Flakes](https://img.shields.io/badge/Flakes-Enabled-blue.svg?style=for-the-badge&logo=nixos&logoColor=white)

</div>

Welcome to my NixOS configuration repository! This is a multi-host flake-based
setup supporting both NixOS and Darwin systems. These configurations represent
my reproducible, declarative system setups for my linux machines.

## Repository Structure

- **`nixos/`** - System-level configurations
  - `hosts/` - Machine-specific configurations
  - `features/` - Modular system features (networking, desktop environments,
    etc.)
  - `common.nix` - Extended baseline with fonts and utilities
  - `minimal.nix` - Minimal baseline for headless systems

- **`home-manager/`** - User-level configurations
  - `cli/` - Terminal and command-line tools
  - `gui/` - Graphical applications and settings
  - `hyprland/` - Hyprland window manager configuration
  - `terminal/` - Terminal emulator settings
  - `plasma/` - KDE Plasma desktop environment

- **`modules/`** - Reusable NixOS and home-manager modules
- **`pkgs/`** - Custom packages and fonts
  - `neovim/` - My neovim, see [Neovim](#neovim)
- **`overlays/`** - Package modifications
- **`secrets/`** - SOPS-encrypted secrets

## Bootstrapping a Linux environment (Home-manager)

You can run the full bootstrap as a script:

```bash
./scripts/bootstrap-home-manager.sh
```

Manual steps:

```bash
sudo apt update && sudo apt install -y curl git gh vim
```

installing nix

```bash
sh <(curl -L https://nixos.org/nix/install) --daemon
```

installing home manager

```bash
nix-channel --add https://github.com/nix-community/home-manager/archive/release-25.11.tar.gz home-manager && nix-channel --update && nix-shell '<home-manager>' -A install
```

```bash
git clone https://github.com/reinthal/nixos-config
cd nixos-config
```

allow flakes and trust root and current user add devenv public key

```
sudo tee -a /etc/shells <<EOF
$(which zsh)
EOF
```

```bash
sudo tee -a /etc/nix/nix.conf <<EOF
experimental-features = nix-command flakes
trusted-users = root $(whoami)
extra-substituters = https://devenv.cachix.org
extra-trusted-public-keys = devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw= reinthal-cache.cachix.org-1:wFPDVH/makS72ZY3Y8jA0BehXDBhQ3syqo0UJu7oah8=
EOF
```

restart the nix daemon

```bash
sudo systemctl restart nix-daemon
```

```bash
sudo tee -a /etc/shells <<EOF
/home/$(whoami)/.nix-profile/bin/zsh
EOF
```

install home-manager cli environment

```bash
home-manager switch --flake .#kog@cli --impure -b bkp && sudo chsh -s $(which zsh) && echo  'WELCOME TO NIXLAND'  && zsh
```

### Applying changes (standalone)

After the initial bootstrap, the `home-manager` binary is no longer in `PATH`
because home-manager takes over `~/.nix-profile`. Use `nix run` instead:

```bash
nix run home-manager/master -- switch --flake .#"kog@cli" --impure
```

The `--impure` flag is required because the config reads `$USER` and `$HOME` via
`builtins.getEnv` to set `home.username` and `home.homeDirectory`, keeping the
config user-agnostic without needing separate flakes per user.

## Hosts

| Host      | Description                              |
| --------- | ---------------------------------------- |
| `build`   | x86 Proxmox VM Workstation               |
| `flix`    | Media server (Jellyfin, Plex, Navidrome) |
| `framebook` | Framework laptop (Hyprland or GNOME)   |
| `nixbook` | Apple Silicon + NixOS configuration      |
| `relay`   | Tor exit node                            |
| `seek`    | Monitoring host (Docker, minimal CLI)    |
| `mbp`     | macOS Darwin system                      |

## Package Channels

This flake uses two nixpkgs inputs that both track the `nixpkgs-unstable` branch
but are pinned independently in `flake.lock`. The reason the entire setup runs
on unstable is the `nixos-apple-silicon` module, which requires kernel support
only available on the unstable branch.

### Inputs

| Input              | Branch             | Accessed as       | Purpose                                        |
| ------------------ | ------------------ | ----------------- | ---------------------------------------------- |
| `nixpkgs`          | `nixpkgs-unstable` | `pkgs.*`          | Default system and home-manager packages       |
| `nixpkgs-unstable` | `nixpkgs-unstable` | `pkgs.unstable.*` | High-churn packages on a faster update cadence |

Both inputs track the same upstream branch. The separation exists so that
`pkgs.unstable.*` packages can be updated independently (via
`nix flake update nixpkgs-unstable`) without triggering a full system rebuild
from a new `nixpkgs` pin.

### When to use `pkgs.unstable.*`

Add a package under `pkgs.unstable.<name>` when:

- It moves fast and you want updates more frequently than system rebuilds
- You had a breakage in the main `nixpkgs` pin and need a newer snapshot
- The package lags behind in the main pin (e.g. waiting for a Hydra build)

Current `pkgs.unstable.*` packages:

| Package          | File                                                        |
| ---------------- | ----------------------------------------------------------- |
| `signal-desktop` | `home-manager/cli/default.nix`                              |
| `claude-code`    | `home-manager/cli/default.nix`, `home-manager/cli/flix.nix` |
| `mcp-proxy`      | `home-manager/cli/default.nix`                              |
| `ollama`         | `modules/ollama.nix`                                        |
| `meilisearch`    | `nixos/features/apps/jellyfin.nix`                          |

### Update paths

Update only the high-churn input (fast, low rebuild impact):

```bash
nix flake update nixpkgs-unstable
```

Update everything (full system rebuild on next `switch`):

```bash
nix flake update
```

Update a single other input:

```bash
nix flake update home-manager
nix flake update apple-silicon
```

## Neovim

My neovim is built with [nvf](https://github.com/notashelf/nvf). The settings
are in `pkgs/neovim/config.nix`; the options are listed in the
[nvf manual](https://nvf.notashelf.dev/options.html), which describes a newer
nvf than the pinned one. It lived in its own repo,
[reinthal/neovim](https://github.com/reinthal/neovim), until December 2026.

Try a change without installing it:

```sh
nix run .#neovim
```

Without a clone of this repo:

```sh
nix run github:reinthal/nixos-config#neovim
```

Every host that uses `home-manager/cli` gets it as `pkgs.local-pkgs.neovim`.
`flix` has the plain neovim from nixpkgs instead.

nvf stays on a fixed commit, which keeps its options and most plugins the same.
Neovim itself and the language servers come from nixpkgs and move with the daily
flake update. To update nvf, change the commit in `flake.nix`, run
`nix flake lock` and try the result with `nix run .#neovim`.

## Asahi fairydust kernel

`nixbook` boots the upstream Asahi Linux
[`fairydust`](https://github.com/AsahiLinux/linux/tree/fairydust) branch instead
of the stock `linux-asahi` from `nixos-apple-silicon`. It is the experimental
branch that enables USB-C DisplayPort alt-mode output (one "blessed" port per
machine, front-left on MacBooks; one USB-C display; hot-plug can be flaky).
Upstream ships it as-is with no support.

- Package: `pkgs/linux-asahi-fairydust/default.nix` (copy of the
  `nixos-apple-silicon` kernel package with `src` pinned to a `fairydust`
  commit). Exposed as `packages.aarch64-linux.linux-asahi-fairydust`.
- Overlay: `overlays.asahi-fairydust` replaces `linux-asahi`, applied only in
  `nixos/hosts/nixbook/default.nix`.
- CI: `.github/workflows/asahi-fairydust-kernel.yml` builds
  `nixosConfigurations.nixbook.config.boot.kernelPackages.kernel` on a
  GitHub-hosted `ubuntu-24.04-arm` runner, signs it and pushes it to the B2
  cache. Runs on pushes to `flaked` touching the kernel package, overlays,
  nixbook host or `flake.lock`, and on manual dispatch. Wait for the run to
  finish before `switch`, otherwise the laptop compiles the kernel itself.

Secrets the workflow needs, scoped to the GitHub environment `god` (Settings →
Environments → god → Secrets; the job declares `environment: god`):

| Secret                 | Value                                                                                                                                                                                                                                                             |
| ---------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `NIX_SIGNING_KEY`      | dedicated CI signing key `reinthal-nix-store-ci` (separate from the host key in `nix_cache/secret_key`, so a leaked GitHub secret can be revoked alone). Public half is `ci-pub-key.pub`, trusted in `flake.nix` `nixConfig.trusted-public-keys` and the workflow |
| `B2_ACCESS_KEY_ID`     | B2 application key id with write access to `reinthal-nix-store`                                                                                                                                                                                                   |
| `B2_SECRET_ACCESS_KEY` | matching B2 application key                                                                                                                                                                                                                                       |

Bump the kernel: pick a new commit on `fairydust`, update `rev`, `version` (from
the tree's `Makefile`) and `hash` in `pkgs/linux-asahi-fairydust/default.nix`:

```bash
nix flake prefetch --json github:AsahiLinux/linux/<rev> | jq -r .hash
```

To go back to the stock kernel, drop the `nixpkgs.overlays` line in the nixbook
host config.

## Releases

The config has a version, made with
[commitizen](https://commitizen-tools.github.io/commitizen/) from the commit
messages. The rules are in `.cz.toml`:

| Version | When | Commit type |
| ------- | ---- | ----------- |
| major | a new NixOS release | `nixos:` |
| minor | a new kernel or Hyprland release (7.4 → 7.5, not 7.4.1 → 7.4.2) | `kernel:`, `hyprland:` |
| patch | the daily update, security fixes, everything else that reaches a machine | `chore(flake):`, `security:`, `action:`, `feat:`, `fix:`, `refactor:`, `perf:`, `revert:` |

Other types (`docs:`, `ci:`, `chore:`) make no release. Write only the patch types
yourself: `.github/workflows/release.yml` runs after every push to `flaked` and
after the daily update, compares framebook and flix with the last tag, and adds
the `nixos:`, `kernel:`, `hyprland:` and `security:` entries, with the CVEs that
are fixed. It then commits the new version and [CHANGELOG.md](CHANGELOG.md) to
`flaked` and tags it, so **pull before your next push**.

```sh
nix run .#commitizen -- commit   # write a commit message step by step
scripts/release.sh --dry-run     # the release that HEAD would get
```

A scope that is a host name, as in `security(flix): ...`, shows the entry on that
host only. If a change needs something done by hand, say so in its own paragraph
in the commit's body:

```
feat(framebook): move Proton Mail to a new profile

action(framebook): Sign in to Proton Mail again.
```

### Security news at login

`nixos/features/changelog.nix` shows the "Action needed", "New releases" and
"Security" entries of each release once per user: as a banner in login shells (SSH
and console), and as a window in Hyprland and GNOME. It also says when a restart
is needed to run the installed kernel. `changelog` shows the whole file, and
`rm ~/.local/state/nixos-config/changelog-seen` brings the notes back at the next
login. The version is part of the name in the boot menu.

### Logo and version in new shells

`nixos/features/fastfetch.nix` shows the NixOS logo with the version of this config
in each new terminal and SSH login, once per terminal. When a login has security
news, that is shown instead. `fastfetch` shows it again at any time.

## Pinned Items

Inputs held back from `nix flake update` because the latest upstream rev breaks
the build. Re-check each entry periodically and remove once upstream lands a
fix.

| Input | Pinned rev | Reason | Upstream tracking |
| ----- | ---------- | ------ | ----------------- |
| `nvf` | `07b57ebc` (2026-05-29) | Kept at the commit the separate neovim repo had. The daily update would otherwise move it to nvf's main branch, where options get renamed and removed. The pin is in the URL in `flake.nix`, so `nix flake update` leaves it alone | [nvf release notes](https://nvf.notashelf.dev/release-notes.html); 26.12 replaces the `theme` options that `config.nix` uses |

### Temporary workarounds

Config that only exists to dodge an upstream bug. Re-check on each
`nix flake update` and delete once the fix ships.

| Workaround | Where | Reason | Upstream tracking |
| ---------- | ----- | ------ | ----------------- |
| `rfkill block bluetooth` around suspend | `nixos/hosts/framebook/default.nix` (`powerManagement.powerDownCommands`/`resumeCommands`) | `btintel_pcie` (Intel Lunar Lake) fails its suspend D-state transition → `-EBUSY` aborts system suspend → dirty resume wedges the Goodix fingerprint sensor (framebook issue #3) | [bluetooth-next PR #834](https://github.com/bluez/bluetooth-next/pull/834) series (unmerged as of 2026-09); `docs/framebook-issues.md` §3 |
| `pkgs.master.devenv` | `nixos/features/cli/default.nix`, `home-manager/cli/default.nix` | devenv 2.4.0 builds its Nix 2.35 fork against `nixComponents_git`, which moved to libgit2 2.x, so it no longer compiles. Go back to `devenv` / `pkgs.unstable.devenv` | Fixed on nixpkgs master (`nixComponents_2_35`); not in `nixpkgs-unstable` as of 2026-12-29 |
| `pkgs.master.proton-vpn` | `home-manager/framebook.nix` | proton-vpn 4.22.0 fails the new `pythonMetadataCheckPhase` (its Python project is called `proton-vpn-gtk-app`). Go back to `pkgs.proton-vpn` | Fixed on nixpkgs master (`dontCheckPythonMetadata`); not in `nixpkgs-unstable` as of 2026-12-29 |
| Patched `vulnix` | `pkgs/vulnix.nix`, used by `scripts/vulnix-scan.sh` | vulnix 1.12.5 does not see the patches of packages built with `__structuredAttrs`, so CVEs that nixpkgs has patched show up as open. Drop the patch, but keep the `productNames` and `upstreamVersions` tables: they make the scan cover packages that NVD lists under another name or version | Fixed upstream in [3596c69](https://github.com/nix-community/vulnix/commit/3596c6974446200e7f30af0c0f60b021044d0192), after 1.12.5 |
| `jellyfin-ffmpeg` 8.1.4-1 | `overlays/default.nix` (`modifications`) | nixpkgs has 8.1.3-2; ffmpeg 8.1.4 fixes about 150 CVEs. The overlay turns itself off once nixpkgs has 8.1.4-1 or newer; delete it then | On nixpkgs master; not in `nixpkgs-unstable` as of 2026-12-30 |
| `jellyfin-ffmpeg` CVE patches | `overlays/default.nix` (`modifications`), `overlays/jellyfin-ffmpeg/` | Fixes for 6 CVEs that are on FFmpeg master but in no 8.1 release; a crafted media file can trigger 4 of them in Jellyfin. The patches turn themselves off at 8.1.5; delete them then, and check in the CVE scan that 8.1.5 has the fixes | FFmpeg `release/8.1` has none of them as of 2026-12-30 |
| Patched `commitizen` | `pkgs/commitizen.nix`, used by `scripts/release.sh` | commitizen 4.19.4 asks for `deprecated` below 2, nixpkgs has 3, so it does not build; two snapshot tests also fail with the newer pytest-regressions. Go back to `pkgs.commitizen` | [nixpkgs #607918](https://github.com/NixOS/nixpkgs/issues/607918), open as of 2027-01-01 |
| avahi socket for root only | `nixos/hosts/framebook/default.nix` (`systemd.sockets.avahi-daemon`) | CVE-2025-59529: a local program can block mDNS by filling the socket | [avahi PR #975](https://github.com/avahi/avahi/pull/975), a draft as of 2026-12-30 |
| `marksman` on .NET 10 | `pkgs/neovim/marksman.nix` | nixpkgs builds marksman for .NET 9, which is end of life. It turns itself off once nixpkgs has marksman 2026-12-18, which is made for .NET 10; then delete the file and the `marksman` lines in `pkgs/neovim/default.nix` | nixpkgs master still has 2026-02-08 as of 2026-12-30 |
| Patched `power-profiles-daemon` | `nixos/features/performance-on-ac.nix` | After a reboot, 0.30 forgets the saved profile when a hold ends, so unplugging framebook would always give balanced. The patch turns itself off at the next release; delete it then | Fixed upstream in [96e23f2b](https://gitlab.freedesktop.org/upower/power-profiles-daemon/-/commit/96e23f2b3cec3b158230a4354e5fc2733e5b6e73), after 0.30 |
| Patched `wayle` | `overlays/default.nix` (`modifications`), `overlays/wayle/` | wayle's on-screen bar shows only what wayle tracks itself, so not the brightness of an external monitor. The patch adds the D-Bus method `com.wayle.Shell1.OsdSlider`, which `pkgs/monitor-brightness.nix` calls. It applies to wayle 0.7.1 on x86_64 only: with a newer version the keys still work, but the bar is gone until the patch is moved to it | Not fixed as of 2027-01-01: [wayle #267](https://github.com/wayle-rs/wayle/issues/267) asks for DDC/CI support; [wayle PR #343](https://github.com/wayle-rs/wayle/pull/343) adds `wayle osd`, but only for devices that wayle tracks |

## Building the System

### First Time Setup

For NixOS systems:

```bash
sudo nixos-rebuild switch --flake '.#<hostname>'
```

For Darwin (macOS) systems:

```bash
nix run --experimental-features "nix-command flakes" nix-darwin -- switch --flake .#<hostname>
```

### After Initial Setup

Once experimental features for flakes are enabled, use these convenient aliases:

#### Apply new configurations:

```bash
switch
```

#### Update system packages and configurations:

```bash
nix flake update
```

or

```bash
nix flake update nixpkgs-unstable
```

#### Test configurations without switching:

```bash
sudo nixos-rebuild test --flake '.#<host>'
```

#### Clean up old generations:

```bash
sudo bash trim-generations.sh <n items> <n days> [user|home-manager|channels|system]
```

If `/nix/store` is far bigger than your current system closure even after
trimming generations, the space is pinned by live GC roots (usually per-project
`devenv`/`direnv` shells and stray `result` symlinks). See
[`docs/reclaiming-store-space.md`](docs/reclaiming-store-space.md) for how to
find and clear them.

## Cache

```
nix store sign --recursive --key-file ~/.config/nix/secret.key /run/current-system
```

```
nix copy --to 's3://nix-cache' /run/current-system
```
