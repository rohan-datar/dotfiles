---
name: why
description: "Use for 'why does X work this way', 'why we picked Y', design rationale, regressions, postmortems, or data-backed thresholds. Returns a cited read on decisions and tradeoffs. Use how for runtime behavior."
---

# Why

Find out why code or configuration is the way it is, and say how sure you are. The companion `how` skill covers what it does.

The user will act on the answer, often by changing the code. A confident guess does more harm than an honest gap, so keep what the record says separate from what you infer. Read [references/epistemics.md](references/epistemics.md) for the confidence tiers and the wording that goes with each.

If the target is vague, pick the most likely one from the conversation, say which you picked, and continue.

## Where the reasons are

Start with the repository's history: blame, commit messages, PR descriptions and review threads, code comments, tests and decision records. [references/sources/code-archaeology.md](references/sources/code-archaeology.md) has the less obvious searches. For the homelab and its repositories, also check the decision records in `~/Documents/Org/homelab/decisions`.

Look elsewhere, such as an issue tracker, chat or metrics, when the history points there or leaves the question open and the source is available. Stop when the evidence answers the question or the likely sources run out.

Do this yourself by default. Subagents are worth their cost only when separate sources each need a lot of reading. Give each one the question, the files and commits you already found, and the epistemics file, and ask for quotes with exact locations rather than conclusions.

## What to check before answering

- The latest commit is often not the origin. Trace the code back to where the decision was made.
- Code shows what it does, not why. Never cite it as evidence of its own intent.
- If the user's question contains a guess, test it like any other hypothesis.
- If two sources disagree, show both.

## Answer

Lead with the answer and how confident you are. Then give the evidence with citations (PR, commit, document or `file:line`), what you infer from it, and what you could not find and where you looked. Include competing explanations when the evidence fits more than one. Match the length to the question: a one-commit answer needs a few sentences, not every section.

If the user is about to change the code, end with what to preserve, what is safe to change, and what is risky.
