# Stack parts

Optional. For a repo that already has code or scaffolding, use `scripts/stack.sh detect --write`: it works for any stack and needs no parts.
Parts give a repo with no code yet a starting profile:

    ../dev-harness-claude/scripts/stack.sh list
    ../dev-harness-claude/scripts/stack.sh init backend-go@services/api backend-fastapi@services/ml frontend-tanstack@web

Run it from the project root. `@dir` places a part in a folder; use as many as you have. The result, `.harness/stack.json`, is the project's
own file: edit it freely. `fix.sh`, `gate.sh`, the git hooks and the `test-runner` agent read it.

## Starter parts (recommendations, not rules)

| Part | Kind | Tools |
|---|---|---|
| `backend-go` | backend | goimports, gofmt, go build/vet/test; optional generated-code check for oapi-codegen |
| `backend-fastapi` | backend | ruff, mypy (optional), pytest; optional generated-code check for the exported OpenAPI file |
| `frontend-tanstack` | frontend | biome, tsc, npm test |

Each part may carry a `recommended` list. `stack.sh init` prints it and copies it into the profile's `notes`.
Take the advice or delete it.

## Keeping generated files fresh (optional)

If your project checks in generated files (API stubs, client types, an exported spec, protobuf or GraphQL output, an
ORM client), add a gate entry that fails when they are stale:

    {"name": "generated code", "cmd": "scripts/check-generated.sh \"<command that regenerates everything>\""}

`check-generated.sh` runs the command and fails if the working tree changed. It works with any stack.

## Adding a stack

Copy the closest part to `stacks/<name>.json` and change it. Fields:

| Field | Meaning |
|---|---|
| `name`, `kind` | `kind` is `backend` or `frontend`, shown by `list` |
| `fix[]` | `{glob: [...], fix: "cmd {files}", check: "cmd {files}"}`; `fix` may write, `check` must not. Safe fixes only. |
| `gate[]` | `{name, cmd, when: [files, any of which must exist], optional: true to skip if the tool is missing}` |
| `commands` | human-facing build, test and run commands, copied into `AGENTS.md` |
| `files[]` | `{from, to}` helper files copied into the project if absent (sources live in `stacks/files/`) |
| `recommended[]` | advice printed by `init` and kept in the profile's `notes`; never enforced |

Keep commands non-interactive and quiet on success. Only commands you have run yourself belong in a part.
