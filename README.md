<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/logo-dark.svg">
    <img src="docs/images/logo-light.svg" alt="agent-setup" height="72">
  </picture>
</h1>

My setup for working with coding agents: the rules they all follow, a few skills, and guardrails that
hold whatever an agent decides. It is opinionated, and it is the one I use every day. Take one skill, or
fork the whole thing.

![A 44-second tour without sound: one thread is asked what to do next and proposes three tasks; each gets a thread of its own, on the PC or the server; another model reviews the first and finds a bug; the coordinator shows the room before and after, and merges it only after a yes; the git hooks refuse a commit with a secret and a force push; and one command installs the same rules and skills](docs/images/tour.webp)

The projects in the tour are real and mine; the conversation is staged, in [T3 Code](https://t3.codes).

## How I use it

1. **One app for every agent.** Claude Code, Codex and OpenCode all run in [T3 Code](https://t3.codes),
   on my desktop and on a small server, side by side in one list.
2. **One coordinator per project.** I ask it what comes next. It proposes tasks, I choose, and it starts a
   thread for each, with an agent and a copy of the repo of its own.
3. **One model writes, another reviews.** Usually Claude writes and Codex reviews; OpenCode runs open
   models. That is my choice, not this repo's: it picks no model for you.
4. **I see the result, not the work.** The coordinator comes back with what the review found and a picture
   or the test results, and merges only after my yes.
5. **Guardrails, not prompts.** The agents don't ask me for permission. What stops a bad one is the
   [guardrails](#guardrails) below, the tests and that yes.

## T3 Code

![T3 Code in the Tokyo Codex theme: projects and their threads at the left, each with its machine, its assistant and its pull request; at the right, a coordinator shows a room before and after a fix, asks whether to merge it, and does after a yes](docs/images/t3-code.webp)

The theme is **Tokyo Codex**, dark and navy, and it is in this repo. To get only the theme, run this and
pick it in Settings → Appearance:

```console
mkdir -p ~/.t3/userdata/themes
curl -fsSL https://raw.githubusercontent.com/sergio-rs/agent-setup/main/t3/themes/tokyo-codex.json \
  -o ~/.t3/userdata/themes/tokyo-codex.json
```

What I change from the defaults: threads in groups, one per project; tool calls that worked stay hidden;
a system notification when a thread needs me; and no thread settles by itself, so nothing leaves the list
until I say so. It is all in [`t3/`](t3), and `t3/install` sets it up.

<details>
<summary><b>Split the right panel</b></summary>

In the desktop app, up to three panels one over another, such as the subagents over the linked pull
requests. Each has tabs of its own, and a tab can be dragged to another panel or to the lower part of one
to split it. **Overview**, in the panel's **+** menu, opens the subagents and the pull requests that way.

It is a small [patch](t3/split-panel/split-panel.patch) that your machine puts on T3's own source and builds,
for T3's **View → Use Custom Frontend…**. Unofficial: T3 Tools has nothing to do with it. That page runs with
T3's permissions, so read the patch first. It needs [Vite+](https://viteplus.dev/guide/), `rsync` and 4 GB
of disk, on Linux (the AppImage) or macOS:

```console
./t3/split-panel/install
```

It builds again by itself after each T3 update, in about a minute, and tells you only if it can't. To go
back: **View → Restore Bundled Frontend**, and `./t3/split-panel/install --remove`.

</details>

## Take one skill

For Claude Code, Codex, OpenCode, Antigravity and [others](https://github.com/vercel-labs/skills):

```console
npx skills add sergio-rs/agent-setup --skill coordinate
```

| Skill | What it does |
|---|---|
| [`coordinate`](skills/coordinate/SKILL.md) | Runs several tasks at once: one agent and one copy of the repo for each, a different model reviews every change, and nothing is merged without your yes. Made for T3 Code, works without it |
| [`verify`](skills/verify/SKILL.md) | Runs the project's own tests, linters and type checks for the change at hand, and says what it couldn't check |
| [`grilling`](skills/grilling/SKILL.md) | Questions you about a plan until nothing is assumed. Adapted from [Matt Pocock's](https://github.com/mattpocock/skills) |

One more is in `extras/`, tied to my tools: [`readme-video`](extras/readme-video/SKILL.md)
made the tour above.

## Install all of it

Read `RULES.md` first: those are my rules, and your agents will follow them. Then, on Linux or macOS,
with `git`, `jq` and `python3`:

```console
git clone https://github.com/sergio-rs/agent-setup ~/agent-setup && cd ~/agent-setup
./install.sh example           # rules and skills
./guardrails/install example   # git hooks; gitleaks too, if you want secrets checked
./claude/install example       # only with Claude Code
./t3/install example           # only with T3 Code, and with it closed
```

Each can be run again at any time. A file of yours that is in the way is kept and named; `--force`
replaces it. `t3/install` puts my preferences over yours and leaves what you had beside it, in
`settings.json.before-agent-setup`. Don't move the clone: the installed skills link to it.

## Guardrails

They hold for any assistant, whatever it decides, and for people too. A repo's own hooks keep running after
these.

| What it stops | How | To let one through |
|---|---|---|
| A force push that drops commits | `pre-push` | `ALLOW_FORCE_PUSH=1` |
| A new branch with no commit of its own, pushed from the wrong folder | `pre-push` | `ALLOW_EMPTY_BRANCH=1` |
| A private word, such as a name or a hostname, in a public repo | `pre-push`, against a list kept only on the machine | Allow the word in `public-repos` |
| A secret in a commit | `pre-commit`, with [gitleaks](https://github.com/gitleaks/gitleaks) | `SKIP_GITLEAKS=1`, or `git config hooks.skipGitleaks true` for a repo |
| A secrets file, such as a `.env` or a key, or the token of `gh`, printed into a conversation, also over `ssh` | A hook in each assistant. [`show-env`](guardrails/show-env)` FILE` shows one with the secrets hidden | `ALLOW_SECRETS=1` |
| A commit that credits an AI | `commit-msg` | Leave it out of the profile |
| A privileged container, which can take the machine's screen | `docker`, a script before the real one | `ALLOW_PRIVILEGED=1` |
| Agents that eat all the memory (Linux) | A cap of 20 GB for all of T3 Code's together | Change `guardrails/t3-memory.conf` |
| Two heavy jobs at once, and one that never ends | [`heavy-job`](guardrails/heavy-job)` COMMAND`: they take turns, and one that lasts over 45 minutes is stopped | `--beside`, a longer `--max`, or a project's name in `~/.config/heavy-job/first`: its jobs go first |
| Old temp files that fill the disk (Linux) | Claude Code's go a week after their last use | Leave it out of the profile |

<details>
<summary><b>What they can't see</b></summary>

- The check for private words reads each new commit's message, paths and added lines, not images or a pull
  request's text.
- A repo with a `core.hooksPath` of its own (husky sets one) skips the hooks.
- A call to `/usr/bin/docker` skips the script. It also reads Compose files that ask for `privileged`.

</details>

## What's inside

| Folder | What it holds | Put in place by |
|---|---|---|
| `RULES.md` | The rules every agent gets, whatever its provider | `install.sh` |
| `skills/` | The three skills above | `install.sh` |
| `guardrails/` | Git hooks, a stop to privileged containers and to printed secrets, a queue for heavy jobs, a memory cap for the agents and a cleanup of their temp files | `guardrails/install` |
| `claude/` | What only Claude Code has: its attribution setting, and the plugins a profile asks for | `install.sh`, `claude/install` |
| `t3/` | T3 Code, which runs any of them: settings, a theme and a split right panel | `t3/install`, `t3/split-panel/install` |
| `lib.sh` | What the installers share | each of them |
| `profiles/` | What only one kind of machine adds; `example` is the one to copy | all of them |
| `extras/`, `demo/` | Skills a profile can link to, and the tour's storyboard | |

It works the same with any of the four assistants:

| | Claude Code | Codex | OpenCode | Antigravity |
|---|---|---|---|---|
| Rules and skills | yes | yes | yes | yes |
| Git hooks and the other guardrails | yes | yes | yes | yes |
| The stop to printed secrets | yes | once trusted: run `codex`, `/hooks` | yes | yes |
| Settings and plugins of its own | `claude/` | none needed | none needed | none needed |

Another assistant gets the skills too if it reads `~/.agents/skills`; for the rules, point it to
`build/AGENTS.md`.

## More

<details>
<summary><b>Make it yours: profiles and a private repo</b></summary>

A profile is a folder with any of these; only `AGENTS.md` is required:

| File | What it is |
|---|---|
| `AGENTS.md` | Rules added after the shared ones |
| `skills/` | Skills only for these machines |
| `rules/` | Claude Code rules, such as which model does what |
| `guardrails` | The optional ones, one a line: `commit-msg`, `pre-commit`, `temp-files`, `heavy-job` |
| `public-repos` | The repos whose pushes are checked for private terms, one a line: `owner/name ~/.config/my-terms`, then any words it may say though a term is in them |
| `claude-plugins`, `claude-settings.json` | Claude Code's plugins, and settings merged over the machine's |
| `t3-settings.json`, `t3-client-settings.json` | T3 Code's providers, MCP servers and preferences |

Keep what is personal in a private repo, cloned as `private/` in this one: git ignores it, the scripts
look for `private/profiles/NAME` first, and `private/RULES.md` goes to all your machines. It's how I
use it.

</details>

<details>
<summary><b>Bring T3 Code's settings back into the repo</b></summary>

T3 Code rewrites its settings while it runs, so they are copies: `t3/sync PROFILE` brings this
machine's back into the repo, to review with `git diff`. It only refreshes the settings already in
`t3/`, so MCP tokens and per-project settings never get in; it lists what it leaves out.

</details>

<details>
<summary><b>With my homeserver</b></summary>

A machine with the shared folder of my [homeserver](https://github.com/sergio-rs/homeserver),
`~/.local/share/homeserver/agents`, gets the rules, the shared skills and Claude Code's settings copied
into it, and Syncthing carries them to the others. There `./homeserver agents connect` links them, and
`install.sh` links only the profile's own skills. Without that folder nothing changes for you.

</details>

<details>
<summary><b>Undo it</b></summary>

Delete the links the scripts named, and for the hooks
`git config --global --unset core.hooksPath` and `~/.config/git/hooks`. For docker's, `~/.local/bin/docker`.

</details>

## License

[MIT](LICENSE). What isn't mine is in [THIRD-PARTY.md](THIRD-PARTY.md).
