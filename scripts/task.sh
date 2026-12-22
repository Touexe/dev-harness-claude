#!/usr/bin/env bash
# Open and close one worker dispatch. The worker itself is a Claude Code subagent (.claude/agents/<agent>.md);
# this script does the checks around it and costs no model tokens.
#
# usage:
#   scripts/task.sh begin <agent> <task-id> <change-dir>   check, record the dispatch, print the prompt to give the agent
#   scripts/task.sh end [failed]                           after the agent returned: fix, check facts and scope, log
#   scripts/task.sh status | abort                         show or drop the open dispatch (abort leaves the files alone)
#
# <agent>: senior-dev, senior-qa, principal-dev (workers) or adversarial-reviewer. Use task id `draft` to have the
# reviewer attack the spec draft instead of a task's diff.
# The hooks refuse to start these agents, or to let a worker edit code, unless a matching dispatch is open.
#
# Exit codes: 1 = `end failed` (the worker gave up), 2 = usage, 3 = dirty tree, 4 = fact file missing or invalid,
# 5 = files changed outside the task's Files line (nothing is reverted: the planner decides),
# 6 = the reviewer would be the same model as the author, 7 = lint problems left, 8 = a dispatch is already open.
# When several apply, `end` prints all of them and exits with the first of 1, 4, 5, 7.
set -uo pipefail

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "exit=2 not a git repository"; exit 2; }
cd "$ROOT" || exit 2
GITDIR="$(git rev-parse --absolute-git-dir)"
OPEN="$GITDIR/harness-dispatch-open"
PENDING="$GITDIR/harness-pending-fix"
LOG="$GITDIR/harness-dispatch.log"
TAB=$'\t'

usage() { sed -n '5,9p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
model_of() { sed -n 's/^model:[[:space:]]*\([^[:space:]]*\).*/\1/p' ".claude/agents/$1.md" 2>/dev/null | head -n 1; }
get() { sed -n "s/^$1=//p" "$OPEN" | head -n 1; }
dirty_files() { { git diff --name-only HEAD; git ls-files -o --exclude-standard; } 2>/dev/null | sort -u; }

begin() {
  [ "$#" -eq 3 ] || usage
  local agent="$1" task="$2" change="${3%/}" model
  change="${change#./}"
  case "$agent" in senior-dev|senior-qa|principal-dev|adversarial-reviewer) ;; *) echo "exit=2 unknown agent: $agent"; exit 2 ;; esac
  [ -d "$change" ] || { echo "exit=2 no such change folder: $change"; exit 2; }
  if [ "$task" = draft ]; then
    [ "$agent" = adversarial-reviewer ] || { echo "exit=2 task id 'draft' is only for adversarial-reviewer"; exit 2; }
  elif ! awk -v id="$task" '/^- \[[ xX]\] / { t = $0; sub(/^- \[[ xX]\] +/, "", t); split(t, a, /[ \t]/); if (a[1] == id) f = 1 } END { exit !f }' "$change/tasks.md" 2>/dev/null; then
    echo "exit=2 task $task not found in $change/tasks.md"; exit 2
  fi
  model="$(model_of "$agent")"
  [ -n "$model" ] || { echo "exit=2 .claude/agents/$agent.md is missing or has no model line"; exit 2; }
  if [ -f "$OPEN" ]; then
    echo "exit=8 refused: a dispatch is already open ($(get agent) on task $(get task)). Run scripts/task.sh end, or abort if that agent never ran."
    exit 8
  fi

  # Reviewer and author must be different models. The author is the last worker that ran this task.
  local author="" base=""
  if [ "$agent" = adversarial-reviewer ] && [ "$task" != draft ] && [ -f "$LOG" ]; then
    author="$(awk -F'\t' -v t="$task" -v c="$change" '$2 == t && $10 == c && $3 != "adversarial-reviewer" { m = $4 } END { print m }' "$LOG")"
    base="$(awk -F'\t' -v t="$task" -v c="$change" '$2 == t && $10 == c && $3 != "adversarial-reviewer" { print $11; exit }' "$LOG")"
    if [ "$author" = "$model" ]; then
      echo "exit=6 refused: $model wrote task $task, so adversarial-reviewer (same model) may not review it. Use the spec-reviewer subagent; it needs no begin/end."
      exit 6
    fi
  fi

  # A clean tree makes every changed file the worker's, and a bad run easy to undo. Exception: a fix round for the
  # same task after a run that left lint problems, while the tree holds only that run's files.
  if [ -n "$(git status --porcelain)" ]; then
    if [ -f "$PENDING" ] && [ "$(head -n 1 "$PENDING")" = "$task$TAB$change" ] \
       && [ -z "$(dirty_files | grep -vxFf <(tail -n +2 "$PENDING") || true)" ]; then
      echo "continuing fix round for task $task (tree holds only the previous run's files)"
    else
      echo "exit=3 refused: uncommitted changes. Commit first."
      exit 3
    fi
  fi

  printf 'agent=%s\ntask=%s\nchange=%s\nmodel=%s\nstart=%s\nbase=%s\n' \
    "$agent" "$task" "$change" "$model" "$(date +%s)" "$(git rev-parse HEAD 2>/dev/null)" > "$OPEN"
  echo "open: agent=$agent model=$model task=$task"
  echo "--- start the $agent subagent with this prompt (add the lint output or the BLOCKERs for a fix round) ---"
  if [ "$task" = draft ]; then
    echo "Review the spec draft in $change/."
  elif [ "$agent" = adversarial-reviewer ]; then
    echo "Review the diff of task $task in $change/: git diff ${base:-HEAD~1} HEAD"
  else
    echo "Do task $task of $change/ (its text is in $change/tasks.md). Fact file: $change/facts/$task.json"
  fi
}

