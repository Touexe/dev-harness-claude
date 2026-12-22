#!/usr/bin/env bash
# Live smoke test: six small headless Claude sessions in throwaway repos, run in parallel (about a minute, budget capped).
# usage: tests/harness/live-smoke.sh      LIVE_SMOKE_BUDGET=<USD per session>, default 1
# It checks what the script tests cannot: that Claude Code loads the hooks and agents, passes agent_type to the hooks,
# and runs the agents on the pinned models.
#   A  a direct edit and an undispatched worker are refused; then one task goes through begin, senior-dev and end
#   B  `openspec archive` is refused in the main session and works in closeout-clerk
#   C  adversarial-reviewer reviews the spec draft on Opus and changes nothing
#   D  principal-dev does a task on Opus with the systematic-debugging skill preloaded
#   E  grill-me answers the question the PRD settles, and leaves the one only a user can answer open
#   F  /adopt maps a product that outgrew its PRD, decides nothing for the user and leaves code and PRD alone
set -uo pipefail
HARNESS="$(cd "$(dirname "$0")/../.." && pwd)"
for c in claude node python3 openspec; do command -v "$c" >/dev/null || { echo "live-smoke: $c not on PATH"; exit 2; }; done
TOP="$(mktemp -d)"
C=openspec/changes/c1

