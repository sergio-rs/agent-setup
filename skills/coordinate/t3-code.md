# Coordinate in T3 Code

What each step of `SKILL.md` is with T3 Code's tools.

**Other coordinators.** `t3_thread_list` with `allProjects` finds the one of another repo;
`t3_thread_send` writes to it.

**Group.** Before the first launch, put this thread in the project's group (`t3_thread_group`): the one
`t3_thread_list` shows, with its id, name and icon as they are, or a new one named after the repo, not
after this thread. A new one's icon is the one the user's memory gives, or else a Lucide icon that fits
the project, in a color no other group has. Put every thread you launch in it too.

**Launch.** `t3_thread_launch` with a worktree from the project's base branch (`startFromOrigin: true`)
and `notifyOnCompletion`.

**Other machines.** Before every launch, and every review you delegate (`target.environmentId`), look at
`t3_environment_links`. If it lists any, compare their load (`t3_environment_read`) and use the least
busy one that has the project and can run the task's checks; the user's memory or rules may say what
each can run. Start it there with `delegate_task` (`target.environmentId` and `projectId`,
`isolation: "worktree"`), not `t3_thread_launch`: that machine may not be allowed to write to this one,
and a delegated thread wakes you after every round without writing. T3 picks its starting commit, so the
brief says to begin from the latest base branch. Pass its `environmentId` in every call about that
thread, and copy its pictures here before you show them.

**Working mode.** Claude threads on a machine with the pstack plugin start their brief with
`/pstack:poteto-mode`.

**A delegated task without quota.** From T3 Code 0.1.19, one whose limit resets in over five minutes fails
at once, which wakes you with the reset time: give it to the next model then. Before 0.1.19, T3 holds it and
tells nobody: delegate with `mode: "wait"` and `timeoutMs: 20000`, then `t3_thread_read` it once, and if its
run has no `startedAt`, `task_cancel` it and use the next model.

**A thread that stops on its quota.** It can't message you, and T3 snoozes it until the reset. Before
the first launch, start `python3 watch-stopped.py` (in this skill's folder) as a background command with
the longest timeout: it exits within seconds of a launched thread failing, which wakes you, and says
which one. Move that thread at once (next paragraph), even if T3 would resume it within the hour, then
start the watcher again with the time it printed; start it again too when its timeout ends it. If you
can't run it, make the backup check every 15 minutes: `t3_thread_list` with `allProjects` and `statuses:
["failed"]`. A message sent to a thread with no quota fails too, in seconds: check that its run is going
before you tell the user it is.

**A model without quota.** Give the thread another model (`t3_thread_configure`), then `t3_thread_send`
"carry on": it keeps what it has read and done, whatever the provider, and a delegated child still wakes
you. If it had barely begun, a new one with the same brief is as good. Never make the author's thread
the reviewer this way.

**Your own quota.** T3 refuses to change a thread's model while it works, so you can't move yourself.
`delegate_task` a helper on the account you are moving to, "wait with `t3_thread_wait` until the run of
thread <your id> ends, then set its model to <selection> with `t3_thread_configure`", and end your turn.
Its completion wakes you on the new model, with your context.

**Hearing back.** `notifyOnCompletion` wakes you only for a thread's first run. End every later message to
a launched thread on this machine with "When you finish or get stuck, send a message to thread <your
thread id> with `t3_thread_send`": that wakes you. A delegated thread needs no such line: a
`t3_thread_send` to it, once its run is over, returns a `taskId` and wakes you by itself. For one launched
on another machine, `delegate_task` a helper here that calls `t3_thread_wait` on the run until it ends.

**Fresh context.** `t3_thread_send` to this thread with `freshContext: true` starts a new provider
session in it, like `/clear`. Send the handoff note that way when the conversation passes about 150k
tokens, so the thread keeps its place but not its old context. The note is all the new session gets:
open it with "Read the `coordinate` skill and its `t3-code.md` first".

**Finish.** Delete the thread's scheduled tasks, then settle it (`t3_thread_organize`): archiving alone
doesn't settle it.
