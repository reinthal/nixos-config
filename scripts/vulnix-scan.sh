#!/usr/bin/env bash
set -uo pipefail

# Scans a NixOS system's runtime closure for known CVEs with vulnix and prints a
# markdown table sorted by CVSS score. Used by .github/workflows/vulnix.yml and
# runnable locally.
#
#   scripts/vulnix-scan.sh                 # build + scan this host's flake config
#   scripts/vulnix-scan.sh framebook       # build + scan another host
#   scripts/vulnix-scan.sh --system        # scan the running /run/current-system
#   scripts/vulnix-scan.sh -o out.json relay   # also keep the raw vulnix JSON
#
# Applies vulnix-whitelist.toml from the repo root if it exists.
# Exit code follows vulnix: 0 nothing found, 2 vulnerabilities found, else error.

usage() {
  sed -n '4,14p' "$0" | sed 's/^# \{0,1\}//'
}

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
host="$(hostname)"
json_out=""
system=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h | --help) usage; exit 0 ;;
    -s | --system) system=true ;;
    -o | --output) json_out="$2"; shift ;;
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
    "$REPO_DIR#nixosConfigurations.$host.config.system.build.toplevel" || exit 1
  target="$tmp/result"
  label="$host"
fi

wl=()
[[ -f "$REPO_DIR/vulnix-whitelist.toml" ]] && wl=(--whitelist "$REPO_DIR/vulnix-whitelist.toml")

# vulnix fetches the NVD feeds with a 10 s timeout and no retry, so one slow
# response from nvd.nist.gov aborts the scan. Retry with a growing pause.
# It exits 2 both for findings and for some internal errors; only a run that
# printed a JSON list counts as a scan.
attempts=5
for ((i = 1; i <= attempts; i++)); do
  nix run nixpkgs#vulnix -- --closure --json "${wl[@]}" "$target" > "$tmp/vulnix.json"
  rc=$?
  if [[ $rc -eq 0 || $rc -eq 2 ]] && jq -e 'type == "array"' "$tmp/vulnix.json" > /dev/null 2>&1; then
    break
  fi
  echo "vulnix attempt $i/$attempts failed (exit code $rc)" >&2
  if ((i == attempts)); then
    exit 1
  fi
  sleep $((i * 30))
done

# vulnix skips CVEs whose number is in the name of an applied patch, but it reads
# only the `patches` environment variable. Most of nixpkgs now builds with
# __structuredAttrs, where that variable is empty, so patched CVEs show up as
# open. Read the patch list from the derivation and apply the same rule here:
# matching CVEs move from "affected_by" to "patched".
patched='{}'
while read -r drv; do
  cves=$(nix derivation show "$drv" 2> /dev/null |
    jq -r '[.. | objects | .patches?, (.__json? // empty | fromjson | .patches?)] | tostring' |
    grep -oiE 'CVE-[0-9]{4}-[0-9]+' | tr '[:lower:]' '[:upper:]' | sort -u | jq -R . | jq -sc .)
  patched=$(jq -c --arg d "$drv" --argjson c "${cves:-[]}" '.[$d] = $c' <<< "$patched")
done < <(jq -r '.[].derivation // empty' "$tmp/vulnix.json")
jq --argjson p "$patched" '
  map(($p[.derivation // ""] // []) as $fixed
    | .patched = [.affected_by[] | select(IN($fixed[]))]
    | .affected_by -= $fixed)' "$tmp/vulnix.json" > "$tmp/all.json"
jq 'map(select(.affected_by != []))' "$tmp/all.json" > "$tmp/vulnix.json"
[[ $(jq length "$tmp/vulnix.json") -eq 0 ]] && rc=0

[[ -n "$json_out" ]] && cp "$tmp/vulnix.json" "$json_out"

echo "### vulnix: $label ($(jq length "$tmp/vulnix.json") affected packages)"
echo
echo "Left out, patched in nixpkgs: $(jq -r '
  [.[] | select(.patched != []) | "\(.name) (\(.patched | length))"]
  | if . == [] then "none" else join(", ") end' "$tmp/all.json")"
echo
echo "| Max CVSS | Package | CVEs |"
echo "|---:|---|---|"
# cvssv3_basescore also lists whitelisted CVEs; score the open ones only.
jq -r '
  map(. + {max: ([.cvssv3_basescore[.affected_by[]]] | max // 0)})
  | sort_by(-.max)[]
  | "| \(.max) | \(.name) | \(.affected_by | join(", ")) |"
' "$tmp/vulnix.json"

exit "$rc"
