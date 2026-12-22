#!/usr/bin/env bash
# Claude Code PreToolUse hook for Agent.
# Worker and reviewer subagents run only inside an open dispatch (scripts/task.sh begin), so no run skips the clean-tree,
# fact, scope and lint checks or the log. Their models are pinned in .claude/agents/, so a per-call model is refused too.
# Blocks with exit 2 and a message Claude can act on. Other subagents pass.
INPUT=$(cat)
command -v python3 >/dev/null 2>&1 || exit 0

PYCODE=$(cat <<'PY'
import json, os, subprocess, sys
from pathlib import Path

try:
    data = json.loads(os.environ["HOOK_INPUT"])
except Exception:
    sys.exit(0)
ti = data.get("tool_input", {}) or {}
agent = ti.get("subagent_type") or ""
if agent not in ("senior-dev", "senior-qa", "principal-dev", "adversarial-reviewer"):
    sys.exit(0)

def block(msg):
    sys.stderr.write("Blocked: " + msg + "\n")
    sys.exit(2)

if ti.get("model"):
    block(f"do not pass a model for {agent}; it is pinned in .claude/agents/{agent}.md so author and reviewer stay different.")
root = os.environ.get("CLAUDE_PROJECT_DIR") or data.get("cwd") or os.getcwd()
r = subprocess.run(["git", "-C", root, "rev-parse", "--absolute-git-dir"], capture_output=True, text=True)
if r.returncode != 0:
    sys.exit(0)
f = Path(r.stdout.strip()) / "harness-dispatch-open"
opened = dict(l.split("=", 1) for l in f.read_text().splitlines() if "=" in l) if f.is_file() else {}
if opened.get("agent") != agent:
    now = f"the open dispatch is for {opened['agent']}" if opened else "no dispatch is open"
    block(f"{now}. Run `bash scripts/task.sh begin {agent} <task-id> <change-dir>` first, start {agent} with the prompt "
          "it prints, and run `bash scripts/task.sh end` when the agent has returned.")
PY
)
HOOK_INPUT="$INPUT" exec python3 -I -c "$PYCODE"
