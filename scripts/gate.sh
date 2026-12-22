#!/usr/bin/env bash
# Run the project's slow checks from its stack profile (.harness/stack.json) and print only failures.
# Used by test-runner, the git pre-push hook, and humans. Costs no model tokens.
# usage: scripts/gate.sh [name-filter]
#        scripts/gate.sh --baseline     record the checks that fail today, for a product adopted with a red gate
# exit 0 = all ran checks passed, 1 = at least one failed, 3 = nothing was checked (which is not a pass).
#
# A check listed in .harness/gate-baseline.json that still fails is shown as KNOWN and does not fail the gate. It hides new
# failures in that check too, so fix those checks early; once one passes, run --baseline again to drop it from the list.
#
# Each gate entry: {"name", "cmd", "dir": folder to run in, "when": [files in that folder that must exist], "optional": true to skip if the tool is missing}.
# Checks that generated files are fresh are ordinary entries using scripts/check-generated.sh.
set -uo pipefail
. "$(dirname "$0")/py.sh"

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$ROOT" || exit 0
PROFILE=".harness/stack.json"
[ -f "$PROFILE" ] || { echo "gate: NOTHING CHECKED, no $PROFILE (run scripts/stack.sh detect --write)"; exit 3; }

exec $PY -I - "$ROOT" "${1:-}" <<'PY'
import json, os, shlex, shutil, subprocess, sys
from pathlib import Path

root, filt = sys.argv[1], sys.argv[2]
prof = json.loads(Path(".harness/stack.json").read_text())
env = dict(os.environ)
env.setdefault("CI", "1")  # test runners must not start in watch mode
path = env.get("PATH", "")
bfile = Path(".harness/gate-baseline.json")
baseline = filt == "--baseline"
filt = "" if baseline else filt
known = set() if baseline or not bfile.is_file() else set(json.loads(bfile.read_text())["known_failing"])

gates = list(prof.get("gate", []))

failed = ran = knowns = 0
failing = []
for g in gates:
    if filt and filt not in g["name"]:
        continue
    d = g.get("dir", ".")
    if not Path(d).is_dir():
        print(f"skip  {g['name']} (no folder {d})")
        continue
    env["PATH"] = os.pathsep.join([os.path.join(root, p, *b) for p in dict.fromkeys([d, "."])
                                   for b in ((".venv", "bin"), (".venv", "Scripts"), ("node_modules", ".bin"))] + [path])
    when = [w for w in g.get("when", []) if w]
    if when and not any((Path(d) / w).exists() for w in when):
        print(f"skip  {g['name']} (none of {', '.join(when)} exist)")
        continue
    tool = shlex.split(g["cmd"])[0]
    if g.get("optional") and not shutil.which(tool, path=env["PATH"]):
        print(f"skip  {g['name']} ({tool} not installed)")
        continue
    ran += 1
    r = subprocess.run([shutil.which("bash") or "bash", "-c", g["cmd"]], env=env, cwd=d, stdin=subprocess.DEVNULL, capture_output=True, text=True, errors="replace")
    if r.returncode == 0:
        print(f"pass  {g['name']}" + (" (was a known failure: run gate.sh --baseline)" if g["name"] in known else ""))
    elif g["name"] in known:
        knowns += 1
        print(f"KNOWN {g['name']}: failed before the harness was adopted, new failures in it are not visible here")
    else:
        failing.append(g["name"])
        failed += 1
        print(f"FAIL  {g['name']}: {g['cmd']}")
        out = (r.stdout + r.stderr).strip().splitlines()
        for line in out[-15:]:
            print("      " + line)
if baseline:
    bfile.write_text(json.dumps({"known_failing": failing}, indent=2) + "\n")
    print(f"gate: wrote {bfile} with {failed} known failing check(s)")
    sys.exit(0)
if not ran:
    print("gate: NOTHING CHECKED (no gate entry applies; run scripts/stack.sh detect)")
    sys.exit(3)
print(f"gate: {ran} ran, {failed} failed" + (f", {knowns} known failing" if knowns else ""))
sys.exit(1 if failed else 0)
PY
