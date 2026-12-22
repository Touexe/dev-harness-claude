#!/usr/bin/env bash
# Format and apply SAFE lint fixes to the given files, using the project's stack profile
# (.harness/stack.json, written by scripts/stack.sh). Prints only what is left over.
# usage: scripts/fix.sh [--check] <file>...
#   default  run each stack entry's "fix" command (writes files)
#   --check  run each entry's "check" command instead (no writes; for pre-commit)
# exit 0 = clean (or nothing to do), exit 1 = problems remain that need a human or another fix round.
#
# Used by: the Claude Code PostToolUse hook, scripts/task.sh end (after each worker run),
# the git pre-commit hook, and anything else that wants the same behavior.
# Unsafe lint fixes are never applied here. Tools not installed are skipped with a note.
set -uo pipefail
. "$(dirname "$0")/py.sh"

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$ROOT" || exit 0

MODE=fix
if [ "${1:-}" = "--check" ]; then MODE=check; shift; fi

PROFILE=".harness/stack.json"
if [ ! -f "$PROFILE" ]; then
  echo "fix.sh: no $PROFILE, skipped (run scripts/stack.sh detect --write)" >&2
  exit 0
fi

exec $PY -I - "$MODE" "$ROOT" "$@" <<'PY'
import fnmatch, json, os, shlex, shutil, subprocess, sys
from pathlib import Path

mode, root, files = sys.argv[1], sys.argv[2], [f for f in sys.argv[3:] if Path(f).is_file()]
prof = json.loads(Path(".harness/stack.json").read_text())
env = dict(os.environ)
base = env.get("PATH", "")

status = 0
for entry in prof.get("fix", []):
    cmd = entry.get(mode)
    if not cmd:
        continue
    d = entry.get("dir", ".")  # commands run in the entry's folder, on the files under it
    local = [os.path.relpath(f, d).replace(os.sep, "/") for f in files]
    local = [f for f in local if not f.startswith("../")]
    env["PATH"] = os.pathsep.join([os.path.join(root, p, *b) for p in dict.fromkeys([d, "."])
                                   for b in ((".venv", "bin"), (".venv", "Scripts"), ("node_modules", ".bin"))] + [base])
    mine = [f for f in local if any(fnmatch.fnmatch(os.path.basename(f), g) or fnmatch.fnmatch(f, g)
                                    for g in entry["glob"])]
    if not mine:
        continue
    first = shlex.split(cmd.split(";")[0].split("&&")[0])[0] if cmd.strip() else ""
    if first and first not in ("test", "[") and not shutil.which(first, path=env["PATH"]):
        print(f"fix.sh: {first} not found, skipped {len(mine)} file(s)", file=sys.stderr)
        continue
    quoted = " ".join(shlex.quote(f) for f in mine)
    r = subprocess.run([shutil.which("bash") or "bash", "-c", cmd.replace("{files}", quoted)], env=env, cwd=d,
                       capture_output=True, text=True, errors="replace")
    if r.returncode != 0:
        status = 1
        out = (r.stdout + r.stderr).strip().splitlines()
        print("\n".join(out[-25:]))
sys.exit(status)
PY
