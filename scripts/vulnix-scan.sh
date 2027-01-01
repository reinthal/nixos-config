#!/usr/bin/env bash
set -uo pipefail

# Scans a NixOS system's runtime closure for known CVEs with vulnix and prints a
# markdown table sorted by CVSS score. Used by .github/workflows/vulnix.yml and
# runnable locally.
#
#   scripts/vulnix-scan.sh                 # build + scan this host's flake config
#   scripts/vulnix-scan.sh framebook       # build + scan another host
#   scripts/vulnix-scan.sh --system        # scan the running /run/current-system
#   scripts/vulnix-scan.sh -f <flake> flix # scan a host as another commit has it
#   scripts/vulnix-scan.sh -o out.json relay   # also keep the raw vulnix JSON
#   scripts/vulnix-scan.sh -w -o out.json relay   # with the whitelisted packages
#
# Applies vulnix-whitelist.toml from the repo root if it exists. With -f, the
# vulnix and the whitelist still come from this checkout.
# Exit code follows vulnix: 0 nothing found, 2 vulnerabilities found, else error.

usage() {
  sed -n '4,18p' "$0" | sed 's/^# \{0,1\}//'
}

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
host="$(hostname)"
json_out=""
flake="$REPO_DIR"
system=false
show=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h | --help) usage; exit 0 ;;
    -s | --system) system=true ;;
    -o | --output) json_out="$2"; shift ;;
    -f | --flake) flake="$2"; shift ;;
    -w | --show-whitelisted) show=(--show-whitelisted) ;;
    -*) echo "unknown option: $1" >&2; usage >&2; exit 1 ;;
    *) host="$1" ;;
  esac
  shift
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if $system; then
  target=/run/current-system
  label="$(hostname) (current system)"
else
  # The out-link is a GC root, so the closure stays valid while vulnix reads it.
  nix build -L --out-link "$tmp/result" \
    "$flake#nixosConfigurations.$host.config.system.build.toplevel" || exit 1
  target="$tmp/result"
  label="$host"
fi

wl=()
[[ -f "$REPO_DIR/vulnix-whitelist.toml" ]] && wl=(--whitelist "$REPO_DIR/vulnix-whitelist.toml")

# vulnix fetches the NVD feeds with a 10 s timeout and no retry, so one slow
# response from nvd.nist.gov aborts the scan. Retry with a growing pause.
# It exits 2 both for findings and for some internal errors; only a run that
# printed a JSON list counts as a scan.
#
# This runs the flake's own vulnix (pkgs/vulnix.nix), because the one in nixpkgs
# reports CVEs that nixpkgs has patched.
attempts=5
for ((i = 1; i <= attempts; i++)); do
  nix run "$REPO_DIR#vulnix" -- --closure --json "${show[@]}" "${wl[@]}" "$target" > "$tmp/vulnix.json"
  rc=$?
  # Everything it found is whitelisted.
  [[ $rc -eq 1 && ${#show[@]} -gt 0 ]] && rc=0
  if [[ $rc -eq 0 || $rc -eq 2 ]] && jq -e 'type == "array"' "$tmp/vulnix.json" > /dev/null 2>&1; then
    break
  fi
  echo "vulnix attempt $i/$attempts failed (exit code $rc)" >&2
  if ((i == attempts)); then
    exit 1
  fi
  sleep $((i * 30))
done

[[ -n "$json_out" ]] && cp "$tmp/vulnix.json" "$json_out"

echo "### vulnix: $label ($(jq 'map(select(.affected_by != [])) | length' "$tmp/vulnix.json") affected packages)"
echo
echo "| Max CVSS | Package | CVEs |"
echo "|---:|---|---|"
# cvssv3_basescore also lists whitelisted CVEs; score the open ones only.
jq -r '
  map(select(.affected_by != []) + {max: ([.cvssv3_basescore[.affected_by[]]] | max // 0)})
  | sort_by(-.max)[]
  | "| \(.max) | \(.name) | \(.affected_by | join(", ")) |"
' "$tmp/vulnix.json"

exit "$rc"
