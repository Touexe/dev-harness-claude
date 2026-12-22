#!/usr/bin/env bash
# scripts/task.sh: refusals, failed runs, lint fix rounds. The "worker" is this script.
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

t "end failed: exit 1 and logged, even when other checks fail too"
begin senior-dev 1.1 $C
echo x > stray.txt
end failed
expect_rc 1
expect_out "OUT OF SCOPE"
is "$(lastlog 5)" 1

t "refusals: dirty tree, open dispatch, unknown agent, task, change; end without begin"
end
expect_rc 2
begin nobody 1.1 $C
expect_rc 2
begin senior-dev 9.9 $C
expect_rc 2
begin senior-dev 1.1 openspec/changes/nope
expect_rc 2
begin senior-dev 1.1 $C
begin senior-dev 1.2 $C
expect_rc 8
run bash scripts/task.sh abort
echo dirty >> src/add.js
begin senior-dev 1.1 $C
expect_rc 3

t "lint left: exit 7, then a fix round for the same task only, and only on that run's files"
cat > scripts/fix.sh <<'SH'
#!/usr/bin/env bash
if grep -q LINT src/add.js; then echo "src/add.js: LINT"; exit 1; fi
SH
commit lint
begin senior-dev 1.1 $C
echo LINT >> src/add.js; fact 1.1
end
expect_rc 7
expect_out "src/add.js: LINT"
begin senior-dev 1.2 $C
expect_rc 3
echo x > unrelated.txt
begin senior-dev 1.1 $C
expect_rc 3
rm unrelated.txt
begin senior-dev 1.1 $C
expect_rc 0
expect_out "continuing fix round"
sed -i '/LINT/d' src/add.js
end
expect_rc 0

done_tests
