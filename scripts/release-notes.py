#!/usr/bin/env python3
"""Say what changed for framebook and flix between two commits of this repo.

  scripts/release-notes.py v1.0.3 HEAD

Prints one commitizen entry per line (the types are in .cz.toml):

  nixos: NixOS 27.05 -> 27.11
  kernel(framebook): Linux 7.4 -> 7.5
  security(flix): ffmpeg 9.1 -> 9.1.1 fixes 26 CVEs, the worst CVE-2026-151018 (scored 7.0)

Used by scripts/release.sh. It builds both hosts at both commits and scans them
with scripts/vulnix-scan.sh, so both scans know the same CVEs and use the
whitelist of this checkout. A CVE counts as fixed if the old system has it and
the new one does not. It does not count if it is whitelisted for the new version
only: then the whitelist made the difference, and not the update.
"""

import json
import re
import subprocess
import sys
import tempfile
from collections import defaultdict
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
HOSTS = ["framebook", "flix"]
# Nearly every release of these fixes vulnerabilities, and NVD often lists them
# days later. So a new version is worth a line even if no CVE is known yet.
# Store name of the package: name to show.
ALWAYS = {"linux": "Linux", "firefox": "Firefox", "chromium": "Chromium"}
MAX_PACKAGES = 6  # with known CVEs, per host; the rest is summed up

FACTS = """c: {
  nixos = c.system.nixos.release;
  kernel = c.boot.kernelPackages.kernel.version;
  hyprland = if c.programs.hyprland.enable then c.programs.hyprland.package.version else null;
}"""


def run(*args, ok=(0,)):
    p = subprocess.run(args, stdout=subprocess.PIPE, text=True, check=False)
    if p.returncode not in ok:
        sys.exit(f"{' '.join(map(str, args))} failed with exit code {p.returncode}")
    return p.stdout


def series(version):
    """7.4.2 -> 7.4: what counts as a new release, and not as an update of one."""
    return ".".join(version.split(".")[:2])


def split_path(path):
    """/nix/store/<hash>-ffmpeg-9.1.1-lib -> (ffmpeg, 9.1.1)"""
    name = Path(path).name[33:]
    m = re.fullmatch(
        r"(\S+?)-([0-9]\S*?)(-(bin|lib|dev|out|man|doc|info|data|modules|static|terminfo|getent))*",
        name,
    )
    return (m[1], m[2]) if m else (name, None)


class System:
    """One host as one commit has it."""

    def __init__(self, rev, host):
        flake = f"git+file://{REPO}?rev={rev}"
        attr = f"{flake}#nixosConfigurations.{host}.config"
        facts = json.loads(run("nix", "eval", "--json", attr, "--apply", FACTS))
        self.nixos = facts["nixos"]
        self.kernel = facts["kernel"]
        self.hyprland = facts["hyprland"]

        with tempfile.NamedTemporaryFile() as f:
            # Exit code 2: it found something.
            scan = REPO / "scripts/vulnix-scan.sh"
            run(scan, "-w", "-f", flake, "-o", f.name, host, ok=(0, 2))
            self.scan = json.load(f)

        top = run(
            "nix", "build", "--no-link", "--print-out-paths",
            f"{attr}.system.build.toplevel",
        ).strip()  # fmt: skip
        self.versions = defaultdict(set)
        for path in run("nix", "path-info", "--recursive", top).split():
            name, version = split_path(path)
            if version:
                self.versions[name].add(version)

    def cves(self):
        return {cve for pkg in self.scan for cve in pkg["affected_by"]}

    def whitelisted(self, label):
        pkgs = (p for p in self.scan if label_of(p["pname"]) == label)
        return {cve for pkg in pkgs for cve in pkg["whitelisted"]}

    def version(self, name, old=""):
        """The version of a package, or the one closest to `old` if it has several."""

        def rank(version):
            a, b = numbers(version), numbers(old)
            same = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
            # Then the shortest: outputs such as chromium-159.0.1-sandbox look like
            # versions too.
            return same, a, -len(version)

        return max(self.versions.get(name, []), key=rank, default=None)


def numbers(version):
    return [int(n) for n in re.findall(r"\d+", version)]


def label_of(name):
    """ffmpeg and ffmpeg-headless are one package to the reader."""
    return re.sub(r"-(headless|unwrapped|minimal|slim)$", "", name)


def security(old, new):
    """Lines about the packages that lost CVEs, the most serious ones first."""
    still_open = new.cves()
    found = {}  # (package, old version, new version) -> {cve: score}
    for pkg in old.scan:
        label = label_of(pkg["pname"])
        key = label, pkg["version"], new.version(pkg["pname"], pkg["version"])
        for cve in set(pkg["affected_by"]) - still_open - new.whitelisted(label):
            found.setdefault(key, {})[cve] = pkg["cvssv3_basescore"].get(cve, 0)

    ranked = sorted(found.items(), key=lambda i: (-max(i[1].values()), -len(i[1]), i[0][:2]))
    lines = []
    for (label, a, b), cves in ranked[:MAX_PACKAGES]:
        name = ALWAYS.get(label, label)
        worst = min(cves, key=lambda c: (-cves[c], c))
        what = worst + (f" (scored {cves[worst]})" if cves[worst] else "")
        if len(cves) > 1:
            what = f"{len(cves)} CVEs, {'the worst' if cves[worst] else 'such as'} {what}"
        if b is None:
            lines.append(f"{name} {a} is gone; it had {what}")
        elif a == b:
            lines.append(f"{name} {a} has a patch for {what}")
        else:
            lines.append(f"{name} {a} → {b} fixes {what}")
    if rest := ranked[MAX_PACKAGES:]:
        cves = {cve for _, c in rest for cve in c}
        lines.append(f"{len(rest)} more packages with {len(cves)} fixed CVEs")

    named = {label for (label, _, _) in found}
    for name, label in ALWAYS.items():
        # A new kernel series gets a line of its own in main().
        if name == "linux":
            a, b = old.kernel, new.kernel
            if series(a) != series(b):
                continue
        else:
            a, b = old.version(name), new.version(name)
        if a and b and a != b and name not in named:
            lines.append(f"{label} {a} → {b}")
    return lines


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    old_rev, new_rev = (
        run("git", "-C", REPO, "rev-parse", f"{r}^{{commit}}").strip() for r in sys.argv[1:]
    )
    old = {h: System(old_rev, h) for h in HOSTS}
    new = {h: System(new_rev, h) for h in HOSTS}

    notes = defaultdict(list)  # (type, text) -> hosts
    for h in HOSTS:
        a, b = old[h], new[h]
        if a.nixos != b.nixos:
            notes["nixos", f"NixOS {a.nixos} → {b.nixos}"].append(h)
        if series(a.kernel) != series(b.kernel):
            notes["kernel", f"Linux {a.kernel} → {b.kernel}"].append(h)
        if a.hyprland and b.hyprland and series(a.hyprland) != series(b.hyprland):
            notes["hyprland", f"Hyprland {a.hyprland} → {b.hyprland}"].append(h)
        for text in security(a, b):
            notes["security", text].append(h)

    for (kind, text), hosts in notes.items():
        # A line without a host is for every machine.
        scope = "" if hosts == HOSTS else f"({hosts[0]})"
        print(f"{kind}{scope}: {text}")


if __name__ == "__main__":
    main()
