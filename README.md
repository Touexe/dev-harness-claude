# dev-harness-claude: the dev-harness workflow on Claude models only

Spec-driven workflow for new and existing products on any stack, run entirely inside Claude Code.
The main session plans and routes, worker subagents implement, and the reviewer is always the model that did not write
the code. Formatting, linting and the mechanical checks are done by scripts, not by models.

This is a variant of dev-harness, which sends implementation to OpenCode models. Nothing here needs OpenCode.

**New here? Start with [docs/QUICKSTART.md](docs/QUICKSTART.md).** This README is the reference.

## Models

| Role | Runs as | Model | Effort |
|---|---|---|---|
| Plan, specs, design, tasks, routing | main session | Sonnet 5.6 | yours |
| PRD, epic split, architecture decisions | main session, switched by you | Opus 5.6 | yours |
| Implement a task | `senior-dev` | Sonnet 5.6 | medium |
| Boundary tests, high risk only | `senior-qa` | Sonnet 5.6 | medium |
| Contracts, types, tricky wiring, tasks that failed twice | `principal-dev` | Opus 5.6 | high |
| Review spec drafts and Sonnet's diffs | `adversarial-reviewer` | Opus 5.6 | medium |
| Review Opus's diffs, and the whole change | `spec-reviewer` | Sonnet 5.6 | medium |
| Security review before archive | `security-reviewer` | Opus 5.6 | medium |
| Run the gate, search code | `test-runner`, `code-searcher` | Haiku 5.5 | low |
| Archive, epic sync and status | `closeout-clerk` | Haiku 5.5 | medium |

Haiku only runs commands, searches and reports; it never writes code, plans or reviews. Models are pinned by full id
(`claude-sonnet-5-6`, `claude-opus-5-6`, `claude-haiku-5-5`) in `.claude/agents/*.md` and `.claude/settings.json`; change them there. Keep
`adversarial-reviewer` on a different model from `senior-dev`: `task.sh` refuses a same-model review.

## One task, start to finish

    bash scripts/task.sh begin senior-dev 1.2 openspec/changes/<name>   # clean tree? records the dispatch, prints the prompt
    (the main session starts the senior-dev subagent with that prompt)
    bash scripts/task.sh end                                            # format, fact file, scope, log

`end` exits 0 when clean, 1 for `end failed`, 4 fact file missing or invalid, 5 files outside the task's `Files:` line,
7 lint left. `begin` exits 3 on a dirty tree, 6 when the reviewer would be the author's model, 8 when a dispatch is still
open (`task.sh status` shows it, `task.sh abort` drops it). The prompt is short because the agent reads the task, specs and
PRD constraints itself. One dispatch runs at a time.

This repo is laid out exactly like a project root, so you can copy pieces straight into a target repo.

