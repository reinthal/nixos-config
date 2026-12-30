#!/usr/bin/env bash
set -euo pipefail

# Refreshes the pin of a Proton desktop app: looks up the newest Stable release
# in Proton's version.json, downloads the .deb, checks it against Proton's
# published SHA-512, and records version + SRI hash.
#
#   scripts/update-proton-app.sh meet   # pkgs/proton-meet.json, read by pkgs/proton-meet.nix
#   scripts/update-proton-app.sh mail   # pkgs/proton-mail.json, read by overlays/default.nix
#
# Releases that Proton is still rolling out to a part of the users are skipped.
#
# For Meet it also records the Electron major the .deb was built for
# (usr/lib/proton-meet/version): the package runs on nixpkgs' `electron_<major>`,
# and does not build if nixpkgs doesn't have that one yet. Mail runs on the
# Electron that nixpkgs picks for it.
#
# Used by .github/workflows/update-flake.yml; runnable locally.

app="${1:-}"
case "$app" in
  meet | mail) ;;
  *) echo "usage: $0 meet|mail" >&2; exit 1 ;;
esac

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PIN="$REPO_DIR/pkgs/proton-$app.json"
FEED="https://proton.me/download/$app/linux/version.json"

# Re-exec with the tools on PATH if any are missing (e.g. no dpkg-deb locally).
missing=false
for tool in jq curl dpkg-deb sha512sum; do command -v "$tool" >/dev/null || missing=true; done
if $missing && [[ -z "${_UPA_IN_SHELL:-}" ]]; then
  export _UPA_IN_SHELL=1
  exec nix shell --inputs-from "$REPO_DIR" nixpkgs#jq nixpkgs#curl nixpkgs#dpkg nixpkgs#coreutils \
    --command "$0" "$@"
fi

old_version="$(jq -r '.version' "$PIN")"

# Releases are listed newest first (same assumption nixpkgs' proton-pass
# updater makes for Proton's feeds).
release="$(curl -fsSL --retry 3 "$FEED" |
  jq -c '[.Releases[] | select(.CategoryName == "Stable" and .RolloutProportion == 1)] | first')"
version="$(jq -r '.Version' <<<"$release")"
url="$(jq -r '.File[]? | select(.Url | endswith(".deb")) | .Url' <<<"$release")"
sha512="$(jq -r '.File[]? | select(.Url | endswith(".deb")) | .Sha512CheckSum' <<<"$release")"
if [[ -z "$version" || "$version" == null || -z "$url" || -z "$sha512" || "$sha512" == null ]]; then
  echo "error: could not parse latest Stable .deb from $FEED" >&2
  exit 1
fi

if [[ "$version" == "$old_version" ]]; then
  echo "proton-$app $version (unchanged)"
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
deb="$tmp/proton-$app.deb"
curl -fsSL --retry 3 -o "$deb" "$url"

if [[ "$(sha512sum "$deb" | cut -d' ' -f1)" != "$sha512" ]]; then
  echo "error: $url does not match the SHA-512 in $FEED" >&2
  exit 1
fi

hash="$(nix hash file --type sha256 --sri "$deb" 2>/dev/null)"
pin="$(jq -n --arg v "$version" --arg h "$hash" '{version: $v, hash: $h}')"

if [[ "$app" == meet ]]; then
  electron_version="$(dpkg-deb --fsys-tarfile "$deb" | tar -xO "./usr/lib/proton-$app/version")"
  electron="${electron_version%%.*}"
  if [[ ! "$electron" =~ ^[0-9]+$ ]]; then
    echo "error: unexpected Electron version '$electron_version' in .deb" >&2
    exit 1
  fi
  pin="$(jq --arg e "$electron" '. + {electron: $e}' <<<"$pin")"
fi

printf '%s\n' "$pin" >"$PIN"
echo "proton-$app $old_version -> $version"