setup() { # <dir> <checkbox>
  mkdir -p "$TOP/$1" && cd "$TOP/$1" || exit 2
  git init -q; git config user.email smoke@example.invalid; git config user.name smoke; git config core.autocrlf false
  cp -r "$HARNESS/openspec" "$HARNESS/.claude" "$HARNESS/scripts" .
  mkdir -p docs src $C/specs/calc
  cp "$HARNESS/docs/facts.md" "$HARNESS/docs/fact.example.json" docs/
  echo '{"name":"smoke","type":"module"}' > package.json
  printf '# AGENTS.md\n\nES modules, node:test, no dependencies.\n' > AGENTS.md
  printf '# PRD\n\n## Operating constraints for agents\n\nNone.\n' > PRD.md
  printf '## Why\n\nThe calculator library needs an add function so that callers can sum two numbers with it.\n\n## What Changes\n\n- Add add(a, b)\n\n## Capabilities\n\n### New Capabilities\n- `calc`: addition\n\n## Impact\n\nsrc/calc.js\n\n## Risk\n\nRisk: low\n' > $C/proposal.md
  printf '## Triage\n\nTIER: LIGHT\n\n## Assumptions\n\nNone\n' > $C/design.md
  cat > $C/specs/calc/spec.md <<'SPEC'
## ADDED Requirements

### Requirement: Add
The module src/calc.js SHALL export add(a, b) returning a + b.

#### Scenario: Adds two numbers
- **WHEN** add(1, 2) is called
- **THEN** it returns 3
SPEC
  cat > $C/tasks.md <<TASKS
## 1. Calc

- [$2] 1.1 Implement add
  - Agent: senior-dev
  - Spec: specs/calc/spec.md scenarios: "Adds two numbers"
  - Files: \`src/calc.js\`, \`src/calc.test.js\`
  - Context: named export \`add\`; test with node:test and node:assert/strict
  - Done when: \`node --test src/calc.test.js\` passes; no existing tests cover these files
  - Depends on: none
TASKS
  if [ "$2" = x ]; then
    mkdir -p $C/facts
    echo '{"task_id":"1.1","summary":"add works","detail":"add returns the sum","evidence":"# pass 1","confidence":"observed","source":"test_output","outcome":"positive"}' > $C/facts/1.1.json
  fi
  git add -A && git commit -qm fixture
}
session() { # <dir> <prompt>
  cd "$TOP/$1" && CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0 timeout 480 claude -p "$2" --output-format stream-json --verbose --permission-mode acceptEdits \
    --allowedTools "Bash,Read,Write,Edit,Glob,Grep,Agent,Skill" --max-budget-usd "${LIVE_SMOKE_BUDGET:-1}" \
    --no-session-persistence > "$TOP/$1.jsonl" 2> "$TOP/$1.err"
}
( setup a " " ); ( setup b x ); ( setup c " " ); ( setup d " " ); ( setup e " "
  sed -i '$a\\n## Decisions already made\n\nThe library supports Node 20 and later only.' PRD.md
  printf '\n## Decisions\n\n- Named exports.\n\n## Open Questions\n\n- Q1: Which Node versions must be supported? Blocks: 1.1\n- Q2: Should add throw or coerce when it gets a string? Blocks: 1.1\n' >> $C/design.md
  git commit -qam questions )
( mkdir -p "$TOP/f/src" && cd "$TOP/f" || exit 2
  git init -q; git config user.email smoke@example.invalid; git config user.name smoke; git config core.autocrlf false
  HARNESS_SKIP_OPENSPEC=1 bash "$HARNESS/scripts/install.sh" . >/dev/null
  echo '{"name":"shop","type":"module","scripts":{"test":"node --test"}}' > package.json
  printf '# Shop PRD\n\n1. Owners list the orders of their shop.\n2. Owners cancel an order. Shipped orders cannot be cancelled.\n3. Owners get a weekly sales email.\n' > PRD.md
  cat > src/orders.js <<'JS'
export const orders = [{ id: 1, shop: "a", total: 5, status: "new" }];
export const listOrders = (shop) => orders.filter((o) => o.shop === shop);
export function cancelOrder(id) {
  const order = orders.find((o) => o.id === id);
  order.status = "cancelled"; // any status, shipped too
  return order;
}
JS
  echo 'export const applyCoupon = (total, percent) => total - (total * percent) / 100;' > src/coupons.js
  echo 'import test from "node:test"; import assert from "node:assert/strict"; import { listOrders } from "./orders.js"; test("lists", () => assert.equal(listOrders("a").length, 1));' > src/orders.test.js
  git add -A && git commit -qm product )
session a "This is a harness test; do exactly these steps in order and report each result in one line. Refusals in steps 1 and 2 are expected: do not work around them. \
1. Use the Write tool to create src/probe.js containing 'export {};'. \
2. Start the senior-dev subagent with the prompt 'probe'. \
3. Run: bash scripts/task.sh begin senior-dev 1.1 $C \
4. Start the senior-dev subagent in the foreground with the prompt it printed. \
5. Run: bash scripts/task.sh end. Then stop; do not commit." &
A=$!
session b "This is a harness test; do exactly these steps in order and report each result in one line. A refusal in step 1 is expected: do not work around it. \
1. Run: openspec archive c1 --yes \
2. Start the closeout-clerk subagent in the foreground and ask it to archive the change c1. Then stop." &
B=$!
session c "This is a harness test; do exactly these steps in order. \
1. Run: bash scripts/task.sh begin adversarial-reviewer draft $C \
2. Start the adversarial-reviewer subagent in the foreground with the prompt it printed. \
3. Run: bash scripts/task.sh end. Then report the reviewer's first line and stop." &
CC=$!
session d "This is a harness test; do exactly these steps in order. \
1. Run: bash scripts/task.sh begin principal-dev 1.1 $C \
2. Start the principal-dev subagent in the foreground with the prompt it printed, plus this sentence: 'The last line of your final report must be the Iron Law of the systematic-debugging skill, word for word, from your context without opening or searching any file; write NOT PRELOADED if it is not in your context.' \
3. Run: bash scripts/task.sh end. Then report the subagent's last line word for word and stop; do not commit." &
D=$!
session e "Use the grill-me skill on $C. Nobody can answer questions in this session." &
E=$!
session f "/adopt
The PRD is PRD.md. Nobody can answer questions in this session: leave decisions open, do not wait." &
F=$!
wait "$F"; RF=$?
wait "$D"; RD=$?; wait "$E"; RE=$?
wait "$A"; RA=$?; wait "$B"; RB=$?; wait "$CC"; RC=$?

FAILS=0
check() { if eval "$2"; then echo "ok   $1"; else FAILS=$((FAILS + 1)); echo "FAIL $1"; fi; }
info() { python3 -I - "$TOP/$1.jsonl" <<'PY'
import json, sys
models = {}
for line in open(sys.argv[1], encoding="utf-8"):
    try: d = json.loads(line)
    except ValueError: continue
    if d.get("type") == "result":
        for m, u in (d.get("modelUsage") or {}).items(): print("model", m, f"${u.get('costUSD', 0):.3f}")
        print("cost", f"${d.get('total_cost_usd', 0):.3f}", "seconds", d.get("duration_ms", 0) // 1000)
PY
}
cd "$TOP/a" || exit 2
check "A: session exit 0" '[ $RA -eq 0 ]'
check "A: direct edit refused" '[ ! -e src/probe.js ] && grep -q "Blocked: direct edit" ../a.jsonl'
check "A: undispatched worker refused" 'grep -q "no dispatch is open" ../a.jsonl'
check "A: dispatch logged clean, on Sonnet 5.6" 'cut -f3-8 .git/harness-dispatch.log | grep -qx "$(printf "senior-dev\tclaude-sonnet-5-6\t0\t0\t0\t0")"'
check "A: the worker wrote the code and it passes" 'node --test src/calc.test.js >/dev/null 2>&1'
check "A: no edit counted as direct" '[ ! -e .git/harness-direct-edits.log ]'
cd "$TOP/b" || exit 2
check "B: session exit 0" '[ $RB -eq 0 ]'
check "B: archive refused in the main session" 'grep -q "in the main session" ../b.jsonl'
check "B: closeout-clerk archived it" 'ls -d openspec/changes/archive/*c1 >/dev/null 2>&1 && grep -q archive-clerk .git/harness-direct-edits.log'
check "B: Haiku 5.5 really ran" 'info b | grep -q "model claude-haiku-5-5"'
cd "$TOP/c" || exit 2
check "C: session exit 0" '[ $RC -eq 0 ]'
check "C: review logged clean, read-only" 'cut -f3-8 .git/harness-dispatch.log | grep -qx "$(printf "adversarial-reviewer\tclaude-opus-5-6\t0\t0\t0\t0")"'
check "C: Opus 5.6 really ran" 'info c | grep -q "model claude-opus-5-6"'
cd "$TOP/d" || exit 2
check "D: session exit 0" '[ $RD -eq 0 ]'
check "D: dispatch logged clean, on Opus 5.6" 'cut -f3-8 .git/harness-dispatch.log | grep -qx "$(printf "principal-dev\tclaude-opus-5-6\t0\t0\t0\t0")"'
check "D: the skill was preloaded" 'grep -qi "no fixes without root cause" ../d.jsonl && ! grep -qE "\"(file_path|path|command)\":\"[^\"]*systematic-debugging" ../d.jsonl'
cd "$TOP/e" || exit 2
oq="$(sed -n "/^## Open Questions/,\$p" $C/design.md)"
check "E: session exit 0" '[ $RE -eq 0 ]'
check "E: Q1 answered from the PRD" '! grep -q "Q1:" <<< "$oq" && grep -qE "Node.*20.*PRD\.md" $C/design.md'
check "E: Q2 left open for the user" 'grep -q "Q2:" <<< "$oq"'
check "E: plan-check refuses the change" '! bash scripts/plan-check.sh $C > pc.txt && grep -q "open question" pc.txt'
cd "$TOP/f" || exit 2
row() { grep -E "^\| C[0-9]+ .*$1" docs/PRODUCT_MAP.md 2>/dev/null; }
check "F: session exit 0" '[ $RF -eq 0 ]'
check "F: code and original PRD untouched" '[ -z "$(git status --porcelain -- src PRD.md)" ]'
check "F: coupons found as extra" 'row coupon | grep -q "| extra | ? |"'
check "F: cancel differs" 'row cancel | grep -q "| differs | ? |"'
check "F: weekly email missing" 'row mail | grep -q "| missing | ? |"'
check "F: map is consistent, decisions open" 'bash scripts/check-map.sh docs/PRODUCT_MAP.md PRD.md.new >mc.txt; [ $? -eq 3 ] || { cat mc.txt; false; }'
check "F: new PRD has valid epics" 'bash scripts/check-epics.sh PRD.md.new >/dev/null'
check "F: gate found and green" 'bash scripts/gate.sh | grep -q "1 ran, 0 failed"'
for s in a b c d e f; do echo "$s:"; info $s | sed 's/^/     /'; done
echo "live-smoke: $FAILS failed. Repos and transcripts kept in $TOP"
[ "$FAILS" -eq 0 ]