## Layout

    openspec/
      config.yaml                      project default schema stays spec-driven (epic and children pass --schema)
      schemas/intent-driven/           child change schema: proposal -> specs -> design -> adr -> tasks
      schemas/epic-intent-driven/      epic schema: vision -> roadmap -> stories (plan only, no apply)
      specs/  changes/                 empty, ready for use
    .claude/
      skills/openspec-epic-management/ epic skill: propose, next, status, sync, replan
      skills/task-breakdown/           skill: small, self-contained tasks for worker subagents
      skills/project-bootstrap/        skill + templates: interview, then PRD.md (stack split into epics) and project docs
      skills/grill-me/                 settle open questions with the user, write the answers back
      skills/architectural-decision-records/, gherkin-authoring/, systematic-debugging/
                                       third-party skills, see skills/THIRD_PARTY.md
      agents/                          the subagents in the table above, models pinned
      commands/opsx-epic-*.md          /opsx-epic-propose, -next, -status, -sync, -replan
      commands/bootstrap.md            /bootstrap: new product, generate PRD.md and supporting docs
      commands/adopt.md                /adopt: existing product, map it, reconcile it with the PRD, baseline specs
      hooks/guard-dispatch.sh          workers and adversarial-reviewer start only inside an open dispatch (PreToolUse)
      hooks/guard-direct-edit.sh       only the dispatched worker edits code files (PreToolUse)
      hooks/guard-archive.sh           only closeout-clerk archives (PreToolUse)
      hooks/fmt.sh + settings.json     PostToolUse hook: format and safe-fix the edited file
    scripts/
      task.sh                          begin and end one worker dispatch: all checks around a subagent run
      fix.sh                           run the stack's formatters and safe lint fixes on given files
      check-generated.sh               fails if regenerating checked-in generated files changes them (any stack)
      gate.sh                          run the stack's build, typecheck, test and other gate checks; print only failures
      install.sh                       install or update the harness in a project without overwriting your files
      run.cmd                          start any of these scripts from PowerShell or CMD (Git Bash, not WSL)
      py.sh                            shared: finds Python and turns on UTF-8
      stack.sh, stack-detect.py        write .harness/stack.json from what the repo uses (detect), or from starter parts (init)
      check-map.sh                     validate docs/PRODUCT_MAP.md, the table /adopt writes
      facts.sh                         validate, list, review and ack worker fact files
      dispatch-stats.sh                per-model and per-task dispatch stats from the .git log
      check-epics.sh                   validate the epic breakdown in PRD.md (bootstrap's strict gate)
      plan-check.sh                    check tasks.md (and design tier/assumptions) before apply
      scope-check.sh                   check a worker's diff against its task's Files line (run by task.sh end)
    stacks/                            optional starter parts for a repo with no code yet
    lefthook.yml                       pre-commit (fix.sh --check) and pre-push (gate.sh), driven by the stack profile
    AGENTS.claude-section.md           routing rules to append to your AGENTS.md
    docs/                              facts.md (worker fact protocol), fact.example.json, schema snippets (already applied here),
                                       and the epic schema's original README

## OpenSpec changes made for this harness

- `intent-driven` design instruction: read decision skills listed in AGENTS.md, record decisions only,
  record UI visual direction, define the API contract for frontend/backend changes.
- `intent-driven` tasks instruction and `templates/tasks.md`: small self-contained tasks with
  Agent / Spec / Files / Context / Done when / Depends on lines, contract-first ordering,
  UI review tasks, no design decisions inside tasks.
- `epic-intent-driven` stories template and instruction: optional **UI impact** field.
- Epic skill and commands create and check children with `intent-driven` (from the merged bundle).

Checked with OpenSpec CLI 2.4.1: both schemas validate, a throwaway change
shows the new instruction text, and the nested task lines still parse (3 tasks, 1 complete).
Not checked: a full epic run through `/opsx-epic-*`, the ADR step, or archive.

## Adopt an existing product (/adopt)

For a product that already has code, with a PRD, without one, or one that grew past its PRD. `/adopt`:

1. detects the stack and runs the gate; checks that already fail can be recorded as known (`gate.sh --baseline`), so they do not
   block all work, and stay visible;
2. lists every capability with its `path:line` in `docs/PRODUCT_MAP.md` and compares it with the PRD: `match`, `extra`, `differs`, `missing`;
3. asks you about the differences, grouped: one question for all extras, one for all missing items, one per real contradiction;
4. writes a PRD the harness can read: what is built goes into `done` epics, decided work into `planned` ones. Your original is not touched.

It does not write specs for the whole product. `/adopt baseline <capability>` writes one from the code when a change first touches it, so
the cost follows the work, not the size of the repo. `/adopt refresh` repeats the comparison when code was written outside the harness.
`scripts/check-map.sh` checks that evidence exists and that every decision has a fitting epic.

## Bootstrap a new project (/bootstrap)

After installing into a target repo, run `/bootstrap` (optionally with a few lines on the product and stack).
Claude writes only what needs judgement:
`PRD.md` (stack split into epics, plus operating constraints; checked by `scripts/check-epics.sh`), `AGENTS.md`
(+ `CLAUDE.md` symlink) and a `context:` block in `openspec/config.yaml`. It shows you the epic split for approval first.
Everything else is copied as-is: the `api/openapi.yaml` skeleton, the fact protocol
and scripts, and empty stubs for `docs/{ARCHITECTURE,DESIGN,DOMAIN,SECURITY,TESTING}.md`. Stubs are filled when the
first epic that needs them starts. Existing files are never overwritten (a `.new` copy is
written instead), unknowns become `TODO(question)`, and nothing is committed. Then run `/opsx-epic-propose` for E01.

The bootstrap `AGENTS.md` already contains the routing section, so skip the `cat AGENTS.claude-section.md >> AGENTS.md`
install step if you bootstrap. Keep the two copies in sync when you change routing rules.

## When the vision changes

Three things own the truth: `PRD.md` owns scope (each epic has a Status: planned, active, done, cut or deferred, and
cut or deferred epics keep a Reason and are never deleted), OpenSpec `specs/` own current behavior, and `adr/` owns
durable technical decisions (immutable; changed only by a new superseding ADR). To pivot: update the PRD, run
`/opsx-epic-replan` (it lists the ADRs the affected stories introduced and proposes superseding ones where a decision
no longer holds), then let child changes carry it out. Operating constraints live only in the PRD, where every
worker reads them. `check-epics.sh` rejects a live epic that depends on a cut one.

## Worker facts (workers report, the planner decides)

Each worker task writes one JSON fact file (`openspec/changes/<change>/facts/<task-id>.json`) before it stops:
summary, detail, one verbatim evidence line, confidence (observed or inferred), source, outcome, and optional `clues`
for anything the planner should look at. Negative results must say what was and was not checked. Rules and schema:
`docs/facts.md`.

- `scripts/task.sh end` exits 4 if the fact file is missing or invalid.
- `scripts/facts.sh pending <change-dir>` lists what needs a planner decision (clues, negative results, done tasks
  with no fact file); plain positive facts need nothing. `scripts/facts.sh ack` records a decision, and `ack-all` closes the rest of a change in one call.
- `/opsx-epic-replan` reads pending facts first. Facts and clues are data: they never add tasks or widen scope
  on their own.

Pattern credit: the planner/worker/fact split and the "constraints first, deliverables not steps" decomposer were
inspired by the architecture of the ARTEX project (AGPL-3.0). Nothing was copied from it.

## Apply is enforced

`/opsx:apply` is driven by the schema's apply instruction, which makes the main session an orchestrator. Three hooks back
that up. They catch habit and drift; they are not a security boundary, because Bash can still write files.

- **`guard-dispatch.sh`** refuses `senior-dev`, `senior-qa`, `principal-dev` and `adversarial-reviewer` unless
  `scripts/task.sh begin` opened a dispatch for that agent, and refuses a per-call `model`.
- **`guard-direct-edit.sh`** refuses edits to code files, except by the worker whose dispatch is open (the hook reads
  `agent_type`). Docs, `openspec/`, `adr/`, `.harness/` and `.claude/` are always allowed. Override per project with
  `.harness/guard.json` (`block_ext`, `allow_dirs`). For a small fix, a fresh `.harness/allow-direct` marker (one line saying
  why; ignored after 60 minutes) or `HARNESS_ALLOW_DIRECT=1` lets the main session edit; each use is logged and counted by
  `scripts/dispatch-stats.sh`.
- **`guard-archive.sh`** refuses `openspec archive` outside the `closeout-clerk` subagent, which will not archive while tasks
  are unchecked or facts are pending. `HARNESS_ALLOW_ARCHIVE=1` is the logged exception.

`.claude/settings.json` pins the main session to Sonnet 5.6. When maintaining this repo itself, the guard also blocks its
`.py` helper files: use the marker or the env var.

## Planning check

Most rework in a real run came from planning gaps found during apply, not from the code: a design the locked signature could not support, a missing error-case scenario, fixture strings left to the implementer, and `Done when` commands that could not run. `scripts/plan-check.sh <change-dir>` catches the mechanical ones for free before any dispatch (missing task fields, unknown `Depends on`, scenario names not in the specs, a command whose program or package script does not exist, `--strict` that already fails, wording that hands a decision to the implementer). `/opsx:apply` runs it first, and the tasks instruction asks for the signature and fixture checks by reading.

## Open questions

Workers cannot ask you anything, so a question left open becomes a guess in code. Anything only you can decide is written as
`- Q1: <question>. Blocks: <...>` under `## Open Questions` in design.md, or `TODO(question)` in the PRD and docs. The
`grill-me` skill (`/grill-me [change or doc]`) first answers what the repo can answer, then asks you the rest one at a time with
a recommendation, and writes each answer into Decisions, a scenario, the PRD or the domain doc. It runs at the end of the
design step, before an epic whose PRD questions are open, and when a question comes up during apply. `plan-check.sh` errors
while a question is open; you can defer one that blocks nothing. It is not the `grill-me` plugin that quizzes you on a codebase.

## Design tiers, assumptions and scope (from specwright and EGM)

Three checks adapted from the community schemas
[specwright](https://github.com/sh1ny/specwright) (MIT) and
[openspec-schema-egm](https://github.com/lutfi-zain/openspec-schema-egm):

- **Tier.** The design starts with a triage of six triggers checked against the code: new components, state,
  concurrency, boundaries (stored formats, migrations, public interfaces, new dependencies), unbounded volume, risk.
  No trigger means `TIER: LIGHT`: a few lines of design, normally no ADR and no `principal-dev` tasks. Any trigger, `Risk: high`, or a missing line means FULL.
- **Assumptions.** Claims about existing code cite `path:line`. Claude reads only what a decision rests on; anything
  unchecked becomes `A1, A2, ...` in `## Assumptions` with the command that settles it, and a `Verify A<n>:` task
  (read-only, `Files: none`) has a worker check it before the tasks that depend on it. A disproved assumption
  stops those tasks until the design is amended. `plan-check.sh` errors on an assumption with dependents and no
  verify task.
- **Scope.** `task.sh end` runs `scripts/scope-check.sh` after the worker: every changed
  file must be on the task's `Files:` line (backticked paths, `dir/` prefixes or globs), apart from the task's own fact
  file and globs in `.harness/scope.json` `{"allow": [...]}`. Out-of-scope files give exit 5 and are listed; nothing is
  reverted automatically. Editing `tasks.md` or another task's fact file counts as out of scope.
  `dispatch-stats.sh` shows a `scope` column per model.

## Testing the harness

- `bash tests/harness/run.sh`: tests for the scripts, the hooks and the agent files. Each test runs in a throwaway git
  repo and no model is called. The test files run in parallel. Runs in the lefthook pre-push hook of this repo only.
- `bash tests/harness/live-smoke.sh`: six short real sessions in parallel, budget capped. Checks that Claude Code runs the hooks and agents
  as the script tests assume. Run it after changing a hook, an agent file or a model id, or after a Claude Code update.
- `pwsh -File tests\harness\windows.ps1`: the launcher and installer from PowerShell and CMD. Windows only, calls no model.
- `bash tests/harness/e2e-claude.sh`: headless `claude -p` sessions plan, apply, review and archive a small change in a
  throwaway repo. Uses real Sonnet and Opus tokens, with a budget cap per stage.

## Lint fix rounds

If a worker leaves lint errors the harness cannot auto-fix, the commit hook refuses the commit and the clean-tree rule used to refuse the next dispatch, so only a manual marker got you out. Now `scripts/task.sh end` records the run's files in `.git/harness-pending-fix`. A dispatch for the same task id is allowed on that dirty tree as long as every dirty file is on the list (an unrelated change still refuses). Apply sends a lint-only fix round with just the lint output and skips review for it.

## Lean tests and review

Agent-written tests and extra review rounds cost time, and the evidence that more of them improves results is thin (one study
of agents on SWE-bench found that changing how many tests agents write did not significantly change outcomes). So the
harness keeps them proportional to risk:

- **Risk line:** every proposal states `Risk: low | standard | high`. When unsure, standard.
- **Tests:** a `senior-dev` task writes its scenario tests and the implementation together: one test per named scenario plus at
  most two listed edge cases, each able to fail (see "Test budget" in `docs/TESTING.md`). `senior-qa` is only for high risk or
  tests that span components. `Done when` also names 1 to 3 existing tests that must still pass.
- **Review:** per story: `spec-reviewer` reads the whole change before archive. A single task is reviewed only if it
  touches auth, permissions, a data migration, a public API contract or personal data (never on low risk): standard runs
  the reviewer that is not the author's model, high runs both on a Sonnet-written task. Spec drafts get one review round.
  The reviewer labels findings BLOCKER or NOTE, and only blockers trigger a fix round.

Not measured yet: whether this shortens real runs. `scripts/dispatch-stats.sh` shows dispatch counts and average seconds per run.

## Watching the flow

`scripts/task.sh` logs one line per dispatch inside `.git/`. Run `scripts/dispatch-stats.sh` for runs, failures and average
time per agent, and tasks that took 3+ dispatches: after two failed rounds a task should go to `principal-dev`. For token
use, run the `explain-usage` skill after a session.

## OpenSpec CLI setup (once per machine)

    npm install -g @fission-ai/openspec
    openspec init --tools claude     # installs the /openspec-* workflow skills for this machine

Leave `schema: spec-driven` as the default in `openspec/config.yaml`. Create the epic with
`--schema epic-intent-driven` and each child change with `--schema intent-driven`.
The skills the schemas use ship in `.claude/skills/`.

## Install into a target repo

    bash scripts/install.sh ../my-project      # --dry-run shows what would happen
    scripts\run install ..\my-project          # the same from PowerShell or CMD

Works for new and existing repos, and again later to update. It never overwrites a file you wrote or changed: on a conflict it lists the
files and writes nothing, or with `--new` puts the harness version next to yours as `<file>.new`. Hooks are merged into your
`.claude/settings.json`, and an existing model setting, `openspec/config.yaml` and git hook setup are kept. `.harness/manifest.json` records what
it installed. It then adds the OpenSpec commands and detects the stack. Needs Python 3.9+ and `git`; on Windows, Git for Windows, which
brings Git Bash.
Afterwards run `/bootstrap` (new product) or `/adopt` (existing code). For git hooks, `npx lefthook install`.

## Windows

Works from PowerShell, CMD and Git Bash; you do not need WSL. Claude Code finds Git Bash itself for its Bash tool and the hooks. In your own
PowerShell or CMD window, start a harness script with `scripts\run <name> [args]`, for example `scripts\run gate`. Do not use plain
`bash` there: it is usually WSL, which has neither your Windows tools nor your paths. The hook refuses that in Claude's PowerShell tool too.
If Git Bash is in an unusual place, set `CLAUDE_CODE_GIT_BASH_PATH`. Working fully inside WSL is fine as well: then treat it as Linux.

## Any stack (.harness/stack.json)

No script or agent is tied to a language. `.harness/stack.json` lists the formatters and gate checks, each with an optional `dir`, so a
monorepo with several languages and services is one file. `scripts/stack.sh detect --write` fills it from what the repo shows:

- Read from manifests and config: Node (npm, pnpm, yarn, bun), Deno, Python (plain, uv, poetry, pipenv), Go, Rust, Gradle, Maven, .NET, Ruby, PHP,
  Elixir, Dart and Flutter, Swift.
- Anything else through its `Makefile`, `justfile` or `Taskfile.yml` targets (`test`, `check`, `lint`, `build`).
- It proposes a tool only if the repo uses it, never changes entries you have, and names code it has no check for instead of ignoring it.
  Add those by hand: `{"name": "test", "cmd": "busted", "dir": "game"}` under `gate`.

Run it again when the project gains a language or service. Checks run for real on Node, Python, Go and Rust; for the others only the detection
is tested, so run `scripts/gate.sh` once and correct a command that does not fit. `gate.sh` exits 3 when it checked nothing.

For a repo with no code yet, `stacks/` has a few starter parts (`stack.sh list`, `stack.sh init backend-go@services/api frontend-tanstack@web`).
They are examples, not the supported list.
