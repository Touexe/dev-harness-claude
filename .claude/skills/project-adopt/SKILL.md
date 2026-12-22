---
name: project-adopt
description: Bring an existing product under the harness, with or without a PRD, also when the code has gone beyond the PRD. Maps what is built, compares it with the PRD, settles the differences with the user, and writes specs for current behavior one capability at a time. Use for /adopt, when a repo already has product code, when PRD and code disagree, or before changing a capability that has no spec.
---

# Adopt an existing product

The code is the evidence for what the product does. The user decides what it should do. Write down the first, ask about the second.

Modes: `/adopt` maps and reconciles. `/adopt refresh` repeats that after the product moved on. `/adopt baseline <capability>`
writes the spec for one capability.

## Rules

- Never change product code, never commit, never overwrite a doc. The original PRD stays as it is.
- Every claim about the product has a path you or a subagent read. No path: it is `TODO(question)`, not a fact.
- Current behavior is not proof of intent. If it looks like a bug, ask; do not write it down as a requirement.
- Never invent why something was built. An unknown reason is "unknown".
- Do not document everything. The map lists every capability in one line; a spec is written only when a change touches it.

## Map and reconcile

### 1. Stack

Run `bash scripts/stack.sh detect --write`. For each `!` line, look in CI config, README, Makefile and scripts for the command the
team really uses and add it to `.harness/stack.json` (format: `{"name", "cmd", "dir"}` under `gate`, `{"name", "glob", "fix", "check", "dir"}`
under `fix`). Ask only if nothing shows it. If CI runs other commands than the detected ones, CI wins.

Run `bash scripts/gate.sh`. If a check fails because of setup (missing tool, database), fix the profile or tell the user what is
missing. If it fails because the code is broken today, show the user, and with their consent run `bash scripts/gate.sh --baseline`.

### 2. Find the capabilities

A capability is something a user or another system can do with the product ("export-orders"), not a layer or a folder.

List the areas first: apps, services and packages, or top-level modules in a single app. Then find capabilities from the entry points:
routes, pages, commands, jobs, event handlers, public exports. For a small repo read them yourself. Otherwise start one `code-searcher`
per area, at most 6 at once, and ask for: entry point, what it lets someone do, `path:line`, and test files. Check two or three
of their claims yourself. If there are more than about 40 capabilities, merge the fine-grained ones.

### 3. Compare with the PRD

Find the PRD in whatever form it exists: `PRD*.md`, `docs/`, README, or a file or link the user names. None is fine: every row is then
`extra`. Write `docs/PRODUCT_MAP.md` from `templates/PRODUCT_MAP.md`, one row per capability:

| PRD column | Meaning |
|---|---|
| `match` | built as the PRD says |
| `extra` | built, the PRD does not mention it |
| `differs` | built, but not the way the PRD says |
| `missing` | in the PRD, not built |

Put `?` in Decision, except `keep` for `match`. Under "Differences", write one line for each `differs` row: what the PRD says, what the code does.

### 4. Settle the differences

Use the `grill-me` skill's way of asking, with these limits, so a big product does not mean a hundred questions:

1. `extra`: one question for all of them. Show the list, recommend keeping them all, and ask which are unwanted or experiments.
2. `differs`: one question each. The PRD is right (`change`) or the code is right (`keep`)?
3. `missing`: one question for all of them. Still wanted (`build`) or dropped (`drop`)?

Write each decision into the map at once. No answer: leave `?`. Work on a decided capability can start while others are open.

### 5. Write the PRD the harness reads

Use `../project-bootstrap/templates/PRD.md`. If `PRD.md` exists and is not in that format, write `PRD.md.new`, and tell the user the
two moves: `git mv PRD.md docs/PRD-original.md`, then `mv PRD.md.new PRD.md`. If it is in that format, propose the edits as a list
and apply them after the user agrees. Link the original at the top.

- Take goals, users and constraints from the original PRD and the user. Unknown: `TODO(question)`.
- Existing epics keep their ids. In a new PRD, E01 is Foundation with Status `done`.
- Group kept capabilities into a few epics with Status `done`. They need no candidate stories.
- `change`, `remove` and `build` rows go into `planned` epics after them, `drop` into none (or a `cut` epic with a Reason).
- Put the epic id in the map.

Run `bash scripts/check-epics.sh <the PRD you wrote>` and `bash scripts/check-map.sh docs/PRODUCT_MAP.md <the PRD you wrote>`, and fix what they
report. `check-map` exit 3 means only that decisions are still open.

### 6. Agent docs

- No `AGENTS.md`: write it from `../project-bootstrap/templates/AGENTS.md`, with commands from `.harness/stack.json` and conventions the code
  shows. Existing `AGENTS.md`: append the template from `## Model routing` to its end, if that heading is not there yet.
- `CLAUDE.md`: if it exists, add the line `@AGENTS.md`; if not, create it with only that line. If its rules contradict the routing
  section, list the contradictions for the user.
- `docs/ARCHITECTURE.md`, if absent: fill modules, data flow and "Key decisions already made" from the code. A decision whose reason nobody
  gave says "reason unknown". Do not write ADRs for old decisions; the first change that touches one does that.
- Copy the other `docs/` stubs that are absent, unfilled.
- `openspec/config.yaml`: add a short `context:` that points to `PRD.md` and `docs/PRODUCT_MAP.md`, if it has none.

### 7. Report

At most 15 lines: number of capabilities per PRD state, open decisions, gate result with the known failures, the top 3 surprises,
and the next command: `/grill-me docs/PRODUCT_MAP.md` if decisions are open, else `/opsx:propose <change> --schema intent-driven` or
`/opsx-epic-propose` for the first planned epic.

## Refresh

Compare the map with the code again, starting from `git log` since the map's date. Update evidence paths, add new capabilities, and set
`?` only on rows whose state changed. Keep earlier decisions. Then do steps 4, 5 and 7 for the changed rows.

## Baseline one capability

Do this before the first change that modifies a built capability without a spec.

1. Read its code and tests from the map's evidence. Large: use `code-searcher`.
2. Write `openspec/specs/<capability>/spec.md` from `templates/spec.md`: what it does today, as requirements with scenarios. Cover the
   main path, errors, permissions and empty input. Leave out internals. Under each requirement cite the evidence `path:line` in a comment.
3. A scenario with no test is allowed, marked `untested` in that comment. The first task that touches it adds the test.
4. Behavior that looks wrong is not a requirement: ask the user whether it is intended. If it is a bug, leave it out and note it under
   "Known bugs" in the map.
5. Run `openspec validate <capability> --type spec --strict` and fix what it reports. Set Spec to `baselined` in the map and run `scripts/check-map.sh`.