end() {
  [ -f "$OPEN" ] || { echo "exit=2 no open dispatch"; exit 2; }
  local agent task change model base elapsed code=0 fix=0 facts=0 scope=0 changed out_fix="" out_facts="" out_scope="" fact
  case "${1:-}" in '') ;; failed) code=1 ;; *) usage ;; esac
  agent="$(get agent)"; task="$(get task)"; change="$(get change)"; model="$(get model)"; base="$(get base)"
  elapsed=$(( $(date +%s) - $(get start) ))

  if [ "$agent" != adversarial-reviewer ]; then
    changed="$(git ls-files -m -o --exclude-standard)"
    if [ -n "$changed" ]; then
      out_fix="$(printf '%s\n' "$changed" | xargs -d '\n' bash scripts/fix.sh 2>&1)" || fix=1
    fi
    fact="$change/facts/$task.json"
    if [ -f "$fact" ]; then
      out_facts="$(bash scripts/facts.sh validate "$fact" 2>&1)" || facts=1
    else
      facts=1; out_facts="missing: $fact"
    fi
    out_scope="$(bash scripts/scope-check.sh "$change" "$task" 2>&1)" || scope=1
    if [ "$fix" -ne 0 ]; then { printf '%s\t%s\n' "$task" "$change"; dirty_files; } > "$PENDING"; else rm -f "$PENDING"; fi
  elif [ -n "$(git status --porcelain)" ]; then
    scope=1; out_scope="the reviewer is read-only but the tree is dirty: $(git status --short | head -n 10)"
  fi

  # Inside .git, so it never dirties the tree. Read by scripts/dispatch-stats.sh and by the author check above.
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$task" "$agent" "$model" \
    "$code" "$fix" "$facts" "$scope" "$elapsed" "$change" "$base" >> "$LOG"
  rm -f "$OPEN"

  local rc=0
  if [ "$code" -ne 0 ]; then rc=1; elif [ "$facts" -ne 0 ]; then rc=4; elif [ "$scope" -ne 0 ]; then rc=5; elif [ "$fix" -ne 0 ]; then rc=7; fi
  echo "exit=$rc agent=$agent model=$model task=$task elapsed=${elapsed}s"
  [ "$facts" -eq 0 ] || { echo "--- fact file ---"; printf '%s\n' "$out_facts" | tail -n 15; }
  [ "$scope" -eq 0 ] || { echo "--- files changed outside the task's Files line ---"; printf '%s\n' "$out_scope" | tail -n 20; }
  [ "$fix" -eq 0 ] || { echo "--- lint problems remaining: do not commit; begin the same task again as a fix round (the dirty tree is allowed) ---"; printf '%s\n' "$out_fix" | tail -n 25; }
  echo "--- changed files ---"
  git status --short | head -n 30
  exit "$rc"
}

case "${1:-}" in
  begin)  shift; begin "$@" ;;
  end)    shift; end "$@" ;;
  status) if [ -f "$OPEN" ]; then cat "$OPEN"; else echo "no open dispatch"; fi ;;
  abort)  rm -f "$OPEN"; echo "open dispatch dropped; files left as they are" ;;
  *)      usage ;;
esac
