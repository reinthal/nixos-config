# Scripts

Scripts and custom commands in this repo, grouped by where they live and how
they reach your `PATH`.

- **Bootstrap / maintenance** — plain shell scripts, run directly from the repo.
- **Custom packages** (`pkgs/`) — built as `pkgs.local-pkgs.<name>`; on `PATH`
  only if added to a `home.packages` / `environment.systemPackages`.
- **Home Manager commands** (`home-manager/scripts/`) — packaged with
  `writeShellScriptBin` and added to `home.packages`, so they are always on the
  user's `PATH` after a `switch`.

---

## Bootstrap / maintenance

### `scripts/bootstrap-home-manager.sh`

Bootstraps a non-NixOS Linux host (Ubuntu/Debian, containers included) with Nix
+ Home Manager and this repo's CLI config.

- Single-user (`--no-daemon`) Nix — works without systemd (Docker/Kubernetes).
- Runs as root or as an unprivileged user with `sudo`.
- Picks the flake config by: `FLAKE_CONFIG` env override → known user
  (`q_alexander` → `q_alexander@cw-login`) → arch + GPU-host heuristic (`kog@cli`, `kog@cli-aarch64`,
  `ubuntu@lambda`).
- On GPU hosts, symlinks NVIDIA/CUDA driver libs into `/run/opengl-driver/lib`.
- Enables sshd `StreamLocalBindUnlink` so a client can forward its gpg-agent
  socket in (see `setup-gpg-forward`).

```bash
# on the target host
./scripts/bootstrap-home-manager.sh
# force a specific config
FLAKE_CONFIG="q_alexander@cw-login" ./scripts/bootstrap-home-manager.sh
```

### `trim-generations.sh`

Cleans up old generations to reclaim disk.

```bash
./trim-generations.sh [--user] [--home-manager] [--channels] [--system]
```

---

## Custom packages (`pkgs/`)

Access as `pkgs.local-pkgs.<name>`. Build ad-hoc with
`nix build .#nixosConfigurations.<host>.pkgs.local-pkgs.<name>`.

### `setup-gpg-forward`

One-shot setup for **gpg-agent forwarding over SSH**. Run from the machine
holding the Yubikey (e.g. nixbook); makes a remote host sign/decrypt with this
machine's key over a forwarded agent socket.

Does: launch the local agent + confirm its restricted `.extra` socket → enable
remote sshd `StreamLocalBindUnlink` (needs passwordless sudo on the remote) →
import the public key on the remote and mark it ultimately trusted → verify by
signing a test message through the forward. The `RemoteForward` line itself is
declarative in `home-manager/gpg/forward-gpg-agent.nix`.

```bash
setup-gpg-forward <user@host> [gpg-key-id-or-email]
# KEY defaults to git user.signingkey, then $GPG_KEY
setup-gpg-forward cw-login
```

`aligned-intelligence` doesn't need it: `home-manager/gpg/forwarded.nix` and its
host config do the same. `flix` has no signing on purpose: nothing there needs it,
and Jellyfin runs as the same user.

The newest connection to a machine holds the agent. When it closes, signing in
older sessions says "No agent running" until you connect once more.

### `yubikey-guard`

Shows a notification while the YubiKey waits for a touch: what it is for (sudo, SSH
login, signature, decryption), and which machine or local command asks. Runs as a
user service between gpg-agent and everything that uses it
(`home-manager/gpg/guard.nix`), one request at a time, so that the touch always
belongs to the notification on screen.

Machines listed in `home-manager/gpg/forward-gpg-agent.nix` can only ask for
signatures and sudo. Anything else, such as logging in to a third machine with the
forwarded key, is refused, with a notification. A machine reached with `ssh -A` isn't
known by name and may also ask for logins; the notification then says "another
machine" and shows the `ssh` command.

It can't say which program asks on another machine, because that machine would have
to be trusted to tell the truth. Websites (passkeys) and disk unlocking don't go
through gpg-agent, so they get no notification.

```bash
journalctl --user -u yubikey-guard   # what was asked, and how it ended
```

### `timer-bar`

Waybar countdown module + daemon. Simple countdown or looping pomodoro, picked
from a fuzzel menu. Work/rest lengths set in `pkgs/default.nix`, overridable via
`TIMER_WORK_MIN` / `TIMER_REST_MIN`.

```bash
timer-bar [menu|status|stop]
```

### Other `pkgs/` entries

- `custom-fonts` — packaged local fonts.
- `hyprland-keybindings-menu` — fuzzel cheat-sheet of Hyprland keybindings.
- `wrapWine` / `kindle_1_17` — Wine wrapper helper and a wrapped Kindle app.

---

## System commands (`nixos/features/deploy-checkout.nix`)

On every NixOS host via `environment.systemPackages`.

| Command | What it does |
|---|---|
| `switch` | Syncs the root-owned `/etc/nixos-config` to `origin/flaked` (`nixos-config-sync.service`), then runs `nixos-rebuild switch --flake /etc/nixos-config#$HOSTNAME`, both in one `sudo`. The sync refuses commits not signed by the YubiKey or GitHub's web-flow key, so commit (signed) and push first; it warns about uncommitted/unpushed work in `~/nixos-config`. To try an unpushed change: `sudo nixos-rebuild test --flake ~/nixos-config#$HOSTNAME`. Clears a stale Firefox search backup first. |

`sudo` takes only a touch of the YubiKey, no password or fingerprint, in every
session and every time (`nixos/features/yubikey-sudo.nix`). Over SSH it asks the YubiKey in the
laptop you connect from. That works for the machines in
`home-manager/gpg/forward-gpg-agent.nix`. `ssh -A` works for others, but lets them
ask for logins to any machine too.

---

## Home Manager commands (`home-manager/scripts/`)

On the user's `PATH` after `switch`.

| Command | What it does |
|---|---|
| `cache-upload [paths...]` | Sign store paths with the SOPS-deployed key and push to the B2 binary cache. No args → current system closure. |
| `secret <file>` | GPG-encrypt `<file>` to `$KEYID` → `<file>.<timestamp>.enc` (armored). |
| `reveal <file>.enc` | GPG-decrypt back to the original filename. |
| `yswitch` | Provision a duplicate Yubikey with the GPG keys (`switch-keys`). |
| `awww-wallpaper` | Set a random wallpaper from `~/Pictures/Wallpapers` via `awww`. |
| `toggle-scratchpad` | Toggle the Hyprland scratchpad (kitty dropdown via `hdrop`). |
| `start` | Hyprland startup: cursor theme + keyboard layout. |
| `gamemode` | Toggle Hyprland eye-candy (animations/blur/gaps/rounding) off/on for performance. |
| `khal-notify` | Desktop-notify calendar events in the next 15 min (`khal`), deduped via a state file. Run from a timer. |
