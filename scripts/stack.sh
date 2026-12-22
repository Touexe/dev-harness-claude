#!/usr/bin/env bash
# Write the project's stack profile, .harness/stack.json: from what the repo already uses (detect), or for a repo with no
# code yet from the starter parts in stacks/ (init). The scripts (fix.sh, gate.sh) and the agents read that one file.
#
# usage:
#   scripts/stack.sh detect [--write]              propose entries for any stack found in the repo, monorepos included;
#                                                  --write adds the missing ones and never changes existing entries
#   scripts/stack.sh list                          available starter parts
#   scripts/stack.sh init <part>[@dir]... [--force]   e.g. init backend-go@services/api backend-fastapi@services/ml
#   scripts/stack.sh show                          print the active profile in brief
#
# Run from the project root. Parts live in stacks/*.json in the dev-harness-claude clone, found next to this script, in
# $HARNESS_HOME or in ../dev-harness-claude; detect does not need them. See stacks/README.md.
# Edit .harness/stack.json freely: it is the project's own config. Requires python3.
set -uo pipefail
. "$(dirname "$0")/py.sh"

HERE="$(cd "$(dirname "$0")" && pwd)"
CMD="${1:-}"
[ -n "$CMD" ] || { sed -n '2,16p' "$0"; exit 2; }
shift

exec $PY -I - "$HERE" "$CMD" "$@" <<'PY'
import json, shutil, sys
from pathlib import Path

import os
here = Path(sys.argv[1])
# Parts live in the harness clone (not copied into projects). Order: next to this script, $HARNESS_HOME,
# ../dev-harness-claude. Project config goes to ./.harness/stack.json relative to the current directory.
cmd, args = sys.argv[2], sys.argv[3:]
target = Path(".harness/stack.json")

if cmd == "detect":
    import subprocess
    r = subprocess.run([sys.executable, "-X", "utf8", "-I", str(here / "stack-detect.py")], capture_output=True, text=True, errors="replace")
    if r.returncode:
        print(r.stderr, file=sys.stderr)
        sys.exit(2)
    d = json.loads(r.stdout)
    new = d["profile"]
    old = json.loads(target.read_text()) if target.is_file() else {}
    # An entry is known if its name, or its command in the same folder, is already there.
    def fresh(kind, field):
        have = old.get(kind, [])
        return [e for e in new[kind] if not any(e["name"] == h.get("name") or (e[field] == h.get(field) and e.get("dir") == h.get("dir")) for h in have)]
    add = {"fix": fresh("fix", "fix"), "gate": fresh("gate", "cmd")}
    print("found:", ", ".join(new["stack"]) or "no known manifest")
    for kind in ("fix", "gate"):
        for e in add[kind]:
            print(f"  + {kind:4} {e['name']}: {e.get('cmd') or e['fix']}")
    if old and not add["fix"] and not add["gate"]:
        print("  profile is up to date")
    for u in d["uncovered"]:
        print(f"  ! no check known for {u}: add its commands to .harness/stack.json")
    if d["no_test"]:
        print("  ! no test command found: add one to the gate, or workers have nothing to prove their work with")
    for n in new["notes"]:
        print(f"  note: {n}")
    if "--write" in args:
        prof = {"stack": list(dict.fromkeys(old.get("stack", []) + new["stack"])), "fix": old.get("fix", []) + add["fix"],
                "gate": old.get("gate", []) + add["gate"], "commands": {**new["commands"], **old.get("commands", {})},
                "notes": list(dict.fromkeys(old.get("notes", []) + new["notes"]))}
        prof = {**old, **prof}
        target.parent.mkdir(exist_ok=True)
        target.write_text(json.dumps(prof, indent=2) + "\n")
        print(f"wrote {target}. Run scripts/gate.sh once: every command in it must work here.")
    else:
        print("nothing written (use --write)")
    sys.exit(0)

candidates = [here.parent, Path(os.environ.get("HARNESS_HOME", "/nonexistent")), Path("../dev-harness-claude")]
root = next((c for c in candidates if (c / "stacks").is_dir()), None)
if root is None:
    print("stack.sh: cannot find the stacks/ folder; set HARNESS_HOME to your dev-harness-claude clone", file=sys.stderr)
    sys.exit(2)
parts_dir = root / "stacks"


def load_parts():
    out = {}
    for p in sorted(parts_dir.glob("*.json")):
        out[p.stem] = json.loads(p.read_text())
    return out


def merge(parts):
    prof = {"stack": [p["name"] for p in parts], "fix": [], "gate": [], "commands": {}, "notes": []}
    for p in parts:
        d = p.get("dir")
        for kind in ("fix", "gate"):
            for e in p.get(kind, []):
                e = dict(e)
                if d:
                    e["dir"] = d
                    if "name" in e:
                        e["name"] = f"{d}: {e['name']}"
                prof[kind].append(e)
        for k, v in p.get("commands", {}).items():
            prof["commands"][f"{d or p['name']}: {k}" if d or k in prof["commands"] else k] = f"cd {d} && {v}" if d else v
        prof["notes"] += [f"{p['name']}: {n}" for n in p.get("recommended", [])]
    return prof


if cmd == "list":
    for name, p in load_parts().items():
        print(f"{name:20} {p['kind']}")
    sys.exit(0)

if cmd == "show":
    if not target.is_file():
        print("no .harness/stack.json (run: scripts/stack.sh detect --write)")
        sys.exit(1)
    prof = json.loads(target.read_text())
    print("stack:", " + ".join(prof.get("stack", [])) or "(custom)")
    print("fix globs:", ", ".join(g for f in prof.get("fix", []) for g in f["glob"]))
    print("gate:", ", ".join(g["name"] for g in prof.get("gate", [])))
    sys.exit(0)

if cmd == "init":
    force = "--force" in args
    names = [a for a in args if a != "--force"]
    if not names:
        print("init: give at least one part (see: scripts/stack.sh list)", file=sys.stderr)
        sys.exit(2)
    avail = load_parts()
    pairs = [(n.partition("@")[0], n.partition("@")[2].strip("/")) for n in names]
    missing = [n for n, _ in pairs if n not in avail]
    if missing:
        print(f"init: unknown part(s): {', '.join(missing)}. Available: {', '.join(avail)}. Any other stack: create its project files, then run detect --write", file=sys.stderr)
        sys.exit(2)
    parts = [{**avail[n], "dir": d} for n, d in pairs]
    if target.exists() and not force:
        print(f"init: {target} exists; use --force to replace it (it may hold your edits)", file=sys.stderr)
        sys.exit(1)
    target.parent.mkdir(exist_ok=True)
    target.write_text(json.dumps(merge(parts), indent=2) + "\n")
    print(f"wrote {target}")
    for p in parts:
        for f in p.get("files", []):
            dst = Path(p["dir"]) / f["to"]
            if dst.exists():
                print(f"kept existing {dst}")
            else:
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(root / "stacks" / f["from"], dst)
                print(f"copied {dst}")
        for n in p.get("recommended", []):
            print(f"recommended ({p['name']}): {n}")
    sys.exit(0)

print(f"unknown command '{cmd}' (detect|list|init|show)", file=sys.stderr)
sys.exit(2)
PY
