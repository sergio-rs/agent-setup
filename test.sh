#!/usr/bin/env bash
# Runs install.sh and each folder's scripts against a copy of this repo and a temporary home. No
# network, nothing outside the temporary folder. Prints one line per check and exits non-zero when one fails.
set -euo pipefail
unset CODEX_HOME XDG_CONFIG_HOME CLAUDE_CONFIG_DIR  # they would lead out of the temporary homes

REPO="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

copy="$tmp/repo"
git -C "$REPO" ls-files -z | while IFS= read -r -d '' f; do
  [[ -e $REPO/$f ]] || continue
  mkdir -p "$copy/$(dirname "$f")"
  cp -p "$REPO/$f" "$copy/$f"
done

# A private repo with one profile that uses everything a profile can hold; `example` is the one here.
full="$copy/private/profiles/full"
mkdir -p "$full/skills/local-skill" "$full/rules"
printf '\n## Everywhere of mine\n' >"$copy/private/RULES.md"
printf '\n%s\n## Memory and to-do lists\n%s\n' '<!-- homeserver agents: kept up to date by ./homeserver agents connect -->' '<!-- /homeserver agents -->' >"$full/AGENTS.md"
printf -- '---\nname: local-skill\n---\n' >"$full/skills/local-skill/SKILL.md"
echo "models" >"$full/rules/pstack-models.md"
printf 'commit-msg\npre-commit\ntemp-files\nheavy-job\nshow-env\n' >"$full/guardrails"
printf 'cursor/plugins pstack@cursor-plugins\n# a note\nemilkowalski/skills emil@emilkowalski\n' >"$full/claude-plugins"
echo '{"skipDangerousModePermissionPrompt": true, "enabledPlugins": {"emil@emilkowalski": false}, "env": {"CLAUDE_CODE_TMPDIR": "/var/tmp"}}' >"$full/claude-settings.json"
echo '{"toolCallVisibility": "showAll"}' >"$full/t3-client-settings.json"
cat >"$full/t3-settings.json" <<'EOF'
{"providerInstances": {"other": {"driver": "opencode", "config": {"binaryPath": "$HOME/.local/bin/other"}}},
 "mcpServers": {"context7": {"transport": {"type": "http", "url": "https://mcp.context7.com/mcp"}}, "vikunja": {"transport": {"type": "http", "url": "https://tasks.example/mcp"}}}}
EOF

failed=0
out="$tmp/out"
check() {
  local msg=$1
  shift
  if "$@"; then echo "ok   $msg"; else echo "FAIL $msg"; failed=1; fi
}
within() { perl -e 'alarm shift; exec @ARGV' "$@"; }  # seconds, command: macOS has no timeout
install() { HOME=$1 "$copy/install.sh" full >"$out" 2>&1 || { cat "$out"; return 1; }; }
links_to() { [[ -L $1 && $(readlink "$1") == "$2" ]]; }
absent() { [[ ! -e $1 && ! -L $1 ]]; }
same() { cmp -s "$1" "$2"; }
lines_matching() { [[ $(grep -c -- "$2" "$3") == "$1" ]]; }
no_writes() { ! grep -Eq '^(wrote|removed) ' "$out"; }
mtime() { stat -c %y "$1" 2>/dev/null || stat -f %Fm "$1"; }
snapshot() {
  (cd "$1" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do
    echo "$f $(cksum <"$f") $(mtime "$f")"
  done)
}
foreign_files() {
  for f in memory/MEMORY.md rules/other.md skills/other/SKILL.md skills/verify/extra.txt; do
    if [[ -f $1/$f ]]; then echo "$f $(cksum <"$1/$f") $(mtime "$1/$f")"; else echo "$f missing"; fi
  done
}
skill_matches() {
  local src=$1 dest=$2 f
  while IFS= read -r f; do
    cmp -s "$f" "$dest/${f#"$src"/}" || return 1
  done < <(find "$src" -type f)
}

