#!/usr/bin/env bash
# scripts/dispatch-stats.sh: counts per agent, and rework per change and task.
. "$(dirname "$0")/lib.sh"

row() { printf '2026-01-01T00:00:00Z\t%s\t%s\tm\t0\t0\t0\t%s\t%s\t%s\tabc\n' "$1" "$2" "$3" "$4" "$5"; }

t "counts, average time, and scope failures are not clean"
LOGF="$(mktemp)"
{ row 1.1 senior-dev 0 10 c1; row 1.2 senior-dev 1 20 c1; row 1.3 senior-dev 0 30 c1; } > "$LOGF"
run bash scripts/dispatch-stats.sh "$LOGF"
expect_rc 0
expect_out "senior-dev +m +3 +2 +0 +0 +0 +1 +20"
expect_out "dispatches: 3"
expect_out "no agent needed 3"

t "rework is counted per change: the same task id in another change is another task"
LOGF="$(mktemp)"
{ row 1.1 senior-dev 0 1 c1; row 1.1 senior-dev 0 1 c1; row 1.1 senior-dev 0 1 c2; } > "$LOGF"
run bash scripts/dispatch-stats.sh "$LOGF"
expect_out "no agent needed 3"
row 1.1 senior-dev 0 1 c1 >> "$LOGF"
run bash scripts/dispatch-stats.sh "$LOGF"
expect_out "task c1 1.1 senior-dev: 3 runs"

done_tests
