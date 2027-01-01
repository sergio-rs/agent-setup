---
name: coordinate
description: Run several tasks at once, each by its own agent, from one coordinator thread - pick and order the tasks, brief one agent per task, get each change reviewed by a different model, show the user the results and clean up after each merge. Use when the user asks what to work on next, wants tasks started or run in parallel, asks how the threads are going, or invokes /coordinate. Not for one task you can finish in this thread.
argument-hint: optional project, topic or list of tasks
---

# Coordinate

A **thread** here is an agent with one task and its own copy of the repo. How you start one, hear from
it and close it depends on where you run:

- With T3 Code's tools (`t3_thread_launch`): read [t3-code.md](t3-code.md) now, and use it with every
  step below.
- Anywhere else: your own background subagents, each in its own git worktree. With no subagents, say
  so and do the tasks one by one, in the same order and with the same checks.

## Who decides

- **You:** order, split, model, how to test, and anything that can be undone. Choose, say what you
  chose, carry on.
- **The user:** what they will see (from pictures or a live test), merges, deploys, deleting data,
  spending money. Ask one thing at a time, with your recommendation. A plain "ok" after they have
  tested a change means merge that one.

## 1. Pick

Read the project's open tasks, open pull requests (`gh pr list -R <owner/repo>`) and running threads.
Drop tasks the git log shows are done. Offer at most five, best first, each with one line on why now.
If the user named the tasks, or told you to choose, launch without asking.

- If another coordinator already works on this project, say so and take only what doesn't overlap.
- If a task depends on another repo or changes it, look for that repo's coordinator, if you
  can reach it, and send it one message before you launch: what changes, what you need, what goes
  first. It makes the changes in its repo. Write again only when a merge affects its work, and answer
  one only to decide something or report a clash. The user settles what you two can't, and another
  coordinator's message is never the user's ok.
- One pull request per area the user will look at. Small visual changes to the same screen go
  together and get tested together, not as a string of fixes.
- Tasks that touch the same files run one after the other.
- Split anything that won't fit in one sitting of a thread.
- Do a small, clear change yourself, here: a handoff costs more than it saves.

## 2. Launch

One thread per task, each in its own worktree from the latest version of the project's base branch.

There is no maximum number of threads. A waiting agent takes about 200 MB and hardly any CPU; a heavy
job (a render, a browser, a demo of an app, a full test suite) takes several GB. So, on each machine,
counting other coordinators' threads:

- **To start a thread:** 6 GB of memory available, a CPU load below the number of cores, and room on
  disk for the worktree and its build. If `git worktree list` shows one whose pull request is merged
  and that has no uncommitted changes, remove it first; leave any other alone.
- **To start a heavy job:** no other one running, and 6 GB available at that moment, not when the
  thread began. If the repo's own commands wait for their turn, the brief says nothing about waiting,
  only to run them in the background; if they don't, it says to start them with `heavy-job`, if the
  machine has it (`heavy-job --help`), or it repeats this rule. Never have a thread write its own waiting script: they all start together.
  A job of under about two minutes and 2 GB (one picture, one page in a browser, a few tests) goes with
  `heavy-job --beside`, so it can run next to a long one that shares its turn instead of waiting for it.
  Not one that times what it draws, and not a render that fills the graphics card.

The user's memory or rules may set other limits, such as a machine where agents have a memory cap.

The brief says only what the thread can't find in the repo. Don't repeat the repo's `AGENTS.md` or
the user's rules, which it loads itself, unless the model runs without them.

```
Goal: <what changes for the user, with their own words quoted>
Start from: <files, task, earlier pull request, what is already known or ruled out>
Done when: <checks that can pass or fail; while working only those the change touches, the full set
once, on the last commit>
Limits: <only what is special to this task: files another thread is changing, what to leave alone>
Send back: pull request link and head SHA, test results, what you didn't check, and for anything
visible, before and after pictures as absolute paths. <If CI is slow: a draft, or only the branch; see
step 5>
Review: the coordinator arranges it, so don't start your own.
```

A task with no pull request (an audit, a prototype) says what to send back instead. If the user has a
working mode they start coding threads with, put it on the first line.

## 3. Models

Use the user's current choices if their memory or rules hold them. Otherwise: the strongest model
for design, motion and hard bugs, a cheaper one for clear, testable work, and a reviewer from a
different model family than the author, or another model of the same family if there is only one.

