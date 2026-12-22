#!/usr/bin/env bash
# Claude Code PreToolUse hook for Edit|Write|MultiEdit|NotebookEdit.
# Keeps the main session from writing product code itself: planned tasks go to worker subagents through
# scripts/task.sh (see AGENTS.md routing). Blocks writes to code files with exit 2 and a message Claude can act on.
# A worker subagent (senior-dev, senior-qa, principal-dev) may edit code while a dispatch for it is open.
#
# Always allowed: docs, specs, config and harness folders (openspec/, docs/, adr/, .harness/, .claude/),
# non-code files, and files outside the project.
# Allowed on purpose, for small fixes or the project's own maintenance:
#   - env HARNESS_ALLOW_DIRECT=1, or
#   - a fresh marker file .harness/allow-direct (one line: why; delete it afterwards;
#     ignored once it is 60 minutes old). Every use is appended to .git/harness-direct-edits.log.
# Per-project overrides: .harness/guard.json {"block_ext": [...], "allow_dirs": [...]}.
# This is a guard against habit and drift, not a security boundary: Bash can still write files.
INPUT=$(cat)
command -v python3 >/dev/null 2>&1 || exit 0

PYCODE=$(cat <<'PY'
import json, os, subprocess, sys, time
from pathlib import Path

try:
    data = json.loads(os.environ["HOOK_INPUT"])
except Exception:
    sys.exit(0)
ti = data.get("tool_input", {}) or {}
target = ti.get("file_path") or ti.get("notebook_path") or ""
if not target:
    sys.exit(0)

root = Path(os.environ.get("CLAUDE_PROJECT_DIR") or data.get("cwd") or os.getcwd()).resolve()
try:
    rel = Path(target).resolve().relative_to(root)
except ValueError:
    sys.exit(0)  # outside the project

BLOCK_EXT = {".py", ".go", ".ts", ".tsx", ".js", ".jsx", ".mjs", ".cjs", ".rs", ".java", ".kt", ".rb", ".php",
             ".c", ".cc", ".cpp", ".h", ".hpp", ".cs", ".swift", ".sql", ".vue", ".svelte", ".css", ".scss", ".html",
             ".kts", ".scala", ".groovy", ".clj", ".fs", ".vb", ".dart", ".ex", ".exs", ".erl", ".hs", ".ml", ".lua", ".r", ".jl",
             ".zig", ".nim", ".pl", ".m", ".mm", ".sol", ".gd", ".astro", ".sass", ".less", ".erb", ".razor", ".cshtml", ".proto",
             ".graphql", ".tf"}
ALLOW_DIRS = ["openspec", "docs", "adr", ".harness", ".claude"]
cfg = root / ".harness" / "guard.json"
if cfg.is_file():
    try:
        c = json.loads(cfg.read_text())
        BLOCK_EXT = set(c.get("block_ext", BLOCK_EXT))
        ALLOW_DIRS = list(c.get("allow_dirs", ALLOW_DIRS))
    except Exception:
        pass

if rel.suffix.lower() not in BLOCK_EXT or (rel.parts and rel.parts[0] in ALLOW_DIRS):
    sys.exit(0)

r = subprocess.run(["git", "-C", str(root), "rev-parse", "--absolute-git-dir"], capture_output=True, text=True)
gd = Path(r.stdout.strip() if r.returncode == 0 else root / ".git")

agent = data.get("agent_type") or ""
if data.get("agent_id") and agent in ("senior-dev", "senior-qa", "principal-dev"):
    opened = gd / "harness-dispatch-open"
    if opened.is_file() and f"agent={agent}" in opened.read_text().splitlines():
        sys.exit(0)
    sys.stderr.write(f"Blocked: no dispatch is open for {agent}, so its checks would not run. Stop and report this; "
                     "the main session must run scripts/task.sh begin first.\n")
    sys.exit(2)

def log(why):
    if gd.is_dir():
        with open(gd / "harness-direct-edits.log", "a") as f:
            f.write(f"{time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())}\t{why}\t{rel}\n")

if os.environ.get("HARNESS_ALLOW_DIRECT") == "1":
    log("env"); sys.exit(0)
marker = root / ".harness" / "allow-direct"
if marker.is_file() and time.time() - marker.stat().st_mtime < 3600:
    log("marker"); sys.exit(0)

sys.stderr.write(
    f"Blocked: direct edit of {rel}. In this harness the main session does not write product code. "
    "Run `bash scripts/task.sh begin <agent> <task-id> <change-dir>` and start that worker subagent. "
    "For a genuinely small fix, ask the user before writing the marker .harness/allow-direct (one line: why).\n")
sys.exit(2)
PY
)
HOOK_INPUT="$INPUT" exec python3 -I -c "$PYCODE"
