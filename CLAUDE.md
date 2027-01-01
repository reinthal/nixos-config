# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with
code in this repository.

## MCP Server

Always use the MCP-NixOS server tools for package and configuration lookups.
The server is named `nixos` and exposes two tools:

- `mcp__nixos__nix` - Main query tool with `action` (search|info|options) and
  `source` (nixos|home-manager|darwin|flakes|wiki|nix-dev|noogle) parameters
- `mcp__nixos__nix_versions` - Get package version history from NixHub

Common usage patterns:
- **Package search**: `action: search, source: nixos`
- **Home Manager options**: `action: options, source: home-manager`
- **Darwin/macOS options**: `action: options, source: darwin`
- **Flake packages**: `action: search, source: flakes`
- **Version pinning**: use `mcp__nixos__nix_versions`

Prefer MCP tools over WebSearch for all NixOS, Home Manager, and nix-darwin queries.
Always use the MCP-NixOS tools to confirm specific package names, module configuration options, or when creating new modules.

## Development Commands

### Primary Commands

- `switch` - Apply new configurations to current system
- `nix flake update` - Update all flake inputs
- `./trim-generations.sh` - Clean up old system generations (supports --user,
  --home-manager, --channels, --system flags)
- `darwin-rebuild switch --flake .#mbp` - Build macOS config

### Testing Changes

- `nixos-rebuild test --flake .#<host>` - Test configuration without switching
- `nix build .#nixosConfigurations.<host>.config.system.build.toplevel` - Build
  system without applying

## Architecture

### Repository Structure

This is a multi-host NixOS flake configuration supporting both NixOS and Darwin
systems.

**Core Directories:**

- `nixos/` - System-level configurations with hosts/ and features/
  subdirectories
- `home-manager/` - User-level configurations including GUI, CLI, and desktop
  environments
- `darwin/` - macOS/nix-darwin system configuration
- `modules/` - Reusable nixos/ and home-manager/ modules
- `pkgs/` - Custom packages (accessed as `pkgs.local-pkgs.<name>`)
  - `pkgs/neovim/` - Neovim built with nvf, settings in `config.nix`. Run it with
    `nix run .#neovim`
- `overlays/` - Package modifications and channel overlays
- `secrets/` - SOPS-encrypted secrets

### Host Types

**NixOS hosts** (defined in `nixos/hosts/`):

- `workstation` - Desktop system
- `seed` - Specialized system with S3FS music bucket mounting
- `build` - x86 Proxmox VM for builds (NVIDIA, Steam, dev tools)
- `relay` - Tor exit node with high-load server tuning
- `flix` - Media server (Jellyfin, Navidrome)
- `nixbook` - Apple Silicon laptop (Asahi Linux via apple-silicon input)
- `framebook` - Framework laptop (Intel); Hyprland or GNOME, picked in ReGreet

**Darwin host**:

- `mbp` - macOS system (nix-darwin, aarch64-darwin)

**Standalone Home Manager**:

- `kog@cli` - CLI-only config for non-NixOS systems (x86_64-linux)
- `kog@cli-aarch64` - CLI-only config for non-NixOS systems (aarch64-linux)
- `ubuntu@lambda` - Lambda GPU servers with CUDA symlinks (x86_64-linux)

Run with: `nix run nixpkgs#home-manager -- switch --flake .#kog@cli-aarch64 --impure`
(Replace `kog@cli-aarch64` with `kog@cli` for x86_64 systems)

### Key Configuration Patterns

- `nixos/common.nix` - Extended baseline with fonts and utilities
- `nixos/minimal.nix` - Minimal baseline for headless systems
- `home-manager/` configs are modular by function (gui/, cli/, hyprland/, etc.)
- Features are organized in `nixos/features/` and imported selectively per host

### Desktop Environments

- Hyprland with custom icons and Pyprland integration

### Security & Secrets

- SOPS for secrets management with `secrets/shhh.yaml`
- GPG and Yubikey support configured
- Secrets referenced via `config.sops.secrets.<name>.path`
- **IMPORTANT**: Never decrypt secrets files with `sops -d`. To check what secret keys exist, use `cat secrets/shhh.yaml` - keys are visible but values are encrypted

#### Security Boundary: NixOS vs Home Manager

**CRITICAL SECURITY RULE**: Maintain strict separation between system (root) and user configurations.

- **NixOS configuration** (`nixos/`): System-level, root-owned, immutable
  - Scripts run as root MUST be defined in `pkgs/` or `nixos/`
  - Secrets for root processes go in `nixos/features/sops.nix`
  - Never use home-manager configurations for root processes

- **Home Manager** (`home-manager/`): User-level, user-writable
  - Scripts and configs here can be modified by the user
  - Using these for root processes creates privilege escalation risk
  - Secrets here are for user processes only

