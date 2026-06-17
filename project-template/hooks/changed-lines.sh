#!/usr/bin/env bash
# Single source of truth for the "diff too large" governor in the Brain/Hand loop.
# Prints the number of HAND-WRITTEN lines changed (insertions + deletions),
# EXCLUDING generated/machine-authored files (lockfiles, snapshots, etc.).
#
# Usage: changed-lines.sh [<rev-range>]
#   default range: HEAD~1..HEAD  (i.e. the most recent commit = one Hand task)
set -euo pipefail

range="${1:-HEAD~1..HEAD}"

# Files that are generated, not authored, so they don't count toward the budget.
# This list is the ONE place generated-file patterns live — keep it here only.
EXCLUDES=(
  ':(exclude)*.lock'
  ':(exclude)uv.lock'
  ':(exclude)package-lock.json'
  ':(exclude)yarn.lock'
  ':(exclude)pnpm-lock.yaml'
  ':(exclude)Cargo.lock'
  ':(exclude)go.sum'
  ':(exclude)composer.lock'
  ':(exclude)Gemfile.lock'
  ':(exclude)poetry.lock'
  ':(exclude)*.snap'
)

git diff --numstat "$range" -- . "${EXCLUDES[@]}" \
  | awk '{ a += ($1 == "-" ? 0 : $1); d += ($2 == "-" ? 0 : $2) } END { print a + d + 0 }'
