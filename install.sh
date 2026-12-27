#!/usr/bin/env bash
# Install these rules and skills on this machine, for every assistant on it: Claude Code, Codex,
# OpenCode and Antigravity.
#
#   ./install.sh PROFILE [--force]
#
# A profile is what one kind of machine adds: a folder in profiles/, or in private/profiles/, where
# private/ is a repo of your own that git ignores here.
# Builds build/AGENTS.md from RULES.md, private/RULES.md if there is one, and the profile's AGENTS.md.
# Shared skills are in skills/; local skills are in the profile's skills/. Then, in one of two modes:
# - Link mode, with no ~/.local/share/homeserver/agents (most machines): for each assistant whose folder is
#   here, links its rules file to build/AGENTS.md (~/.claude/CLAUDE.md, ~/.codex/AGENTS.md,
#   ~/.config/opencode/AGENTS.md, ~/.gemini/AGENTS.md, or where CODEX_HOME and XDG_CONFIG_HOME say) and each
#   skill into its skills folder: ~/.agents/skills for Codex, OpenCode, Antigravity and others,
#   ~/.claude/skills and each other account's ~/.claude-<name>/skills for Claude Code.
#   In both modes ~/.gemini/config/skills links to ~/.agents/skills, for Antigravity inside T3 Code.
# - Publish mode, when that folder exists (Syncthing carries it between machines): copies
#   build/AGENTS.md to its CLAUDE.md, the profile's rules/ to its rules/ and
#   each shared skill's files to its skills/<name>/, writing only files that differ, and links only the
#   local skills, into the same skills folders. The homeserver's `./homeserver agents connect` owns the
#   links to the folder. The folder's .install-sh-published lists what this script wrote; a skills/ file
#   it lists that is no longer published is removed, and nothing it doesn't list is ever touched. The `<!-- homeserver agents ... -->` marker lines
#   in a profile's AGENTS.md wrap the memory section, so connect finds its block there and
#   does not add a second one.
# Common Claude Code settings live in claude/settings.json (keys set in each account's settings.json).
# Link mode merges them here; publish mode copies the file to the folder's claude/, and the
# homeserver's `./homeserver agents connect` merges it on each machine.
# In both modes a link in a skills folder whose skill is gone (dropped here, or no longer in the
# folder) is removed, if it pointed into this repo or the folder.
# A file or link already where a link goes is kept and reported; --force moves it aside to
# <name>.bak.<time> instead. Rerun it after every change. It runs on macOS's bash 3.2.
# ./test.sh runs it against a temporary home.
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$REPO/lib.sh"
profile="${1:-}"
force="${2:-}"
here="$(profile_dir "$profile")" || { echo "usage: $0 PROFILE [--force], a folder in profiles/ or private/profiles/" >&2; exit 1; }
stamp="$(date +%Y%m%d-%H%M%S)"
short() { sed "s|^$HOME|~|" <<<"$1"; }

mkdir -p "$REPO/build"
built="$REPO/build/AGENTS.md"
cat "$REPO/RULES.md" >"$built"
[[ ! -f $REPO/private/RULES.md ]] || cat "$REPO/private/RULES.md" >>"$built"
cat "$here/AGENTS.md" >>"$built"

shared_skills=()
local_skills=()
for dir in "$REPO"/skills/*/; do
  [[ -f $dir/SKILL.md ]] && shared_skills+=("${dir%/}")
done
for dir in "$here"/skills/*/; do
  [[ -f $dir/SKILL.md ]] && local_skills+=("${dir%/}")
done

# place SRC DEST: DEST becomes a link to SRC, unless something else is there without --force.
place() {
  local src=$1 dest=$2
  if [[ -L $dest && $(readlink "$dest") == "$src" ]]; then
    return
  elif [[ -e $dest || -L $dest ]]; then
    if [[ $force != --force ]]; then
      echo "kept   $(short "$dest") (already there: $(readlink "$dest" || echo file)); --force replaces it"
      return
    fi
    mv "$dest" "$dest.bak.$stamp"
    echo "moved  $(short "$dest") to $(basename "$dest").bak.$stamp"
  fi
  mkdir -p "$(dirname "$dest")"
  ln -s "$src" "$dest"
  echo "linked $(short "$dest")"
}

# merge_claude FILE: claude/settings.json into the settings of a Claude Code account (link mode).
merge_claude() {
  command -v python3 >/dev/null || { echo "skipped Claude Code settings: no python3"; return; }
  python3 - "$REPO/claude" "$HOME" "$1" <<'PY'
import json, os, sys
src, home = sys.argv[1], sys.argv[2]

def load(path):
    try:
        with open(path) as f:
            text = f.read()
    except FileNotFoundError:
        return {}
    return json.loads(text) if text.strip() else {}

def save(path, data):
    mode = os.stat(path).st_mode & 0o777 if os.path.exists(path) else 0o600
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".install-sh-tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    os.chmod(tmp, mode)
    os.replace(tmp, path)

def short(path):
    return "~" + path[len(home):] if path.startswith(home) else path

path, want = sys.argv[3], load(os.path.join(src, "settings.json"))
have = load(path)
keys = [k for k, v in want.items() if have.get(k) != v]
if keys:
    have.update({k: want[k] for k in keys})
    save(path, have)
    print("set    %s: %s" % (short(path), ", ".join(keys)))
PY
}