json_is() { [[ $(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); [d := d[int(k) if isinstance(d, list) else k] for k in sys.argv[2].split(".")]; print(json.dumps(d, sort_keys=True))' "$1" "$2") == "$3" ]]; }
refuses_plain() { ! "$@" >"$out" 2>&1; }
mode_is() { [[ $(stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1") == "$2" ]]; }
no_merges() { ! grep -Eq '^(set|added) ' "$out"; }

home="$tmp/home-link"
mkdir -p "$home/.config/opencode" "$home/.claude"
echo '{"theme": "dark", "attribution": {"commit": "Co-Authored-By: an assistant"}}' >"$home/.claude/settings.json"
echo '{"mcpServers": {"vikunja": {"type": "http", "url": "https://tasks.example"}}, "numStartups": 3}' >"$home/.claude.json"
chmod 600 "$home/.claude.json"
check "link mode: install.sh succeeds" install "$home"
check "link mode: ~/.claude/CLAUDE.md links to build/AGENTS.md" links_to "$home/.claude/CLAUDE.md" "$copy/build/AGENTS.md"
check "link mode: OpenCode AGENTS.md links to build/AGENTS.md" links_to "$home/.config/opencode/AGENTS.md" "$copy/build/AGENTS.md"
check "link mode: verify links into the repo" links_to "$home/.claude/skills/verify" "$copy/skills/verify"
check "link mode: local-skill links into the profile" links_to "$home/.claude/skills/local-skill" "$full/skills/local-skill"
check "link mode: the shared folder is not created" absent "$home/.local/share/homeserver/agents"
check "link mode: the rules are the shared, the private and the profile's, in that order" [ "$(grep -E '^## (Everywhere|Memory)|^# How' "$copy/build/AGENTS.md" | cut -c1-8 | tr '\n' ,)" == "# How I ,## Every,## Memor," ]
check "install.sh: an unknown profile is refused" refuses_plain "$copy/install.sh" nobody
check "link mode: attribution comes from claude/settings.json" json_is "$home/.claude/settings.json" attribution '{"commit": "", "pr": "", "sessionUrl": false}'
check "link mode: other settings are kept" json_is "$home/.claude/settings.json" theme '"dark"'
check "link mode: an MCP server already there is kept" json_is "$home/.claude.json" mcpServers.vikunja.url '"https://tasks.example"'
check "link mode: the rest of ~/.claude.json is kept" json_is "$home/.claude.json" numStartups 3
check "link mode: ~/.claude.json stays private" mode_is "$home/.claude.json" 600
ln -s "$copy/skills/dropped" "$home/.claude/skills/dropped"
ln -s "$home/elsewhere/mine" "$home/.claude/skills/mine"
check "dropped skill: install.sh succeeds" install "$home"
check "dropped skill: its dangling link into the repo is removed" absent "$home/.claude/skills/dropped"
check "dropped skill: a dangling link to somewhere else is kept" links_to "$home/.claude/skills/mine" "$home/elsewhere/mine"
check "dropped skill: verify's link stays" links_to "$home/.claude/skills/verify" "$copy/skills/verify"
rm "$home/.claude/skills/mine"
check "link mode rerun: install.sh succeeds" install "$home"
check "link mode rerun: changes no setting" no_merges

# One assistant alone: args are its name, its folder, its rules file.
alone() {
  local home="$tmp/home-only-$1"
  mkdir -p "$home/$2"
  check "only $1: install.sh succeeds" install "$home"
  check "only $1: it gets the rules" links_to "$home/$2/$3" "$copy/build/AGENTS.md"
  check "only $1: and the skills" links_to "$home/.agents/skills/coordinate" "$copy/skills/coordinate"
  check "only $1: nothing is made for the others" [ "$(cd "$home" && ls -d .claude .codex .config/opencode .gemini 2>/dev/null)" = "$2" ]
}
alone Codex .codex AGENTS.md
alone OpenCode .config/opencode AGENTS.md
alone Antigravity .gemini AGENTS.md
check "only Antigravity: T3 Code finds the skills too" links_to "$tmp/home-only-Antigravity/.gemini/config/skills" "$tmp/home-only-Antigravity/.agents/skills"
home="$tmp/home-elsewhere"
mkdir -p "$home/codex" "$home/config/opencode" "$home/.claude-work"
echo '{}' >"$home/.claude-work/.claude.json"
check "folders elsewhere: install.sh succeeds" env HOME="$home" CODEX_HOME="$home/codex" XDG_CONFIG_HOME="$home/config" "$copy/install.sh" example
for file in codex/AGENTS.md config/opencode/AGENTS.md .claude-work/CLAUDE.md; do
  check "folders elsewhere: $file gets the rules" links_to "$home/$file" "$copy/build/AGENTS.md"
done
check "folders elsewhere: the other Claude account gets the settings" json_is "$home/.claude-work/settings.json" attribution.commit '""'
check "folders elsewhere: ~/.claude isn't made" absent "$home/.claude"
mkdir "$tmp/home-none"
check "no assistant: install.sh says so" bash -c "HOME='$tmp/home-none' '$copy/install.sh' example 2>&1 | grep -q '^no rules linked'"

home="$tmp/home-work"
mkdir -p "$home/.claude"
echo '{"numStartups": 3}' >"$home/.claude.json"
check "example profile: install.sh succeeds" env HOME="$home" "$copy/install.sh" example
check "example profile: attribution still comes from claude/settings.json" json_is "$home/.claude/settings.json" attribution '{"commit": "", "pr": "", "sessionUrl": false}'

home="$tmp/home-publish"
shared="$home/.local/share/homeserver/agents"
mkdir -p "$home/.claude" "$home/.config/opencode" "$shared/memory" "$shared/rules" "$shared/skills/other" "$shared/skills/verify"
echo "memory index" >"$shared/memory/MEMORY.md"
echo "models" >"$shared/rules/other.md"
echo "a skill from elsewhere" >"$shared/skills/other/SKILL.md"
echo "an extra file in a published skill" >"$shared/skills/verify/extra.txt"
echo "a drifted copy of the rules" >"$shared/CLAUDE.md"
mkdir -p "$home/.claude-work" "$home/.claude-notes"  # a second Claude Code account, and a folder that isn't one
echo '{}' >"$home/.claude-work/.claude.json"
foreign_before="$(foreign_files "$shared")"
begin='<!-- homeserver agents: kept up to date by ./homeserver agents connect -->'
check "publish mode: install.sh succeeds" install "$home"
check "publish mode: CLAUDE.md equals build/AGENTS.md" same "$shared/CLAUDE.md" "$copy/build/AGENTS.md"
check "publish mode: verify files are published" skill_matches "$copy/skills/verify" "$shared/skills/verify"
check "publish mode: grilling files are published" skill_matches "$copy/skills/grilling" "$shared/skills/grilling"
check "publish mode: files it did not write are unchanged" [ "$(foreign_files "$shared")" == "$foreign_before" ]
check "publish mode: local-skill is not published" absent "$shared/skills/local-skill"
check "publish mode: local-skill links into the profile" links_to "$home/.claude/skills/local-skill" "$full/skills/local-skill"
check "publish mode: local-skill reaches Codex and OpenCode" links_to "$home/.agents/skills/local-skill" "$full/skills/local-skill"
check "publish mode: local-skill reaches the second Claude account" links_to "$home/.claude-work/skills/local-skill" "$full/skills/local-skill"
check "publish mode: a ~/.claude-* folder without .claude.json is left alone" absent "$home/.claude-notes/skills"
check "publish mode: ~/.claude/CLAUDE.md is left to connect" absent "$home/.claude/CLAUDE.md"
check "publish mode: OpenCode AGENTS.md is left to connect" absent "$home/.config/opencode/AGENTS.md"
check "publish mode: ~/.claude/skills/verify is left to connect" absent "$home/.claude/skills/verify"
check "publish mode: CLAUDE.md has connect's begin marker once" lines_matching 1 "^$begin\$" "$shared/CLAUDE.md"
check "publish mode: pstack's models are published" same "$full/rules/pstack-models.md" "$shared/rules/pstack-models.md"
check "publish mode: claude/settings.json is published" same "$copy/claude/settings.json" "$shared/claude/settings.json"
check "publish mode: ~/.claude/settings.json is left to connect" absent "$home/.claude/settings.json"
check "publish mode: CLAUDE.md has one memory and to-do lists heading" lines_matching 1 '^#.*emory and to-do lists' "$shared/CLAUDE.md"

mkdir -p "$home/.claude/skills"
ln -s "$shared/skills/dropped" "$home/.claude/skills/dropped"
ln -s "$shared/skills/dropped" "$home/.agents/skills/dropped"
ln -s "$shared/skills/other" "$home/.claude/skills/other"
check "publish mode, dropped skill: install.sh succeeds" install "$home"
check "publish mode, dropped skill: its dangling link into the folder is removed" absent "$home/.claude/skills/dropped"
check "publish mode, dropped skill: Codex and OpenCode's link is removed too" absent "$home/.agents/skills/dropped"
check "publish mode, dropped skill: a link to a skill still in the folder stays" links_to "$home/.claude/skills/other" "$shared/skills/other"

before="$(snapshot "$shared")"
check "rerun: install.sh succeeds" install "$home"
check "rerun: the folder is unchanged, mtimes included" [ "$(snapshot "$shared")" == "$before" ]
check "rerun: prints no wrote or removed line" no_writes

mkdir -p "$copy/skills/verify/notes"
echo helper >"$copy/skills/verify/helper.txt"
echo deep >"$copy/skills/verify/notes/deep.txt"
check "added skill files: install.sh succeeds" install "$home"
check "added skill files: helper.txt is published" same "$copy/skills/verify/helper.txt" "$shared/skills/verify/helper.txt"
check "added skill files: notes/deep.txt is published" same "$copy/skills/verify/notes/deep.txt" "$shared/skills/verify/notes/deep.txt"
rm -r "$copy/skills/verify/helper.txt" "$copy/skills/verify/notes"
check "removed skill files: install.sh succeeds" install "$home"
check "removed skill files: helper.txt is gone" absent "$shared/skills/verify/helper.txt"
check "removed skill files: the emptied notes folder is gone" absent "$shared/skills/verify/notes"
check "removed skill files: the output names each removal" lines_matching 2 '^removed ~/.local/share/homeserver/agents/skills/verify/' "$out"
check "removed skill files: verify/SKILL.md stays" same "$copy/skills/verify/SKILL.md" "$shared/skills/verify/SKILL.md"
check "removed skill files: files it did not write are unchanged" [ "$(foreign_files "$shared")" == "$foreign_before" ]

printf '%s\n' memory/MEMORY.md skills/../rules/other.md >>"$shared/.install-sh-published"
check "manifest lines outside skills/: install.sh succeeds" install "$home"
check "manifest lines outside skills/: files it did not write are unchanged" [ "$(foreign_files "$shared")" == "$foreign_before" ]

# claude/install, t3/install and t3/sync, in a temporary home with stand-ins for claude and pgrep.
bin="$tmp/bin"
home="$tmp/home-setup"
userdata="$home/.t3/userdata"
mkdir -p "$bin" "$home/.claude" "$home/.claude-second" "$userdata"
cat >"$bin/claude" <<'SH'
#!/bin/sh
echo "${CLAUDE_CONFIG_DIR:-default} $*" >>"$HOME/claude-calls"
SH
running() { printf '#!/bin/sh\nexit %s\n' "$1" >"$bin/pgrep"; }  # 0: T3 Code runs, 1: it doesn't
printf '#!/bin/sh\necho "$*" >>"$HOME/systemctl-calls"\n' >"$bin/systemctl"  # never this machine's own
running 1
chmod +x "$bin"/*
run() { HOME="$home" PATH="$bin:$PATH" "$@" >"$out" 2>&1 || { cat "$out"; return 1; }; }
refuses() { ! HOME="$home" PATH="$bin:$PATH" "$@" >"$out" 2>&1; }

echo '{"theme": "light"}' >"$home/.claude/settings.json"
echo '{}' >"$home/.claude-second/.claude.json"
check "claude/install: succeeds" run "$copy/claude/install" full
check "claude/install: the profile's settings are merged" json_is "$home/.claude/settings.json" skipDangerousModePermissionPrompt true
check "claude/install: the design skills are off by default" json_is "$home/.claude/settings.json" enabledPlugins '{"emil@emilkowalski": false}'
check "claude/install: temp files go to the disk" json_is "$home/.claude/settings.json" env '{"CLAUDE_CODE_TMPDIR": "/var/tmp"}'
check "claude/install: the machine's other settings are kept" json_is "$home/.claude/settings.json" theme '"light"'
check "claude/install: the second account gets the settings" json_is "$home/.claude-second/settings.json" skipDangerousModePermissionPrompt true
check "claude/install: both accounts get pstack" lines_matching 2 'install pstack@cursor-plugins' "$home/claude-calls"
check "claude/install: the default account isn't named" lines_matching 1 '^default plugin install pstack' "$home/claude-calls"
rm "$home/claude-calls" "$home/.claude/settings.json"
check "claude/install, example profile: succeeds" run "$copy/claude/install" example
check "claude/install, example profile: installs no plugin" absent "$home/claude-calls"
check "claude/install, example profile: no permission is loosened" lines_matching 0 'Permission' "$home/.claude/settings.json"

echo '{"mcpServers": {"tasks": {"url": "https://tasks.example"}, "vikunja": {"transport": {"headers": ["a token"]}}}}' >"$userdata/settings.json"
echo '[{"key": "ctrl+tab", "command": "mine"}]' >"$userdata/keybindings.json"
check "t3/install: succeeds" run "$copy/t3/install" full
check "t3/install: the machine's MCP servers are kept" json_is "$userdata/settings.json" mcpServers.tasks.url '"https://tasks.example"'
check "t3/install: a server's token is kept" json_is "$userdata/settings.json" mcpServers.vikunja.transport.headers '["a token"]'
check "t3/install: the profile's MCP servers are added" json_is "$userdata/settings.json" mcpServers.context7.transport '{"headers": [], "type": "http", "url": "https://mcp.context7.com/mcp"}'
check "t3/install: the profile's providers are added, in this home" json_is "$userdata/settings.json" providerInstances.other.config.binaryPath "\"$home/.local/bin/other\""
check "t3/install: the machine's shortcuts are kept" grep -q mine "$userdata/keybindings.json"
running 0
check "t3/install: refuses while T3 Code runs" refuses "$copy/t3/install" full

git -C "$copy" init -q
cp "$copy/t3/settings.json" "$tmp/t3-settings.json"
check "t3/sync: succeeds" run "$copy/t3/sync" full
check "t3/sync: right after an install nothing changes" same "$tmp/t3-settings.json" "$copy/t3/settings.json"
python3 - "$userdata/settings.json" <<'PY'
import json, sys
path = sys.argv[1]
d = json.load(open(path))
d["idleCompaction"] = "changed-here"
d["mcpServers"]["tasks"]["headers"] = [{"name": "Authorization", "value": "SECRET-1"}]
d["providerInstances"]["claudeAgent"] = {"driver": "claudeAgent"}
d["providerInstances"]["claudeAgent"]["environment"] = [{"name": "TOKEN", "value": "SECRET-2"}]
d["providerInstances"]["other"] = {"driver": "opencode", "config": {"binaryPath": "SECRET-3"}}
json.dump(d, open(path, "w"))
PY
check "t3/sync: succeeds with secrets on the machine" run "$copy/t3/sync" full
check "t3/sync: a changed setting is copied" json_is "$copy/t3/settings.json" idleCompaction '"changed-here"'
check "t3/sync: a preference of the profile's own stays out" json_is "$copy/t3/client-settings.json" toolCallVisibility '"hideSuccessful"'
check "t3/sync: names the keys it leaves out" lines_matching 1 'mcpServers' "$out"
check "t3/sync: no secret reaches the repo" refuses grep -rq "SECRET-" "$copy/t3"

running 1
mkdir "$tmp/home-t3-work"
check "t3/install, example profile: succeeds" run env HOME="$tmp/home-t3-work" "$copy/t3/install" example
check "t3/install, example profile: no MCP server" lines_matching 0 'mcpServers' "$tmp/home-t3-work/.t3/userdata/settings.json"
client="$tmp/home-t3-work/.t3/userdata/client-settings.json"
check "t3/install, example profile: gets the shared preferences" json_is "$client" toolCallVisibility '"hideSuccessful"'
check "t3/install: a profile's own preferences win" json_is "$userdata/client-settings.json" toolCallVisibility '"showAll"'
check "t3/install: what was there first is kept" lines_matching 0 'context7' "$userdata/settings.json.before-agent-setup"
echo '{"defaultModelSelection": {"instanceId": "opencode", "model": "mine"}, "providerInstances": {"opencode": {"driver": "opencode"}}}' >"$tmp/home-t3-work/.t3/userdata/settings.json"
check "t3/install, no Claude: succeeds" run env HOME="$tmp/home-t3-work" "$copy/t3/install" example
check "t3/install, no Claude: the default model is left alone" json_is "$tmp/home-t3-work/.t3/userdata/settings.json" defaultModelSelection.model '"mine"'
check "t3/install, no Claude: no provider is added" json_is "$tmp/home-t3-work/.t3/userdata/settings.json" providerInstances '{"opencode": {"driver": "opencode"}}'
check "t3: the shared settings name no assistant" refuses_plain grep -riE "claude|codex|opencode|gpt" "$copy/t3/settings.json" "$copy/t3/client-settings.json"

# t3/split-panel, with a made-up T3 of one file, a stand-in for each tool, and both systems on either
split="$copy/t3/split-panel"
check "split-panel: the patch names no person or machine" refuses_plain grep -nE '^(From|Author|Signed-off-by)|/home/|/Users/|@users' "$split/split-panel.patch"
check "split-panel: the patch has no pictures or other binary files" refuses_plain grep -q "^GIT binary patch" "$split/split-panel.patch"
t3src="$tmp/t3-source"
git init -q "$t3src"
fake_git() { git -C "$t3src" -c user.name=t -c user.email=t@example.com -c core.hooksPath=/dev/null "$@"; }
release() { # release VERSION FIRST-LINE
  mkdir -p "$t3src/apps/web"
  printf '%s\nb\nc\nd\ne\nf\ng\nh\npanel\n' "$2" >"$t3src/apps/web/panel.ts"
  fake_git add -A
  fake_git commit -qm "$1"
  fake_git tag "v$1"
}
release 1.0.0 first
sed 's/^panel$/split panel/' "$t3src/apps/web/panel.ts" >"$tmp/panel.ts" && cp "$tmp/panel.ts" "$t3src/apps/web/panel.ts"
fake_git diff --full-index >"$split/split-panel.patch"
fake_git checkout -q .
release 1.1.0 changed
sed 's/^panel$/another panel/' "$t3src/apps/web/panel.ts" >"$tmp/panel.ts" && cp "$tmp/panel.ts" "$t3src/apps/web/panel.ts"
fake_git commit -qam 1.2.0
fake_git tag v1.2.0
sbin="$tmp/split-bin"
mkdir "$sbin"
printf '#!/bin/sh\necho "$FAKE_UNAME"\n' >"$sbin/uname"
printf '#!/bin/sh\nexit 1\n' >"$sbin/systemd-run"
for tool in systemctl launchctl notify-send osascript; do
  printf '#!/bin/sh\necho "%s $*" >>"$CALLS"\n' "$tool" >"$sbin/$tool"
done
cat >"$sbin/heavy-job" <<'EOF'
#!/bin/sh
exec "$@"
EOF
cat >"$sbin/plutil" <<'EOF'
#!/usr/bin/env python3
import plistlib, sys
print(plistlib.load(open(sys.argv[-1], "rb"))[sys.argv[2]])
EOF
cat >"$sbin/vp" <<'EOF'
#!/bin/sh
if [ "$1" = build ]; then
  [ -z "${BREAK_BUILD:-}" ] || exit 1
  mkdir -p dist/assets && cp panel.ts dist/index.html && echo "$APP_VERSION" >"dist/assets/$APP_VERSION.js"
fi
EOF
chmod +x "$sbin"/*
app_version() { # app_version APP VERSION
  if [[ $1 == *.app ]]; then
    mkdir -p "$1/Contents"
    python3 -c 'import plistlib, sys; plistlib.dump({"CFBundleShortVersionString": sys.argv[2]}, open(sys.argv[1], "wb"))' "$1/Contents/Info.plist" "$2"
  else
    mkdir -p "$(dirname "$1")"
    printf '#!/bin/sh\nmkdir squashfs-root; echo "X-AppImage-Version=%s" >squashfs-root/t3.desktop\n' "$2" >"$1"
    chmod +x "$1"
  fi
}
conflicted() { [[ -n $(git -C "$1" ls-files --unmerged) ]]; }
for system in Linux Darwin; do
  home="$tmp/home-split-$system"
  mkdir -p "$home"
  if [[ $system == Darwin ]]; then app="$home/Applications/T3 Code (Nightly).app"; else app="$home/Applications/T3-Code-Nightly-x86_64.AppImage"; fi
  app_version "$app" 1.0.0
  calls="$tmp/split-calls-$system"
  : >"$calls"
  on() { run env HOME="$home" PATH="$sbin:$PATH" FAKE_UNAME="$system" CALLS="$calls" T3_SPLIT_REPO="file://$t3src" T3_SPLIT_WAIT=0 "$@"; }
  on_near_app() { (cd "$(dirname "$app")" && on env "$@"); }
  page="$home/.local/share/t3-split-panel/frontend/index.html"
  command="$home/.local/bin/t3-split-panel"
  check "split-panel, $system: installs and builds" on "$split/install"
  check "split-panel, $system: the build has the change" grep -q '^split panel$' "$page"
  check "split-panel, $system: the second time does nothing" on "$command"
  check "split-panel, $system: and says so" grep -q 'Nothing to do' "$out"
  if [[ $system == Darwin ]]; then
    check "split-panel, $system: the watcher starts" grep -q '^launchctl bootstrap' "$calls"
    check "split-panel, $system: the watcher knows the app" grep -q 'T3 Code (Nightly).app/Contents/Info.plist' "$home/Library/LaunchAgents/t3-split-panel.plist"
  else
    check "split-panel, $system: the watcher starts" grep -q '^systemctl --user restart t3-split-panel.path' "$calls"
    check "split-panel, $system: the watcher knows the app" grep -q "^PathChanged=$app\$" "$home/.config/systemd/user/t3-split-panel.path"
  fi

  check "split-panel, $system: a relative T3_APP becomes a full path" on_near_app T3_APP="./$(basename "$app")" "$command" --app
  check "split-panel, $system: the full path is right" grep -qxF "$app" "$out"

  app_version "$app" 1.1.0
  ln -s 1 "$home/.local/share/t3-split-panel/lock" # a build that died; 1 is another process now
  check "split-panel, $system: an update is built" on "$command" --after-update
  check "split-panel, $system: with T3's change and this one" lines_matching 1 '^changed$' "$page"
  check "split-panel, $system: with this one too" grep -q '^split panel$' "$page"
  check "split-panel, $system: the old release's files leave" absent "$(dirname "$page")/assets/1.0.0.js"
  check "split-panel, $system: a build that works says nothing" lines_matching 0 '^\(notify-send\|osascript\)' "$calls"

  app_version "$app" 1.2.0
  check "split-panel, $system: a clash with T3's change fails" refuses on "$command" --after-update
  check "split-panel, $system: the frontend in use stays" grep -q '^changed$' "$page"
  refuses on "$command" --after-update
  check "split-panel, $system: it tells once, not each time" lines_matching 1 '^\(notify-send\|osascript\)' "$calls"

  # Adapt the patch as the message says
  src="$home/.local/share/t3-split-panel/source"
  cp "$split/split-panel.patch" "$tmp/patch.before"
  refuses git -C "$src" apply --3way --index "$split/split-panel.patch"
  check "split-panel, $system: --save refuses while there are conflicts" refuses on "$command" --save
  printf 'changed\nb\nc\nd\ne\nf\ng\nh\nanother split panel\n' >"$src/apps/web/panel.ts"
  check "split-panel, $system: edits of the source aren't thrown away" refuses on "$command"
  check "split-panel, $system: nor the conflicts someone is settling" conflicted "$src"
  check "split-panel, $system: they are still there" grep -q '^another split panel$' "$src/apps/web/panel.ts"
  check "split-panel, $system: --save puts them in the patch" on "$command" --save
  check "split-panel, $system: and it builds with them" on "$command"
  check "split-panel, $system: the build has them" grep -q '^another split panel$' "$page"
  rm "$(dirname "$page")/.built-for"
  check "split-panel, $system: a build that breaks fails" refuses on env BREAK_BUILD=1 "$command"
  check "split-panel, $system: and changes nothing" grep -q '^another split panel$' "$page"
  cp "$tmp/patch.before" "$split/split-panel.patch"
  check "split-panel, $system: --remove succeeds" on "$split/install" --remove
  check "split-panel, $system: the command is gone" absent "$command"
  for file in Library/LaunchAgents/t3-split-panel.plist .config/systemd/user/t3-split-panel.path .config/systemd/user/t3-split-panel.service; do
    check "split-panel, $system: no $(basename "$file") is left" absent "$home/$file"
  done
done

# guardrails/install, and the hooks doing their job on a real repository.
export GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
home="$tmp/home-guard"
hooks="$home/.config/git/hooks"
mkdir -p "$home"
mkdir "$copy/private/profiles/fewer"
echo "## Fewer" >"$copy/private/profiles/fewer/AGENTS.md"
check "guardrails: a profile with fewer hooks installs" run "$copy/guardrails/install" fewer
check "guardrails: there, commit-msg is only the repo's own" links_to "$hooks/commit-msg" chain
check "guardrails: installs" run "$copy/guardrails/install" full
check "guardrails: a hook the new profile adds takes chain's place" same "$copy/guardrails/git-hooks/commit-msg" "$hooks/commit-msg"
check "guardrails: and chain is as it was" same "$copy/guardrails/git-hooks/chain" "$hooks/chain"
if [[ $(uname) == Linux ]]; then
  check "guardrails: old temp files get cleaned" same "$copy/guardrails/claude-tmp.conf" "$home/.config/user-tmpfiles.d/claude-tmp.conf"
  check "guardrails: the cleanup is switched on" lines_matching 1 'enable --now systemd-tmpfiles-clean.timer' "$home/systemctl-calls"
fi
check "guardrails: a hook without a file of its own links to chain" links_to "$hooks/post-commit" chain
git init -q --bare -b main "$tmp/remote.git"
work="$tmp/work"
git init -q -b main "$work"
git -C "$work" remote add origin "$tmp/remote.git"
commit() { SKIP_GITLEAKS=1 git -C "$work" commit -q --allow-empty -m "$1"; }
printf '#!/bin/sh\ntouch "%s/own-hook-ran"\n' "$tmp" >"$work/.git/hooks/post-commit"
chmod +x "$work/.git/hooks/post-commit"
check "guardrails: a plain commit goes through" run commit "one"
check "guardrails: the repo's own hook still runs" test -f "$tmp/own-hook-ran"
check "guardrails: a commit crediting an AI is refused" refuses commit "two

Co-Authored-By: Claude <noreply@anthropic.com>"
check "guardrails: a first push goes through" run git -C "$work" push -q origin main
run git -C "$work" commit -q --amend --allow-empty -m "rewritten" --no-verify
check "guardrails: a force push is refused" refuses git -C "$work" push -q --force origin main
check "guardrails: ALLOW_FORCE_PUSH=1 lets it through" run env ALLOW_FORCE_PUSH=1 git -C "$work" push -q --force origin main
git -C "$work" worktree add -q -b topic "$tmp/work-topic" main
check "guardrails: a new branch with no commit of its own is refused" refuses git -C "$tmp/work-topic" push -q -u origin topic
check "guardrails: and it names the folder" grep -q "You are in .*/work-topic\." "$out"
check "guardrails: ALLOW_EMPTY_BRANCH=1 lets it through" run env ALLOW_EMPTY_BRANCH=1 git -C "$tmp/work-topic" push -q origin topic
check "guardrails: deleting it goes through" run git -C "$tmp/work-topic" push -q origin :topic
check "guardrails: by the remote's address it is refused too" refuses git -C "$tmp/work-topic" push -q "$tmp/remote.git" topic
git init -q --bare -b trunk "$tmp/fork.git"
git -C "$work" remote set-url --push origin "$tmp/fork.git"
check "guardrails: a first push to an empty fork goes through" run git -C "$work" push -q origin main:trunk
check "guardrails: a default branch by another name counts" refuses git -C "$tmp/work-topic" push -q origin topic
git -C "$work" remote set-url --delete --push origin '.*'
git clone -q "$tmp/remote.git" "$tmp/another"
SKIP_GITLEAKS=1 git -C "$tmp/another" commit -q --allow-empty -m "other"
check "guardrails: a push from another clone goes through" run git -C "$tmp/another" push -q origin main
check "guardrails: main moved since the last fetch: still refused" refuses git -C "$tmp/work-topic" push -q origin topic
git -C "$tmp/another" push -q "$tmp/fork.git" main:trunk
git -C "$work" remote set-url --push origin "$tmp/fork.git"
check "guardrails: a fork whose default branch isn't here: it can't tell, so it goes through" run git -C "$tmp/work-topic" push -q origin topic
git -C "$work" remote set-url --delete --push origin '.*'
printf '#!/bin/sh\ncase "$*" in *receive-pack*) shift; eval "exec $*" ;; *) exec sleep 60 ;; esac\n' >"$tmp/slow-ssh"
chmod +x "$tmp/slow-ssh"
check "guardrails: a remote that doesn't answer holds no push up" run within 20 env GIT_SSH="$tmp/slow-ssh" GIT_SSH_VARIANT=simple git -C "$tmp/work-topic" push -q "ssh://host$tmp/remote.git" topic
run git -C "$work" push -q origin :topic
git -C "$work" pull -q --ff-only origin main
check "guardrails: a branch at an older main is refused too" refuses git -C "$tmp/work-topic" push -q origin topic
run env ALLOW_EMPTY_BRANCH=1 git -C "$tmp/work-topic" push -q origin topic
git -C "$tmp/work-topic" merge -q --ff-only main
check "guardrails: a branch that is there can catch up with main" run git -C "$tmp/work-topic" push -q origin topic
run git -C "$tmp/work-topic" push -q origin :topic
check "guardrails: a tag on main goes through" run git -C "$work" push -q origin main:refs/tags/v1
SKIP_GITLEAKS=1 git -C "$tmp/work-topic" commit -q --allow-empty -m "work"
check "guardrails: a new branch with a commit goes through" run git -C "$tmp/work-topic" push -q origin topic
if command -v gitleaks >/dev/null; then
  printf 'aws_key = "AKIA%s"\n' "Z7Q3XWJ5RT2MNB6K" >"$work/config"
  git -C "$work" add config
  check "guardrails: a commit with a secret is refused" refuses git -C "$work" commit -q -m "key"
  check "guardrails: and gitleaks is what refused it" grep -q '^gitleaks: a secret' "$out"
else
  echo "skip guardrails: a commit with a secret is refused (no gitleaks here)"
fi
# docker: a stand-in for the real one says what reached it, and answers `compose config`.
mkdir -p "$tmp/real"
cat >"$tmp/real/docker" <<'EOF'
#!/bin/sh
case "$*" in
  *config) [ "$2" = -f ] && cat "$3" ;;
  *) echo "real: $*" ;;
esac
EOF
chmod +x "$tmp/real/docker"
printf 'services:\n  a:\n    privileged: true\n' >"$tmp/privileged.yml"
printf 'services:\n  a:\n    image: b\n' >"$tmp/plain.yml"
guarded() { run env PATH="$home/.local/bin:$tmp/real:$PATH" "$@"; }
stopped() { refuses env PATH="$home/.local/bin:$tmp/real:$PATH" "$@" && grep -q '^docker: refused' "$out" && ! grep -q '^real:' "$out"; }
reached() { guarded "$@" && grep -q '^real:' "$out"; }
check "docker: installs before the real one" guarded "$copy/guardrails/install" full
check "docker: the guard is in ~/.local/bin" same "$copy/guardrails/docker" "$home/.local/bin/docker"
check "heavy-job: installed when the profile asks" same "$copy/guardrails/heavy-job" "$home/.local/bin/heavy-job"
check "show-env: installed when the profile asks" same "$copy/guardrails/show-env" "$home/.local/bin/show-env"
check "docker: and it says it is in use" grep -q '^docker: privileged containers are refused' "$out"
check "docker: run --privileged is refused" stopped docker run -d --name a --privileged b
check "docker: with options before run too" stopped docker --context c container run --privileged=true b
check "docker: create --privileged is refused" stopped docker create --privileged b
check "docker: a Compose file that asks for it is refused" stopped docker compose -f "$tmp/privileged.yml" up -d
check "docker: a plain Compose file goes through" reached docker compose -f "$tmp/plain.yml" up -d
check "docker: that Compose file can still be stopped" reached docker compose -f "$tmp/privileged.yml" down
check "docker: a plain run goes through, as it was" reached docker run --rm b sh -c "a  b"
check "docker: its arguments are untouched" grep -qx 'real: run --rm b sh -c a  b' "$out"
check "docker: --privileged=false goes through" reached docker run --privileged=false b
check "docker: the word in another command goes through" reached docker exec a grep --privileged run
check "docker: ALLOW_PRIVILEGED=1 lets it through" reached env ALLOW_PRIVILEGED=1 docker run --privileged b
# private-terms: a listed repo's push is read, any other isn't.
# shellcheck disable=SC2088 # the file holds the ~ as it is
printf '# a note\nme/public %s Host-Q7-docs\n' '~/terms' >"$home/.config/git/public-repos"
printf '# mine\nHost-Q7\n' >"$home/terms"
git init -q --bare -b main "$tmp/me/public.git"
git -C "$work" remote add public "$tmp/me/public.git"
git -C "$work" rm -q --cached config 2>/dev/null || true
caught() { refuses "$@" && grep -q ": term [0-9]" "$out"; }  # refused for a term, not for an error
push() { git -C "$work" push -q "$1" main; }
add() { # FILE TEXT MESSAGE
  mkdir -p "$(dirname "$work/$1")"
  printf "$2" >"$work/$1"
  git -C "$work" add "$1"
  SKIP_GITLEAKS=1 git -C "$work" commit -q -m "$3"
}
undo() { git -C "$work" reset -q --hard HEAD~"$1"; }
check "private-terms: a clean first push goes through" run push public
check "private-terms: a term in an empty branch's name is refused" caught git -C "$work" push -q public main:host-q7
check "private-terms: and isn't shown" lines_matching 0 'ost-q7' "$out"
run add notes 'at host-q7.lan\n' "notes"
run add notes 'nothing\n' "take it out"
check "private-terms: a term added in one commit and removed in the next is refused" caught push public
check "private-terms: it says where" grep -q ' notes:1: term 2$' "$out"
check "private-terms: and never the term" lines_matching 0 'ost-' "$out"
check "private-terms: a repo that isn't listed isn't read" run push origin
undo 2
run add notes 'see host-q7-docs\n' "a word it may say"
check "private-terms: a word the repo may say goes through" run push public
run add notes 'host-q7-docs on host-q7\n' "both"
check "private-terms: but not the term beside it" caught push public
undo 1
run add notes '++ on host-q7\n' "plus signs"
check "private-terms: an added line that looks like a diff's header is read" caught push public
undo 1
run commit "Reach host-q7"
check "private-terms: a term in a message is refused" caught push public
undo 1
run add host-q7/a 'x\n' "a path"
check "private-terms: a term in a path is refused" caught push public
undo 1
run add picture 'a\0host-q7\n' "a binary"
check "private-terms: a binary file isn't read" run push public
run git -C "$work" tag -a v1 -m "from host-q7"
check "private-terms: a term in a tag's message is refused" caught git -C "$work" push -q public v1
run git -C "$work" checkout -q -b side
run add side 'x\n' "side"
run git -C "$work" checkout -q main
run git -C "$work" merge -q --no-ff --no-commit side
run add merged 'host-q7\n' "Merge side"
check "private-terms: a term added in the merge itself is refused" caught push public
undo 1
run git -C "$work" tag -d v1
run git -C "$work" tag -a inner -m "from host-q7"
run git -C "$work" tag -a outer inner -m "clean"
check "private-terms: a term in a tag inside a tag is refused" caught git -C "$work" push -q public outer
for side in one two; do
  run git -C "$work" checkout -q -b "$side" main
  run add "$side" 'x\n' "$side"
done
run git -C "$work" checkout -q main
run git -C "$work" merge -q --no-ff --no-commit one two
run add merged 'host-q7\n' "Merge both"
check "private-terms: a term added in a merge of three is refused" caught push public
undo 1
run add 'Host-Q7 b/file' 'host-q7\n' "a path like a diff's header"
check "private-terms: a term in an odd path is refused" caught push public
check "private-terms: and the path isn't shown" lines_matching 0 'ost-Q7 b' "$out"
undo 1
run add 'a"host-q7' 'x\n' "a quote"
check "private-terms: a term in a quoted path is refused" caught push public
undo 1
run commit "$(printf 'ok\002\nhost-q7')"
check "private-terms: a term after a control character is refused" caught push public
run git -C "$work" replace HEAD "$(git -C "$work" commit-tree -p HEAD~1 -m clean "HEAD^{tree}")"
check "private-terms: a replaced commit is read as it is sent" caught push public
run git -C "$work" replace -d HEAD
run git -C "$work" update-ref refs/remotes/public/old HEAD
check "private-terms: an old idea of the remote hides nothing" caught push public
run git -C "$work" update-ref -d refs/remotes/public/old
undo 1
printf 'caf\303\251-q7\n' >>"$home/terms"
run git -C "$work" config i18n.logOutputEncoding latin1
run commit "$(printf 'at caf\303\251-q7')"
check "private-terms: a term with an accent is refused" caught push public
undo 1
run add notes 'already here\nhost-q7\n' "a term, pushed past the hook"
run git -C "$work" push -q --no-verify public main
run add notes 'already here, changed\nhost-q7\n' "beside it"
check "private-terms: a line that is out already doesn't stop the next push" run push public
check "private-terms: nor a push with nothing new" run push public
check "private-terms: nor a new branch pushed by address" run env ALLOW_EMPTY_BRANCH=1 git -C "$work" push -q "$tmp/me/public.git" main:again
run git -C "$work" mv notes moved
run git -C "$work" commit -q -m "rename"
check "private-terms: nor a renamed file whose line is out" run push public
printf 'already here, changed\r\nhost-q7\r\n' >"$work/moved"
run git -C "$work" commit -qam "line endings"
check "private-terms: nor other line endings" run push public
run git -C "$work" checkout -q -b behind HEAD~2
run git -C "$work" merge -q --no-ff -m "catch up" main
check "private-terms: nor a merge that ends up like one side" run git -C "$work" push -q public behind
run git -C "$work" checkout -q main
run add bytes 'caf\303\251-q7 \377\n' "an odd byte"
check "private-terms: one odd byte hides no accent" caught push public
undo 1
run git -C "$work" -c i18n.commitEncoding=ISO-8859-1 commit -q --allow-empty -m "$(printf 'caf\303\251-q7')"
check "private-terms: nor does a wrong encoding" caught push public
undo 1
printf 'host\342\200\223q8\nSTRASSE-Q7\n' >>"$home/terms"
run add bytes 'host\226q8\n' "Windows-1252"
check "private-terms: a Windows text is read" caught push public
undo 1
run commit "$(printf 'Stra\303\237e-q7')"
check "private-terms: a sharp s is two" caught push public
check "private-terms: another way to write the address is the same repo" caught git -C "$work" push -q "$tmp/me//public.git/." main
undo 1
check "private-terms: a no-break space in a branch's name is fine" run env ALLOW_EMPTY_BRANCH=1 git -C "$work" push -q public "main:refs/heads/a$(printf '\302\240')b"
run git -C "$work" tag -a out -m "host-q7, pushed past the hook"
run git -C "$work" push -q --no-verify public out
check "private-terms: a tag that is out can get another name" run git -C "$work" push -q public refs/tags/out:refs/tags/out2
run git -C "$work" tag -d out
run git -C "$work" tag -a host-q7 -m clean
check "private-terms: a tag's own name is read" caught git -C "$work" push -q public refs/tags/host-q7:refs/tags/v2
run git -C "$work" tag -d host-q7
# A merge of a signed tag keeps the tag, message and all, in the commit's headers.
signed=$({ git -C "$work" cat-file commit HEAD | sed '/^$/,$d'
  printf 'mergetag object %s\n type commit\n tag v9\n tagger t <t@example.com> 0 +0000\n \n from host-q7\n\nclean\n' "$(git -C "$work" rev-parse HEAD)"
} | git -C "$work" hash-object -t commit -w --stdin)
check "private-terms: the tag a merge keeps is read" caught git -C "$work" push -q public "$signed:refs/heads/signed"
git clone -q "$tmp/me/public.git" "$tmp/other" 2>/dev/null
run git -C "$tmp/other" checkout -q main
run git -C "$tmp/other" commit -q --allow-empty -m "elsewhere"
run git -C "$tmp/other" push -q --no-verify origin main
run commit "host-q7"
check "private-terms: behind the remote, it says to fetch first" caught git -C "$work" push -q public main:later
check "private-terms: behind the remote, and how" grep -q 'git fetch first' "$out"
undo 1
mkdir -p "$home/host-q7"
cp "$home/terms" "$home/host-q7/terms"
cp "$home/.config/git/public-repos" "$tmp/list"
echo 'me/public ~/host-q7/terms' >"$home/.config/git/public-repos"
run commit "at host-q7"
check "private-terms: a term in the terms file's own path is refused" caught git -C "$work" push -q public main:later
check "private-terms: and isn't shown" lines_matching 0 'ost-' "$out"
printf '\357\273\277host-q7\n' >"$home/host-q7/terms"
check "private-terms: a byte-order mark hides no term" caught git -C "$work" push -q public main:later
undo 1
printf 'broken\n' >"$home/.config/git/public-repos"
check "private-terms: a broken line doesn't stop other repos" run env ALLOW_EMPTY_BRANCH=1 git -C "$work" push -q public main:later
cp "$tmp/list" "$home/.config/git/public-repos"
rm "$home/terms"
run commit "clean"
check "private-terms: a listed repo without its terms is refused" refuses push public
rm "$home/.config/git/public-repos"
echo "me/listed ~/terms" >"$full/public-repos"
echo "# mine" >>"$hooks/pre-push"
check "guardrails: a hook edited here: it says that pushes aren't checked" refuses "$copy/guardrails/install" full
check "guardrails: the profile's public repos are installed" same "$full/public-repos" "$home/.config/git/public-repos"
check "guardrails: --force, but git doesn't use these hooks: it says so" refuses env GIT_CONFIG_GLOBAL=/dev/null "$copy/guardrails/install" full --force
echo "# mine" >>"$hooks/pre-push"
check "guardrails: installed over an edited hook again" refuses "$copy/guardrails/install" full
check "guardrails: a hook edited here is kept" grep -q '^# mine' "$hooks/pre-push"
check "guardrails: --force replaces it" run "$copy/guardrails/install" full --force
check "guardrails: --force: it is this repo's again" same "$copy/guardrails/git-hooks/pre-push" "$hooks/pre-push"
home="$tmp/home-guard-work"
mkdir -p "$home"
rm "$copy/profiles/example/guardrails"
check "guardrails, a profile that asks for none: installs" run "$copy/guardrails/install" example
check "guardrails, a profile that asks for none: the force-push guard is there" same "$copy/guardrails/git-hooks/pre-push" "$home/.config/git/hooks/pre-push"
check "guardrails, a profile that asks for none: commits aren't checked" links_to "$home/.config/git/hooks/commit-msg" chain

# readme-video's plan: from a storyboard and a take's notes alone.
film="$tmp/film"
mkdir -p "$film/takes"
printf '100 mark open\n103 click\n112 mark shut\n' >"$film/takes/tour.times"
cat >"$film/tour.toml" <<'EOF'
name = "example"
logo = "icon.svg"
material = "unused"
wall = "wall.webp"
slow = 6
[pane]
left = [5, 53, 735, 1382]
[[section]]
title = "One thing"
line = "What it does."
shots = [{ pane = "left", take = "tour", mark = "open", from = 0, until = "shut", to = 1, pace = 1.5 }]
EOF
check "readme-video: plans a storyboard" run env MATERIAL="$film" python3 "$copy/extras/readme-video/film.py" plan "$film/tour.toml"
check "readme-video: with the shot's length" grep -q "2\.0" "$out"

# coordinate's watcher: only a thread this one launched, and only if its latest run is the one that failed.
t3="$tmp/t3"
mkdir -p "$t3/userdata"
python3 - "$t3/userdata/statev2.sqlite" <<'PY'
import json, sqlite3, sys
db = sqlite3.connect(sys.argv[1])
db.execute("create table orchestration_v2_projection_threads (thread_id, title, payload_json)")
db.execute("create table orchestration_v2_projection_runs (thread_id, ordinal, status, completed_at, payload_json)")
for thread, parent, runs in [
    ("mine", "me", ["completed", "failed"]),
    ("resumed", "me", ["failed", "running"]),
    ("other", "someone", ["failed"]),
]:
    payload = {"launchedFrom": {"threadId": parent}, "limitRecovery": {"resetAt": "13:00"}}
    db.execute("insert into orchestration_v2_projection_threads values (?, ?, ?)", (thread, f"Title {thread}", json.dumps(payload)))
    for ordinal, status in enumerate(runs, 1):
        db.execute("insert into orchestration_v2_projection_runs values (?, ?, ?, '2026-01-02', '{}')", (thread, ordinal, status))
db.commit()
PY
watch="$copy/skills/coordinate/watch-stopped.py"
check "coordinate: the watcher ends when a thread stops" run env WATCH_EVERY=0 T3CODE_HOME="$t3" T3CODE_THREAD_ID=me python3 "$watch" 2026-01-01
check "coordinate: it says which, and that it's the quota" grep -q 'out of quota until 13:00: "Title mine"' "$out"
check "coordinate: not one that went on, nor another coordinator's" lines_matching 1 '^Stopped' "$out"
echo "not a database" >"$t3/userdata/statev2.sqlite"
check "coordinate: a database it can't read ends the watch" refuses env WATCH_EVERY=0 T3CODE_HOME="$t3" T3CODE_THREAD_ID=me python3 "$watch"

# heavy-job: its queue in a folder of its own, and seconds where it waits minutes.
queue="$copy/guardrails/heavy-job"
export HEAVY_JOB_DIR="$tmp/queue" HEAVY_JOB_IDLE=2
unset HEAVY_JOB
export HOME="$tmp/queue-home"  # this machine's own file may name a project
mkdir -p "$HEAVY_JOB_DIR" "$HOME"
job() { python3 "$queue" --free 0 "$@"; }
until_file() { for _ in $(seq 100); do [[ -e $1 ]] && return; sleep 0.1; done; return 1; }
exits() { local want=$1 got=0; shift; "$@" >"$out" 2>&1 || got=$?; [[ $got == "$want" ]]; }
check "heavy-job: the command's exit code comes back" exits 3 job sh -c "exit 3"
for file in line gate lock first; do
  check "heavy-job: another user's jobs can lock heavy-job.$file" mode_is "$HEAVY_JOB_DIR/heavy-job.$file" 666
done
check "heavy-job: one that isn't there" exits 127 job no-such-command
check "heavy-job: a job started by a job doesn't wait for itself" exits 0 job python3 "$queue" true
check "heavy-job: but its own time limit counts" exits 124 job python3 "$queue" --max 1s sleep 30
check "heavy-job: too long, and it is stopped" exits 124 job --max 1s sleep 30
check "heavy-job: the turn is free again" exits 0 job true

busy='touch "$0"; while [ ! -e "$1" ]; do :; done'
job sh -c "$busy" "$tmp/first" "$tmp/end" &
first=$!
until_file "$tmp/first"
job sh -c 'echo second >>"$0"' "$tmp/order" >/dev/null 2>&1 &
second=$!
sleep 1
job sh -c 'echo third >>"$0"' "$tmp/order" >"$tmp/third" 2>&1 &
third=$!
sleep 3
check "heavy-job: those behind a job at work wait, past the time for an idle one" absent "$tmp/order"
[[ $(uname) != Linux ]] || check "heavy-job: --status shows one running and two waiting" \
  bash -c "python3 '$queue' --status | tee '$out' | grep -q '^Running: 1' && grep -q '^Waiting, oldest first: 2' '$out'"
touch "$tmp/end"
wait "$first" "$second" "$third" || true
check "heavy-job: first come, first served" [ "$(tr '\n' ' ' <"$tmp/order")" = "second third " ]

# One project goes first. Args: the name in the file; prints the order in which four jobs ran.
in_turns() {
  local home="$tmp/first-home" log="$tmp/turns" pids=() name folder
  rm -rf "$home" "$log" "$tmp/holds" "$tmp/let-go"
  mkdir -p "$home/.config/heavy-job" "$home/work/shop/app" "$home/work/shop-2"
  echo "$1" >"$home/.config/heavy-job/first"
  job sh -c "$busy" "$tmp/holds" "$tmp/let-go" >/dev/null 2>&1 &
  pids+=($!)
  until_file "$tmp/holds"
  for name in one:shop-2 two:shop-2 shop:shop/app; do
    folder=${name#*:}
    (cd "$home/work/$folder" && HOME="$home" job sh -c 'echo "$0" >>"$1"' "${name%:*}" "$log" >/dev/null 2>&1) &
    pids+=($!)
    sleep 1
  done
  if [[ $(uname) == Linux ]]; then HOME="$home" python3 "$queue" --status >"$out"; fi
  (cd "$home/work/shop-2" && HOME="$home" job sh -c 'echo late >>"$0"' "$log" >/dev/null 2>&1) &
  pids+=($!)
  sleep 1
  touch "$tmp/let-go"
  wait "${pids[@]}" || true
  tr '\n' ' ' <"$log"
}
check "heavy-job: the project that goes first passes those that wait, and they keep their order" [ "$(in_turns shop)" = "shop one two late " ]
[[ $(uname) != Linux ]] || check "heavy-job: --status says who goes first, and lists it first" \
  bash -c "grep -q '^Goes first: shop' '$out' && grep -A1 '^Waiting' '$out' | grep -q 'work/shop/app'"
check "heavy-job: with nobody in the file, first come, first served" [ "$(in_turns "")" = "one two shop late " ]

job --beside sh -c 'touch "$0"; until [ -e "$1" ]; do sleep 0.1; done' "$tmp/one" "$tmp/one-end" &
until_file "$tmp/one"
check "heavy-job: --beside runs next to another" within 20 env HEAVY_JOB_IDLE=600 python3 "$queue" --free 0 --beside true
touch "$tmp/one-end"
wait $!

if [[ $(uname) == Linux ]]; then
  gone() { ! pgrep -f "sleep $1" >/dev/null; }
  job sh -c 'setsid sleep 4711 & exit 0' >"$out" 2>&1
  check "heavy-job: what a job leaves running is stopped" gone 4711
  check "heavy-job: and it says so" grep -q 'what it left running was stopped' "$out"

  T3CODE_THREAD_ID=its-thread python3 "$queue" --free 0 sh -c 'touch "$0"; exec sleep 4712' "$tmp/idle" 2>/dev/null &
  idle=$!
  until_file "$tmp/idle"
  check "heavy-job: behind one that does nothing, it gives up" exits 75 within 20 python3 "$queue" --free 0 true
  check "heavy-job: and says whose it is" grep -q 'in front has done nothing.*' "$out"
  check "heavy-job: with its thread" grep -q 'T3 thread its-thread' "$out"
  kill -KILL "$idle"
  wait "$idle" 2>/dev/null || true
  check "heavy-job: one that is killed takes its command with it" gone 4712
  check "heavy-job: and its turn is free" exits 0 job true
  python3 "$queue" --free 0 sh -c 'setsid sleep 4714 & touch "$0"; wait' "$tmp/loose" &
  loose=$!
  until_file "$tmp/loose"
  kill -KILL "$loose"
  wait "$loose" 2>/dev/null || true
  check "heavy-job: what outlives a killed one keeps the turn" exits 75 within 20 python3 "$queue" --free 0 true
  check "heavy-job: a mark of a job that ended doesn't skip the queue" exits 75 within 20 env HEAVY_JOB="$loose" python3 "$queue" --free 0 true
  pkill -f "sleep 4714"
  check "heavy-job: with no memory it doesn't start" exits 75 python3 "$queue" --free 9999 touch "$tmp/never"
  check "heavy-job: nothing was run" absent "$tmp/never"
  # A script of another project that locks the same two files by itself.
  (exec 8>>"$HEAVY_JOB_DIR/heavy-job.gate" 7>>"$HEAVY_JOB_DIR/heavy-job.lock"; flock 8; flock 7; exec 8>&-; touch "$tmp/theirs"; exec sleep 4713) &
  theirs=$!
  until_file "$tmp/theirs"
  check "heavy-job: it waits for another project's own script, and sees it idle" exits 75 within 20 python3 "$queue" --free 0 true
  kill "$theirs"
  wait "$theirs" 2>/dev/null || true
  # With nobody in the file, it keeps its place among heavy-job's own.
  rm -f "$tmp/end" "$tmp/order"
  job sh -c "$busy" "$tmp/before" "$tmp/end" &
  until_file "$tmp/before"
  job sh -c 'echo one >>"$0"' "$tmp/order" 2>/dev/null &
  sleep 1
  job sh -c 'echo two >>"$0"' "$tmp/order" 2>/dev/null &
  sleep 1
  (exec 8>>"$HEAVY_JOB_DIR/heavy-job.gate" 7>>"$HEAVY_JOB_DIR/heavy-job.lock"; flock 8; flock 7; exec 8>&-; echo theirs >>"$tmp/order") &
  sleep 1
  touch "$tmp/end"
  wait
  check "heavy-job: another project's own script waits behind those that came before" [ "$(tr '\n' ' ' <"$tmp/order")" = "one two theirs " ]
  # And one that goes first, by the steps in heavy-job's help.
  rm -f "$tmp/end" "$tmp/order"
  job sh -c "$busy" "$tmp/again" "$tmp/end" &
  until_file "$tmp/again"
  job sh -c 'echo ours >>"$0"' "$tmp/order" 2>/dev/null &
  sleep 1
  (exec 6>>"$HEAVY_JOB_DIR/heavy-job.first" 8>>"$HEAVY_JOB_DIR/heavy-job.gate" 7>>"$HEAVY_JOB_DIR/heavy-job.lock"
    flock -s 6; flock 8; flock 7; exec 6>&-; exec 8>&-; echo theirs >>"$tmp/order") &
  sleep 1
  touch "$tmp/end"
  wait
  check "heavy-job: another project's own script can go first too" [ "$(tr '\n' ' ' <"$tmp/order")" = "theirs ours " ]
fi

# show-env, and the hook that keeps agents from printing a secrets file.
home="$tmp/home-secrets"
mkdir -p "$home/.claude" "$home/.claude-second"
echo '{}' >"$home/.claude-second/.claude.json"
echo '{"theme": "dark", "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "mine"}]}]}}' >"$home/.claude/settings.json"
chmod 600 "$home/.claude/settings.json"
echo theirs >"$home/other"
ln -s "$home/other" "$home/.claude/settings.json.new"
touch "$home/.claude-second/settings.json"
chmod 640 "$home/.claude-second/settings.json"
mkdir -p "$home/.codex" "$home/.gemini/config" "$home/.config/opencode"
echo '{"hooks": {}}' >"$home/.codex/hooks.json"
echo '{"mine": {"PreToolUse": []}}' >"$home/.gemini/config/hooks.json"
check "show-env: installs" run "$copy/guardrails/install" full
check "show-env: it says Codex has to trust it" grep -q '/hooks, and trust it' "$out"
check "show-env: Codex gets the guard" json_is "$home/.codex/hooks.json" hooks.PreToolUse.0.matcher '"Bash"'
check "show-env: Antigravity too, under a name" json_is "$home/.gemini/config/hooks.json" secrets-guard.PreToolUse.0.matcher '"run_command|read_file"'
check "show-env: beside the ones it has" json_is "$home/.gemini/config/hooks.json" mine '{"PreToolUse": []}'
check "show-env: OpenCode gets the plugin" same "$copy/guardrails/show-env.opencode.js" "$home/.config/opencode/plugins/secrets-guard.js"
settings=$(cat "$home/.claude/settings.json")
check "show-env: the machine's own hook stays" json_is "$home/.claude/settings.json" hooks.PreToolUse.0.hooks.0.command '"mine"'
check "show-env: and the guard goes beside it" json_is "$home/.claude/settings.json" hooks.PreToolUse.1.hooks.0.command "\"$home/.local/bin/show-env --guard\""
check "show-env: every account gets it" json_is "$home/.claude-second/settings.json" hooks.PreToolUse.0.matcher '"Bash|Read"'
check "show-env: the settings keep their mode" mode_is "$home/.claude/settings.json" 600
check "show-env: empty ones too" mode_is "$home/.claude-second/settings.json" 640
check "show-env: a link beside them isn't followed" grep -qx theirs "$home/other"
run "$copy/guardrails/install" full
check "show-env: a second time changes nothing" [ "$settings" = "$(cat "$home/.claude/settings.json")" ]
guard="$copy/guardrails/show-env"
cat >"$tmp/cases.py" <<'EOF'
import json, subprocess, sys
guard, cases = sys.argv[1:]
wrong = seen = 0
for line in open(cases):
    if line.startswith("#"):
        continue
    expected, command = line.rstrip("\n").split("\t")
    call = json.dumps({"tool_name": "Bash", "tool_input": {"command": command.replace("\\n", "\n")}})
    status = subprocess.run([guard, "--guard"], input=call, text=True, capture_output=True).returncode
    seen += 1
    if status != {"no": 2, "ok": 0}[expected]:
        wrong += 1
        print("%s, but exit %d: %s" % (expected, status, command))
sys.exit(1 if wrong or not seen else 0)
EOF
check "show-env: every case in show-env.cases" run python3 -I "$tmp/cases.py" "$guard" "$copy/guardrails/show-env.cases"
reads() {  # the status expected, a file
  local status=0
  printf '{"tool_name": "Read", "tool_input": {"file_path": "%s"}}' "$2" | "$guard" --guard 2>/dev/null || status=$?
  [[ $status == "$1" ]]
}
check "show-env: reading a .env as a file is refused" reads 2 /srv/app/.env
check "show-env: its example can be read" reads 0 /srv/app/.env.example
antigravity() { printf '{"toolCall": {"name": "x", "args": {"%s": "%s"}}}' "$1" "$2" | "$guard" --guard >"$out"; }
check "show-env: Antigravity's form of a command" antigravity CommandLine "cat .env"
check "show-env: is refused as it expects" json_is "$out" decision '"deny"'
check "show-env: and a file read" antigravity Path /srv/app/.env
check "show-env: is refused too" json_is "$out" decision '"deny"'
check "show-env: what is fine gets no answer" antigravity CommandLine "cut -d= -f1 .env"
check "show-env: none at all" [ ! -s "$out" ]
if command -v node >/dev/null; then
  cat >"$tmp/plugin.mjs" <<'EOF'
const { default: plugin } = await import(process.argv[2])
let before
await plugin.setup({ tool: { hook: async (_, callback) => { before = callback } } })
const refuses = (tool, input) => before({ tool, input }).then(() => false, (error) => error.message.startsWith("Refused"))
const [command, file, other] = [await refuses("shell", { command: "cat .env" }), await refuses("read", { path: ".env" }), await refuses("shell", { command: "ls" })]
process.exit(command && file && !other ? 0 : 1)
EOF
  cp "$home/.config/opencode/plugins/secrets-guard.js" "$tmp/plugin-installed.mjs"
  check "show-env: OpenCode's plugin refuses, and only what it should" run node "$tmp/plugin.mjs" "$tmp/plugin-installed.mjs"
  sed 's/startsWith("Refused")/startsWith("")/; s/command && file && !other/!command \&\& !file/' "$tmp/plugin.mjs" >"$tmp/plugin-none.mjs"
  check "show-env: without show-env it stops nothing" env HOME="$tmp/nowhere" node "$tmp/plugin-none.mjs" "$tmp/plugin-installed.mjs"
fi
echo '[]' >"$home/.codex/hooks.json"
echo '# older' >>"$home/.local/bin/show-env"
rm "$home/.config/opencode/plugins/secrets-guard.js"
check "show-env: a hooks file in another form, and a show-env that isn't this one: it fails" refuses "$copy/guardrails/install" full
check "show-env: it names the file" grep -q 'NOT refusing.*/.codex/hooks.json' "$out"
check "show-env: which stays as it was" [ "$(cat "$home/.codex/hooks.json")" = "[]" ]
check "show-env: it says the command is another" grep -q "show-env isn't this repo's" "$out"
check "show-env: and the others still get theirs" same "$copy/guardrails/show-env.opencode.js" "$home/.config/opencode/plugins/secrets-guard.js"
rm "$home/.codex/hooks.json"
check "show-env: --force puts it right" run "$copy/guardrails/install" full --force
check "show-env: reading a key file is refused" reads 2 /home/me/.config/gh/hosts.yml
echo 'c2VjcmV0==' >"$tmp/a-key"
check "show-env: it shows nothing of a key file" refuses "$guard" "$tmp/a-key"
check "show-env: nor when it comes from another command" [ -z "$(printf 'c2VjcmV0==\nc2VjcmV0MTIzNDU2Nzg=\n' | "$guard" -)" ]
check "show-env: not even a part" lines_matching 0 'c2V' "$out"
check "show-env: a call it can't read stops nothing" [ "$(echo nonsense | "$guard" --guard 2>/dev/null; echo $?)" = 1 ]
cat >"$tmp/a.env" <<'EOF'
# note
TZ=Europe/Paris
export DATA_DIR=/srv/data
PORT=8080
API_TOKEN=abc123
FRIENDS_INVITE_PAGE=https://example.com/i/abc
FEED=https://me:pw@example.com/feed
ODD=q8Zr71LmPq02XvTy
EMPTY_KEY=
TEXT="first
second secret line
THIRD=1
last"
DOOR_PIN=482901
BACKUP_CODES=123456
CALLBACK=https://example.com/#access_token=abc
CALENDAR=https://example.com/c?id=abc
LAST_DIR=/srv/last
EOF
run "$guard" "$tmp/a.env" >/dev/null
check "show-env: what is harmless is shown" [ "$(grep -v hidden "$out" | tr '\n' ' ')" = "DATA_DIR=/srv/data PORT=8080 EMPTY_KEY= LAST_DIR=/srv/last " ]
check "show-env: the rest is hidden, with its length" grep -qx 'API_TOKEN=(hidden, 6 characters)' "$out"
check "show-env: no line without a name" lines_matching 0 'second\|THIRD' "$out"
run "$guard" "$tmp/a.env" TZ API_TOKEN FRIENDS_INVITE_PAGE FEED ODD TEXT DOOR_PIN CALENDAR CALLBACK
check "show-env: a variable by its name, unless it looks like a secret" [ "$(grep -v hidden "$out")" = "TZ=Europe/Paris" ]
check "show-env: from another command" [ "$("$guard" - PORT <"$tmp/a.env")" = "PORT=8080" ]

exit "$failed"
