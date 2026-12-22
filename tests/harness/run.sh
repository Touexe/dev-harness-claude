#!/usr/bin/env bash
# Run the harness script tests. No model is called. Each file uses its own throwaway repos, so they run in parallel.
# usage: tests/harness/run.sh [test file...]      exit 0 = all passed
# Live check with real Claude sessions (costs tokens): tests/harness/e2e-claude.sh
set -uo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR/../.." || exit 2

if [ "$#" -eq 0 ]; then set -- "$DIR"/test_*.sh; fi
TMP="$(mktemp -d)"
pids=()
for f in "$@"; do
  bash "$f" > "$TMP/${#pids[@]}" 2>&1 &
  pids+=("$!")
done
status=0
for i in "${!pids[@]}"; do
  wait "${pids[$i]}" || status=1
  cat "$TMP/$i"
done
rm -rf "$TMP"
[ "$status" -eq 0 ] && echo "harness tests: all passed" || echo "harness tests: FAILED"
exit "$status"
