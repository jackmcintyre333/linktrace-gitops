#!/usr/bin/env bash
# Fail if any commit in BASE..HEAD has a subject that is not a Conventional
# Commit. scripts/next_version.sh reads these subjects to pick the next
# version, so a malformed one silently skips a release.
#
#   .github/scripts/check-commits.sh <base-sha> <head-sha>
#
# Allowed: type(scope)!: description, with type one of the list below.
# Merge commits are skipped.

set -euo pipefail

base=$1
head=$2
pattern='^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(\([a-z0-9._/-]+\))?!?: .+'

bad=0
while IFS=$'\t' read -r sha parents subject; do
  # More than one parent: a merge commit, whose subject GitHub writes.
  [[ "$parents" == *" "* ]] && continue
  if ! grep -qE "$pattern" <<<"$subject"; then
    echo "::error::${sha::7} is not a Conventional Commit: \"${subject}\""
    bad=1
  fi
done < <(git log --format=$'%H\t%P\t%s' "${base}..${head}")

if (( bad )); then
  cat <<'EOF'
Commit subjects must look like "feat: add X", "fix(api): handle Y" or
"feat!: drop Z" (types: feat fix docs style refactor perf test build ci chore
revert). feat -> minor release, fix -> patch, ! or BREAKING CHANGE -> major.
Reword with `git rebase -i` and force-push the branch.
EOF
  exit 1
fi
echo "All commit subjects are Conventional Commits."
