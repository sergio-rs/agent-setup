---
name: verify
description: Run the current task's relevant tests, linters and type checks with the project's own commands, across every repo the task touches, then report what passed, failed or couldn't be tested and leave the task ready for manual testing. Never deploys. Use when the user asks to verify, check, or test their changes, or invokes /verify.
argument-hint: optional scope, e.g. a path, repo, or "full"
---

# Verify

1. **Scope.** Every repo this task touched: `git status --short`, and the diff against the merge base
   with `origin/HEAD`.
2. **Commands.** Use the project's own, never invented ones: `AGENTS.md` / `CLAUDE.md` first, then its
   scripts and task files, then its CI workflows. If its tests run in containers, use the existing
   compose service and build no new images.
3. **Run, narrowest first:** lint and type check, then the tests covering the change (the whole suite
   if it's cheap or the user said `full`), then the build if the change affects it. Run independent
   repos in parallel, each long command with a timeout.
4. **Report:**

   ```
   VERIFY  <repo>@<branch>
     ✔ typecheck   <cmd>
     ✘ tests       <cmd> — 2 failed: <test names, one-line cause each>
     – e2e         not run: needs <reason>
   ```

   For a failure, say whether this change caused it or the base branch has it too. End with how to
   start the app and a short list of what to try by hand for this change.

Never run anything that deploys, publishes, migrates a shared database or talks to production. A
command that needs secrets, network or a service you don't have is "not run", with the reason.
Don't fix failures unless asked; if asked, fix, then rerun only what failed.