# Every folder an assistant reads skills from: ~/.agents/skills, which Codex, OpenCode and others share,
# and each Claude Code account's. And, in rules, every file an assistant here reads its rules from.
skill_dirs=("$HOME/.agents/skills")
rules=()
while IFS= read -r dir; do
  skill_dirs+=("$dir/skills")
  rules+=("$dir/CLAUDE.md")
done < <(claude_accounts)
for dir in "${CODEX_HOME:-$HOME/.codex}" "${XDG_CONFIG_HOME:-$HOME/.config}/opencode" "$HOME/.gemini"; do
  if [[ -d $dir ]]; then rules+=("$dir/AGENTS.md"); fi
done
place_skill() {
  for to in "${skill_dirs[@]}"; do place "$1" "$to/$(basename "$1")"; done
}

# prune_links: a dropped skill leaves its links behind, pointing nowhere. Removes a dangling link
# in a skills folder when it pointed into this repo or the shared folder, the places this script and
# connect link to. Any other link is left alone.
prune_links() {
  local to link
  for to in "${skill_dirs[@]}"; do
    for link in "$to"/*; do
      [[ -L $link && ! -e $link ]] || continue
      case "$(readlink "$link")" in
        "$REPO"/* | "$HOME/.local/share/homeserver/agents/skills"/*)
          rm "$link"
          echo "removed $(short "$link") (its skill is gone)"
          ;;
      esac
    done
  done
}

prune_links  # first, so a skill whose folder moved can take the place of its old link
# T3 Code gives Antigravity only the skills in ~/.gemini, not ~/.agents/skills.
if [[ -d $HOME/.gemini ]]; then place "$HOME/.agents/skills" "$HOME/.gemini/config/skills"; fi
shared="$HOME/.local/share/homeserver/agents"
if [[ ! -d $shared ]]; then
  for file in ${rules[@]+"${rules[@]}"}; do place "$built" "$file"; done
  [[ ${#rules[@]} -gt 0 ]] || echo "no rules linked: Claude Code, Codex, OpenCode and Antigravity have no folder here yet. Start yours once, then run this again." >&2
  for dir in "${shared_skills[@]}" ${local_skills[@]+"${local_skills[@]}"}; do
    place_skill "$dir"
  done
  while IFS= read -r dir; do merge_claude "$dir/settings.json"; done < <(claude_accounts)
  exit 0
fi

for dir in ${local_skills[@]+"${local_skills[@]}"}; do
  place_skill "$dir"
done

srcs=("$built")
rels=(CLAUDE.md)
for dir in "${shared_skills[@]}"; do
  while IFS= read -r file; do
    srcs+=("$file")
    rels+=("skills/$(basename "$dir")/${file#"$dir"/}")
  done < <(find "$dir" -type f)
done
for file in "$here"/rules/*.md; do
  [[ -f $file ]] || continue
  srcs+=("$file")
  rels+=("rules/$(basename "$file")")
done
srcs+=("$REPO/claude/settings.json")
rels+=(claude/settings.json)

manifest="$shared/.install-sh-published"
listed=""
[[ -f $manifest ]] && listed="$(cat "$manifest")"
new="$(printf '%s\n' "${rels[@]}" | LC_ALL=C sort -u)"
write_manifest() {
  [[ $1 == "$listed" ]] && return
  printf '%s\n' "$1" >"$manifest.tmp"
  mv "$manifest.tmp" "$manifest"
  listed=$1
}

# Listed before copying, so a run that stops halfway still owns every file it may have written.
write_manifest "$(printf '%s\n%s\n' "$listed" "$new" | sed '/^$/d' | LC_ALL=C sort -u)"

for i in "${!rels[@]}"; do
  dest="$shared/${rels[$i]}"
  cmp -s "${srcs[$i]}" "$dest" && continue
  mkdir -p "$(dirname "$dest")"
  cp -p "${srcs[$i]}" "$dest"
  echo "wrote  $(short "$dest")"
done

while IFS= read -r rel; do
  [[ $rel == skills/* && /$rel/ != */../* ]] || continue
  dest="$shared/$rel"
  [[ -f $dest || -L $dest ]] || continue
  rm "$dest"
  echo "removed $(short "$dest")"
  dir="$(dirname "$dest")"
  while [[ $dir == "$shared"/skills/?* ]] && rmdir "$dir" 2>/dev/null; do
    dir="$(dirname "$dir")"
  done
done < <(LC_ALL=C comm -23 <(printf '%s\n' "$listed") <(printf '%s\n' "$new"))

write_manifest "$new"
prune_links
