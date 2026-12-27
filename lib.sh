# shellcheck shell=bash
# What the installers share; sourced by each, never run. It runs on macOS's bash 3.2.

# profile_dir NAME: the folder of that profile, in private/profiles/ or else in profiles/. Fails if there is none.
profile_dir() {
  local root dir
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  [[ -n $1 ]] || return 1
  for dir in "$root/private/profiles/$1" "$root/profiles/$1"; do
    if [[ -f $dir/AGENTS.md ]]; then echo "$dir"; return; fi
  done
  return 1
}

# claude_accounts: the folder of each Claude Code account on this machine, a line each: ~/.claude, and each
# ~/.claude-<name> run with CLAUDE_CONFIG_DIR, which keeps its .claude.json inside.
claude_accounts() {
  local dir
  if [[ -d $HOME/.claude ]]; then echo "$HOME/.claude"; fi
  for dir in "$HOME"/.claude-*/; do
    if [[ -f $dir.claude.json ]]; then echo "${dir%/}"; fi
  done
}
