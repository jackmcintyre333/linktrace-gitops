#!/usr/bin/env bash
# Work out the next semantic version from Conventional Commit messages.
#
#   scripts/next_version.sh            # human-readable summary
#   scripts/next_version.sh --github   # also append to $GITHUB_OUTPUT
#
# Scans every commit since the latest vX.Y.Z tag (or the whole history when
# there is no tag yet, starting from 0.0.0):
#
#   BREAKING CHANGE / BREAKING-CHANGE at the start of any line,
#   or a "type!:" subject (e.g. "feat!: drop v1 API")  -> major
#   feat: / feat(scope):                                -> minor
#   fix:  / fix(scope):                                 -> patch
#
# Anything else (chore, docs, merge commits, ...) does not trigger a release.

set -euo pipefail

latest_tag=$(git describe --tags --abbrev=0 --match 'v[0-9]*.[0-9]*.[0-9]*' 2>/dev/null || true)

if [[ -n "$latest_tag" ]]; then
  current=${latest_tag#v}
  range="${latest_tag}..HEAD"
else
  current="0.0.0"
  range="HEAD"
fi

IFS=. read -r major minor patch <<<"$current"

bump=none
rank() { case $1 in major) echo 3 ;; minor) echo 2 ;; patch) echo 1 ;; *) echo 0 ;; esac; }
raise() { if (( $(rank "$1") > $(rank "$bump") )); then bump=$1; fi; }

# %x1e separates commits so multi-line bodies stay attached to their subject.
while IFS= read -r -d $'\x1e' message; do
  message=${message#$'\n'}
  [[ -z "$message" ]] && continue
  subject=${message%%$'\n'*}

  if grep -qE '^BREAKING[ -]CHANGE' <<<"$message" \
     || grep -qE '^[a-zA-Z]+(\([^)]*\))?!:' <<<"$subject"; then
    raise major
    break
  elif grep -qE '^feat(\([^)]*\))?:' <<<"$subject"; then
    raise minor
  elif grep -qE '^fix(\([^)]*\))?:' <<<"$subject"; then
    raise patch
  fi
done < <(git log --format='%B%x1e' "$range")

case $bump in
  major) next="$((major + 1)).0.0" ;;
  minor) next="${major}.$((minor + 1)).0" ;;
  patch) next="${major}.${minor}.$((patch + 1))" ;;
  none)  next="$current" ;;
esac

release=false
[[ $bump != none ]] && release=true

echo "current=$current"
echo "next=$next"
echo "bump=$bump"
echo "release=$release"

if [[ "${1:-}" == "--github" && -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "current=$current"
    echo "next=$next"
    echo "bump=$bump"
    echo "release=$release"
  } >>"$GITHUB_OUTPUT"
fi
