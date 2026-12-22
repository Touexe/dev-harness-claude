# Product map

What is built today, compared with the PRD. Written by `/adopt`, checked by `scripts/check-map.sh`. Date: {{YYYY-MM-DD}}. Commit: {{short hash}}.
Compared with: {{path or link of the PRD, or "no PRD"}}.

PRD: `match`, `extra` (built, not in the PRD), `differs`, `missing` (in the PRD, not built).
Decision: `keep`, `change`, `remove`, `build`, `drop`, or `?` while the user has not decided. Spec: `none` or `baselined`.

| ID | Capability | Area | Evidence | Tests | PRD | Decision | Epic | Spec |
|---|---|---|---|---|---|---|---|---|
| C01 | {{kebab-case-name}} | {{app or module}} | `{{path:line}}` | {{`path` or none}} | {{state}} | ? | - | none |

## Differences

- C01: PRD says {{}}. Code does {{}} (`{{path:line}}`).

## Known bugs

- {{what, `path:line`, or None}}
