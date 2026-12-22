# Quickstart

**Do this first:** open Git Bash in your project folder and go to [Setup](#setup-once-per-project).
Already set up? Go to [Build one feature](#build-one-feature).

You do three things: say what you want, answer questions, say "go". The harness does the rest.

```
 YOU: idea  ->  plan  ->  YOU: answer questions  ->  YOU: go  ->  build + test + review  ->  archive
```

---

## Setup (once per project)

You need `git`, Python 3.9+, `node` and Claude Code. Any language, new or existing project.

> **Windows:** use PowerShell, CMD or Git Bash, all work. In PowerShell and CMD, write `scripts\run install` instead of
> `bash scripts/install.sh`. Do not type `bash` there: it usually opens WSL, a different system.

**1. Install OpenSpec** (once per computer)

```
npm install -g @fission-ai/openspec
```

PowerShell says *running scripts is disabled*? Type `npm.cmd` instead of `npm`.

**2. Install the harness into your project** (run this in the `dev-harness-claude` folder)

| Terminal | Type |
|---|---|
| PowerShell, CMD | `scripts\run install ..\my-project` |
| Git Bash, macOS, Linux | `bash scripts/install.sh ../my-project` |

It never overwrites your files. If it lists conflicts, nothing was written: follow its last line.
It also finds your stack. See a `!` line? Tell Claude in step 4, it will sort it out.

**3. Commit** (in your project)

```
git add -A
git commit -m "Add harness"
```

**4. Start Claude Code in your project and type ONE of these**

| Your project | Type |
|---|---|
| New, no code yet | `/bootstrap An app where small shops track orders.` |
| Has code already (PRD or not) | `/adopt` |

- `/bootstrap` asks a few questions, then writes `PRD.md`.
- `/adopt` lists what your product really does, compares it with your PRD, and asks what to do about the differences.
  If you had a PRD, the new one is `PRD.md.new`. Read it, then type: `use the new PRD, keep the old one as docs/PRD-original.md`.

Then tell Claude: `commit this`.

✅ **Setup done.** You never repeat this for this project.

---

## Build one feature

Example: *shop owners download their orders as CSV.*

### 1 of 4: Say what you want

```
/opsx:propose add-orders-csv --schema intent-driven
Shop owners can download their orders as a CSV file.
Columns: order id, date, customer, total. Only their own orders.
```

You get a folder, `openspec/changes/add-orders-csv/`. No code yet. (This example took about 1.5 minutes on a tiny project.)

**Always type `--schema intent-driven`.** Without it you get a plan the harness cannot run.

### 2 of 4: Answer questions

Claude starts asking right after the plan. One question at a time, each with a recommended answer:

> **1 of 2: what does "download" mean here?** The app has no web layer yet.
> A) A function that returns the CSV text (recommended)  B) A web endpoint with owner login

Type `A` or `B`. Not sure? Ask why, or take the recommended one.

Need a break? Stop. Your answers are already saved. To start or continue the questions:

```
/grill-me add-orders-csv
```

### 3 of 4: Say go

Skim `tasks.md` in the change folder. Looks right? Then:

```
Commit the plan.
```

```
/opsx:apply add-orders-csv
```

You can walk away. For each task it writes tests and code, runs the checks, gets a review from a different model, and commits.
It comes back to you only when it needs a decision.

### 4 of 4: Close it

```
Archive add-orders-csv with the closeout-clerk.
```

✅ **Feature done.** Built, tested, reviewed, and the specs are up to date.

---

## Came back and forgot where you were?

Type this:

```
Where are we? Check openspec list, the open tasks, and scripts/task.sh status. Tell me the one next step.
```

---

## Stuck? Find your message

| You see | Do this |
|---|---|
| `uncommitted changes` | Tell Claude: `commit this` |
| `open question, settle it with the grill-me skill` | `/grill-me <change-name>` |
| `a dispatch is already open` | Tell Claude: `check the open dispatch, then end or abort it` |
| `Blocked: direct edit` | Normal. Claude tried to skip the workers. It corrects itself. |
| `NOTHING CHECKED` | Tell Claude: `run scripts/stack.sh detect --write and add my test command` |
| `KNOWN ...` | A check that was broken before. Fix it when you can, it hides new failures. |
| Same task failed again and again | The plan is wrong, not the code. `/grill-me <change-name>` |

---

## Which path?

| Job | Use |
|---|---|
| Typo, one-line fix | No harness. Tell Claude: `small fix, edit it directly: ...` |
| One feature | The 4 steps above |
| Change something that existed before the harness | The 4 steps. It first writes down how it works today |
| Code was written without the harness | `/adopt refresh` |
| Several features that belong together | An epic, below |

### Epic: three commands, repeat the last one

1. `/opsx-epic-propose E01` plans the epic from `PRD.md`.
2. `/opsx-epic-next start` plans the next story.
3. Do steps 2 to 4 above for that story. Go back to 2.

Lost? `/opsx-epic-status` shows what is done and what is next.

---

## Three rules worth remembering

1. **Commit before go.** The harness refuses to start on uncommitted changes.
2. **One feature at a time.** Finish or stop one before you start the next.
3. **"I don't know" is a fine answer.** The question stays open and nothing gets built on a guess.

Models are already chosen for you. Everything else is in the [README](../README.md).

**Next:** pick the smallest feature you want, and type step 1.
