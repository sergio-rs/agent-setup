# Working in this repo

What's here becomes every agent's rules, skills and settings on every machine, so a mistake spreads.
`README.md` says what each folder holds and which script installs it.

- Test with `./test.sh`: it runs every script on a copy, in temporary homes. A script that changes
  gets a check there. With a `private/`, run its `test.sh` too.
- Change the files here, never their installed copies. After the merge, run `./install.sh PROFILE`;
  the other installers only when their own folder changed.
- This repo is public. Nothing that says who the owner is, where they work, what machines, accounts or
  addresses they have: that goes in `private/`, a repo of its own. Never a key or token in either; read
  a `t3/sync` diff before committing it.
- The scripts run on Linux and on macOS's bash 3.2: no GNU-only flags.
- Rules and skills are read in every thread: add a line only if an agent got it wrong without it.
