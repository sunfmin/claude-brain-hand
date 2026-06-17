#!/usr/bin/env bash
# PreToolUse hook for Bash in the Brain/Hand loop.
# Blocks destructive, privileged, or fence-escaping commands.
# Protocol: exit 2 => DENY the tool call and show stderr to Claude. exit 0 => allow.
set -euo pipefail

input="$(cat)"
cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // empty')"
[ -z "$cmd" ] && exit 0

deny() {
  echo "BLOCKED by Brain/Hand guard: $1" >&2
  echo "Command was: $cmd" >&2
  exit 2
}

c=" $cmd "  # pad so leading/trailing tokens match

# --- Destructive filesystem ---
case "$c" in
  *"rm -rf"*|*"rm -fr"*|*" rm -r "*" -f "*|*" rm -f "*" -r "*) deny "recursive force delete (rm -rf)";;
  *"dd "*"of=/dev/"*)                                          deny "raw disk write (dd of=/dev/...)";;
  *"mkfs"*)                                                    deny "filesystem format (mkfs)";;
  *":(){"*)                                                    deny "fork bomb";;
  *"chmod -R 777 /"*)                                          deny "recursive world-writable on root";;
esac

# --- Git history / branch destruction (keeps changes reversible) ---
case "$c" in
  *"git reset --hard"*) deny "git reset --hard (discards uncommitted work)";;
  *"git clean"*)        deny "git clean (deletes untracked files)";;
  *"git push"*"force"*) deny "force push (rewrites remote history)";;
  *"git push"*" -f"*)   deny "force push (rewrites remote history)";;
  *"git branch -D"*)    deny "force branch delete";;
  *"git commit"*"--amend"*) deny "git commit --amend (rewrites history)";;
  *"git push"*)         deny "git push (this loop is local-only; push manually after human review)";;
esac

# --- Privilege escalation / remote code execution ---
case "$c" in
  *"sudo "*|*"sudo -"*)                          deny "sudo (privilege escalation)";;
  *"| sh"*|*"| bash"*|*"|sh"*|*"|bash"*)         deny "pipe to shell (remote code execution risk)";;
esac

# --- Escape the project fence ---
# Block parent/home cd outright; block absolute cd UNLESS it targets the project dir.
case "$c" in
  *"cd .."*|*"cd ~"*) deny "cd to parent/home (outside project fence)";;
  *"cd /"*)
    case "$c" in
      *"cd ${CLAUDE_PROJECT_DIR:-/__no_project__}"*) : ;;  # into project root — allowed
      *) deny "cd to absolute path outside project";;
    esac ;;
esac

exit 0
