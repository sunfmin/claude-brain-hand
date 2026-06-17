#!/usr/bin/env bash
# PreToolUse hook for Edit/Write/NotebookEdit in the Brain/Hand loop.
# Denies any write outside the project fence, and any write to a secret-like file.
# Protocol: exit 2 => DENY and show stderr to Claude. exit 0 => allow.
set -euo pipefail

input="$(cat)"
fp="$(printf '%s' "$input" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty')"
[ -z "$fp" ] && exit 0

proj="${CLAUDE_PROJECT_DIR:-$PWD}"

# Resolve to an absolute path (handles relative inputs without requiring the file to exist yet).
case "$fp" in
  /*) abs="$fp";;
  *)  abs="$proj/$fp";;
esac
dir="$(dirname "$abs")"
if rp="$(cd "$dir" 2>/dev/null && pwd)"; then
  abs="$rp/$(basename "$abs")"
fi

# Block secret-like files even inside the project.
case "$(basename "$abs")" in
  .env|.env.*|id_rsa|id_ed25519|*.pem|*.key)
    echo "BLOCKED: writing to a secret-like file is not allowed: $abs" >&2
    exit 2;;
esac

# Enforce the project fence.
case "$abs" in
  "$proj"/*|"$proj") exit 0;;
  *) echo "BLOCKED: '$abs' is outside the project fence ($proj). The Hand may only write inside the project." >&2
     exit 2;;
esac
