#!/usr/bin/env bash
set -euo pipefail

# Makes a release of this repo with commitizen: a new version in .cz.toml, its
# section in CHANGELOG.md and a tag. Run by .github/workflows/release.yml after
# every push to flaked and after the daily update. See README "Releases".
#
#   scripts/release.sh --dry-run   # show the release that HEAD would get
#   scripts/release.sh             # also commit and tag it on GitHub (CI)
#
# Without --dry-run it needs GH_TOKEN, GITHUB_REPOSITORY and GITHUB_REF_NAME.

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
dry_run=false
[[ "${1:-}" == --dry-run ]] && dry_run=true

# Work in a clone: commitizen makes its own commit and tag, which stay there.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
git clone --quiet "$REPO_DIR" "$tmp/repo"
cd "$tmp/repo"
git config user.name release
git config user.email release@localhost
git config commit.gpgsign false
git config tag.gpgsign false

cz="$(nix build --no-link --print-out-paths "$tmp/repo#commitizen^out")/bin/cz"

create_tag() { # <tag> <commit>
  $dry_run || gh api "repos/$GITHUB_REPOSITORY/git/refs" \
    -f "ref=refs/tags/$1" -f "sha=$2" --jq '"tagged \(.ref) at \(.object.sha)"'
}

head="$(git rev-parse HEAD)"
version="$("$cz" version --project)"
tag="v$version"
if ! git rev-parse --quiet --verify "refs/tags/$tag" > /dev/null; then
  # The first release, or a run that stopped between the commit and the tag.
  commit="$(git log -1 --first-parent --format=%H -- .cz.toml)"
  create_tag "$tag" "$commit"
  git tag "$tag" "$commit"
fi

if git diff --quiet "$tag" HEAD -- . ':!*.md' ':!.github' ':!scripts' ':!vulnix-whitelist.toml'; then
  echo "No change to the machines since $tag"
  exit 0
fi

notes="$(scripts/release-notes.py "$tag" HEAD)"
# shellcheck disable=SC2016 # commitizen fills these in
message='bump: version $current_version → $new_version'
if [[ -n "$notes" ]]; then
  # One paragraph per note. commitizen reads them from a commit, which is not
  # pushed; the release commit has them in its message.
  notes="${notes//$'\n'/$'\n\n'}"
  git commit --quiet --allow-empty --message "$notes"
  message+=$'\n\n'"$notes"
fi

rc=0
"$cz" bump --yes --bump-message "$message" || rc=$?
if [[ $rc -eq 21 ]]; then # NO_COMMITS_TO_BUMP
  echo "Nothing to release since $tag"
  exit 0
elif [[ $rc -ne 0 ]]; then
  exit "$rc"
fi

if $dry_run; then
  git --no-pager show HEAD
  exit 0
fi

# Committed through the GraphQL API, so that GitHub signs it: the machines refuse
# an unsigned commit (nixos/features/deploy-checkout.nix). expectedHeadOid makes
# it fail if the branch moved; the push that moved it starts a new run.
#
# The files go through $tmp, because CHANGELOG.md outgrows what fits in an argument.
git diff --name-only HEAD^ HEAD | while read -r f; do
  base64 -w0 "$f" > "$tmp/contents"
  jq -n --arg path "$f" --rawfile contents "$tmp/contents" '{$path, $contents}'
done > "$tmp/additions"
# shellcheck disable=SC2016 # $input is a GraphQL variable
oid="$(jq -n \
  --arg query 'mutation($input: CreateCommitOnBranchInput!) {
    createCommitOnBranch(input: $input) { commit { oid } } }' \
  --arg repo "$GITHUB_REPOSITORY" \
  --arg branch "$GITHUB_REF_NAME" \
  --arg head "$head" \
  --arg headline "$(git log -1 --format=%s)" \
  --arg body "$(git log -1 --format=%b)" \
  --slurpfile adds "$tmp/additions" \
  '{query: $query, variables: {input: {
    branch: {repositoryNameWithOwner: $repo, branchName: $branch},
    expectedHeadOid: $head,
    message: {headline: $headline, body: $body},
    fileChanges: {additions: $adds}
  }}}' \
  | gh api graphql --input - --jq .data.createCommitOnBranch.commit.oid)"
create_tag "v$("$cz" version --project)" "$oid"
