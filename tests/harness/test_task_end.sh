#!/usr/bin/env bash
# scripts/task.sh: clean run, log line, fact and scope checks. The "worker" is this script.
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

t "clean run: begin prints model and prompt, end exits 0 and logs 11 columns"
begin senior-dev 1.1 ./$C/
expect_rc 0
expect_out "model=claude-sonnet-5-6"
expect_out "Do task 1.1 of $C/ "
echo x >> src/add.js; fact 1.1
end
expect_rc 0
is "$(tail -n 1 .git/harness-dispatch.log | awk -F'\t' '{print NF}')" 11
is "$(lastlog 10)" "$C"
is "$(lastlog 11)" "$(git rev-parse HEAD)"
run bash scripts/task.sh status
expect_out "no open dispatch"

t "out of scope: exit 5, listed, nothing reverted; tasks.md counts"
begin senior-dev 1.1 $C
echo x > stray.txt; echo >> $C/tasks.md; fact 1.1
end
expect_rc 5
expect_out "OUT OF SCOPE 1.1: stray.txt"
expect_out "OUT OF SCOPE 1.1: $C/tasks.md"
expect_file stray.txt
is "$(lastlog 8)" 1

t "missing and invalid fact file: exit 4"
begin senior-dev 1.1 $C
end
expect_rc 4
expect_out "missing: $C/facts/1.1.json"
begin senior-dev 1.1 $C
mkdir -p $C/facts; echo '{"task_id": "1.1"}' > $C/facts/1.1.json
end
expect_rc 4

done_tests
