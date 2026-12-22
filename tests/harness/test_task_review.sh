#!/usr/bin/env bash
# scripts/task.sh: who may review what, and draft reviews. The "worker" is this script.
. "$(dirname "$0")/lib.sh"
C=openspec/changes/c1
begin() { run bash scripts/task.sh begin "$@"; }
end() { run bash scripts/task.sh end "$@"; }
fact() {
  mkdir -p $C/facts
  printf '{"task_id":"%s","summary":"s","detail":"d","evidence":"ok","confidence":"observed","source":"test_output","outcome":"positive"}\n' "$1" > $C/facts/$1.json
}
lastlog() { tail -n 1 .git/harness-dispatch.log | cut -f"$1"; }
is() { if [ "$1" = "$2" ]; then ok; else bad "got '$1', want '$2'"; fi; }

t "adversarial-reviewer reviews Sonnet's task from the task's first base, and is refused for Opus's"
base="$(git rev-parse HEAD)"
begin senior-dev 1.1 $C; echo x >> src/add.js; fact 1.1; end; commit one
begin senior-dev 1.1 $C; echo y >> src/add.js; end; commit two
begin adversarial-reviewer 1.1 $C
expect_rc 0
expect_out "model=claude-opus-5-6"
expect_out "git diff $base HEAD"
end
expect_rc 0
begin principal-dev 1.1 $C
expect_out "model=claude-opus-5-6"
echo z >> src/add.js; end; commit three
begin adversarial-reviewer 1.1 $C
expect_rc 6
expect_out "spec-reviewer"
run bash scripts/task.sh status
expect_out "no open dispatch"

t "the same task id in another change does not count as the author"
cp -r $C openspec/changes/c2; commit c2
begin principal-dev 1.1 $C; fact 1.1; end; commit x
begin adversarial-reviewer 1.1 openspec/changes/c2
expect_rc 0

t "draft review; a reviewer that changed files is flagged"
begin adversarial-reviewer draft $C
expect_out "Review the spec draft in $C/"
echo x > stray.txt
end
expect_rc 5
expect_out "read-only"
rm stray.txt
begin senior-dev draft $C
expect_rc 2

done_tests
