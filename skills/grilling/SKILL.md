---
name: grilling
description: Grill the user relentlessly about a plan, decision, or idea. Use when the user wants to stress-test their thinking, or uses any 'grill' trigger phrases.
---

<!-- Adapted from mattpocock/skills@5beb35b (skills/productivity/grilling), MIT, Copyright (c) Matt Pocock: rounds are asked as question cards. -->

Interview the user until you both understand the plan the same way. Treat it as a **design tree**:
each decision opens the decisions that hang off it.

Work in **rounds**. Each round asks the **frontier**: the decisions whose prerequisites are settled.
A question that depends on another still open waits for a later round. After each round, work out the
new frontier and ask again.

**Look before you ask.** Facts are your job, decisions are the user's. Check how the thing works today
and whether the problem a question assumes is real; send a sub-agent for a slow lookup and meanwhile
ask what doesn't depend on it. A number in an option is one you measured, or is marked an estimate.

**Ask with your question tool** (`AskUserQuestion`, `question`, `request_user_input`: the name depends on
the assistant), not in your reply. Fit what follows to the fields it has:

- Up to 4 questions a round, the ones that reshape most of the tree first.
- One decision each, with a `header` of at most 12 characters and 2 to 4 concrete options whose
  `description` says what choosing it implies. Your recommendation goes first, marked
  ` (Recommended)`. Don't add "Other": the user can always type an answer.
- `multiSelect: true` only when several options can hold together.
- Context the user needs goes in a short line before the call.

A typed answer counts like a picked one: settle what it settles, and add the branches it opens.

With no question tool, ask the round in your reply: numbered, each with your recommended answer,
worded so "yes" accepts it.

Finish when the frontier is empty and nothing is silently assumed. Sum up the tree in a few lines and
ask one last card: is this the shared understanding? Don't act on the plan until the user confirms.