**Examples:**
- ✅ System script in `pkgs/cache-upload.nix` → `environment.systemPackages`
- ✅ Root secrets in `nixos/features/sops.nix` → `/etc/` or `/root/`
- ❌ Root using scripts from `home-manager/scripts/` (privilege escalation)
- ❌ Root using secrets from `home-manager/sops.nix` (security boundary violation)
- ❌ Scripts with fallback to user paths (e.g., checking `~/.config` then `/etc`)

**Why this matters:**
- If root scripts trust user-writable files, users can inject malicious code/keys
- Example: signing key in `~/.config` allows user to sign malicious packages as trusted
- Always enforce single source of truth for root operations

### Vulnerability Check for New Packages

Whenever a package is added to any config (system packages, home-manager,
`pkgs/`, overlays, a new `programs.*`/`services.*` that pulls one in), scan
that package with vulnix **without** the whitelist, so already-accepted CVEs
are visible too, and decide from the result whether it should be added:

```sh
p=$(nix build .#nixosConfigurations.<host>.pkgs.<pkg> --no-link --print-out-paths | head -1)
nix run .#vulnix -- --closure --json "$p" \
  | jq -r '.[] | "\(.name) \([.cvssv3_basescore[.affected_by[]]] | max // 0) \(.affected_by | join(","))"'
```

(Exit code 2 just means findings. For home-manager-only or Darwin packages use
the matching `pkgs` set; for a custom package build `pkgs.local-pkgs.<name>`.)

- Look at what the new package itself adds, not what the closure shares with
  the system already (glibc etc.).
- Check each finding above CVSS 8 against its NVD record: vulnix matches on
  package name only, so many are false positives for unrelated software.
- State the decision and the reason: add, add with a `vulnix-whitelist.toml`
  entry (false positive, or accepted with the reason written in the comment),
  or do not add / propose an alternative. Ask before whitelisting a true
  positive as accepted.

**Commits made outside the session:** at the start of a session, check
`git log` for commits made since the last reviewed one (the hash is kept in
memory as `vulnix-last-reviewed-commit`). If any of them add packages, run the
same check on those packages, report the findings, and update the stored hash.
Do this before starting on the requested task, but do not block on it.

The weekly CI scan (`.github/workflows/vulnix.yml`, `scripts/vulnix-scan.sh`)
covers the whole framebook and flix closures with the whitelist applied; this check is
the per-package gate before something gets in.

### Releases and Changelog

Versions, tags and `CHANGELOG.md` come from commit messages through commitizen
(`.cz.toml`, README "Releases"). `.github/workflows/release.yml` makes the release
after every push to `flaked`; never bump the version, tag or edit `CHANGELOG.md`
by hand in a change.

- Use `feat`, `fix`, `security`, `refactor`, `perf` or `revert` for what reaches a
  machine (patch release), and `docs`, `ci`, `test` or `chore` for what does not.
- Do not write `nixos:`, `kernel:` or `hyprland:` entries, or `security:` entries
  for CVEs that a version update fixes: `scripts/release-notes.py` finds those.
  Write `security(<host>): ...` for fixes it cannot see: a changed setting, or an
  update that fixes CVEs and adds them to the whitelist for the new version.
- `security` and `action` entries are shown to the user at login. Write them for a
  reader who does not know the code, in one sentence.
- If the user has to do something after the deploy, add a paragraph
  `action(<host>): ...` to the commit's body.

### Pinned Inputs

Some flake inputs are deliberately held back from `nix flake update` because
the latest upstream rev breaks the build. The authoritative list lives in
README.md under "Pinned Items".

**Before running `nix flake update` or proposing input bumps:**
- Check README.md "Pinned Items" for inputs that must stay pinned.
- If `nix flake update` would advance a pinned input, restore it with:
  `nix flake lock --override-input <name> github:<owner>/<repo>/<rev>`
- When a pinned input is restored upstream (PR merged, build green), remove
  the entry from README.md and let the next `nix flake update` advance it.
- When adding a new pin, record it in README.md with: rev, reason, and the
  upstream issue/PR URL so the pin can be lifted later.

### Binary Caches

- Private: `https://tree-ams5-0003.secure.backblaze.com/reinthal-nix-store`
- Official: `https://cache.nixos.org`
- Community: `https://nix-community.cachix.org`

### Package Channels

The primary `nixpkgs` input tracks `nixpkgs-unstable`. Two additional channels
are available via overlays:

- `pkgs.unstable` - explicit nixos-unstable snapshot (`nixpkgs-unstable` input)
- `pkgs.master` - bleeding-edge master branch (`nixpkgs-master` input)

There is no stable channel. Use `pkgs.unstable.<package>` or
`pkgs.master.<package>` when a specific channel is needed.

### Overlays

To add a new package override overlay in `overlays/default.nix`:

```nix
modifications = final: prev: {
  example = prev.example.overrideAttrs (oldAttrs: {
    # patches, version changes, compilation flags, etc.
  });
};
```

Then add `outputs.overlays.modifications` to the `nixpkgs.overlays` list in
each home-manager/host config that needs it, and to the `overlays` list in
each standalone `homeConfigurations` entry in `flake.nix`.