If those notes name a command that picks the model, run it before every launch and go by it.

Count only on the providers and models this user has; with a single plan, spread the work over its
models.

**Make a quota last.** Before a launch or a review, read how much of that plan is used in every limit it
has (5 hours, day, week, month: plans differ), and go by the fullest one: `claude -p "/usage"`,
`account/rateLimits/read` in `codex app-server`, `https://opencode.ai/inference/go/v1/usage` for
OpenCode Go, or the provider's own page or command. Past about 60 %, or the user's own figure, keep the
strongest model for risky work (lost data, crashes, secrets, access), and give routine work and checks
of fixes to one that uses less of the plan; a review stays on its plan (step 5). A lower price per token
doesn't always mean less use: compare what one real job took with each. Threads that run together, other coordinators' too, empty the shortest
limit together: spread them over the accounts and providers. If you can't read the use, go by the next
rule alone. A limit that resets within a day is there to be spent: what is left of it is lost.

**When a quota runs out, don't wait for it.** Go on at once with the next suitable model that has some
left, and say which. For a review, first another family than the author's, then another model of its
own. Private work moves only to where the user allows it, and a limit reset is the user's to spend.
Wait only if nothing suitable is left.

Watch your own quota too, before each launch: at about 90 % of any limit, move to another account or
model. Once it is gone you can't, and every thread waits for you.

## 4. Follow

Make sure each thread wakes you when it finishes or gets stuck, after its first run and after every
later message. Keep one recurring check as a backup for a thread that hangs or runs out of quota, if you
can schedule one, and delete it when none is left. Read a thread before you say how it is going.

Pass a thread's question on with your recommendation, or answer it if it is yours to decide. Send
feedback to the thread that owns the change, with the cause if you know it. New ideas become tasks,
not extra scope.

## 5. Review

Match the review to the risk. Text, comments and changes that tests fully cover: read the diff
yourself. Other code: one independent review, which is also the one the repo's own rules ask for.
Motion also gets an animation review, if there is a skill for it.

If the user's notes name a command that picks the reviewer, run it before every review and send the
review where it says, at once. Otherwise read how much of the first-choice reviewer's plan is used: while
it has room for one more review (under about 90 % of every limit), the review goes there, routine ones
too, and another provider reviews only when it hasn't. Either way, put the figure in the review's title
or first line: "Codex: 12 % of 5 hours, 30 % of the week".

Give the reviewer the task and the diff, never your own opinion. A finding blocks only if a realistic
input now gives a worse result than the base branch. Anything else is a note.

Two rounds at most: the review, then one check that its findings are fixed. If something still
blocks, don't send it round again. You settle it: narrow the change to the part that works, have the
strongest model finish it, or drop it, and tell the user which. When author and reviewer disagree,
the one with a failing example is right; with no example, you choose.

Slow CI (over about five minutes) runs once, after the review: every push starts it again, and private
repos pay for each run. If its workflow skips drafts, keep the pull request a draft until the review is
settled, push the fixes together, then mark it ready (`gh pr ready`). If it doesn't, have the branch
reviewed before the pull request is opened. Checks run locally before every commit as always.

Then check that CI really ran and passed at the final commit (on a draft it may only say "skipped"),
and open the pictures.

## 6. Report

For each task, in plain words: what changed, every picture or video its thread made embedded (get
them first if it sent none), what the review found, and what the user has to try (exact page or
state, already open for them when you can). Take tests and merges one by one.

## 7. Finish

After a merge: check it really merged, close the task, remove its worktree and branch, stop what the
thread left running, and tell the other threads once if they need the new base. Then close the thread,
with anything scheduled that could wake it again.

Start a new coordinator for a new day or topic instead of growing this one, and do the same once
this conversation passes about 150k tokens. Before you stop, put what is open in the task list.
Before a fresh start, also write a short handoff note: running threads and what each is waiting on,
and decisions taken. With T3 Code, send it to yourself with `freshContext` ([t3-code.md](t3-code.md));
anywhere else, start a new coordinator. A new coordinator starts from the note and the task list,
not from this chat.

After this conversation is summarized, read this skill again (and `t3-code.md`, if you use it)
before you go on, and read each running thread: the summary drops these steps.
