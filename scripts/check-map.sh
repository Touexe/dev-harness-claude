#!/usr/bin/env bash
# Validate docs/PRODUCT_MAP.md, the table /adopt writes: what is built, compared with the PRD. Costs no model tokens.
# usage: scripts/check-map.sh [map] [PRD]     default PRD: PRD.md.new while it exists, else PRD.md
# exit 0 = consistent and every difference decided, 1 = problems, 2 = usage, 3 = consistent but decisions are open
#
# Rules: unique ids and kebab-case capabilities; evidence paths exist; PRD is match|extra|differs|missing; Decision fits it
# (match: keep; extra: keep, change, remove; differs: keep, change; missing: build, drop; ? = open); a decided row names an epic
# in the PRD whose status fits (keep = done, change/remove/build = not done yet); Spec is none or baselined, and a baselined
# capability has openspec/specs/<capability>/spec.md.
set -uo pipefail
. "$(dirname "$0")/py.sh"
MAP="${1:-docs/PRODUCT_MAP.md}"; PRD="${2:-}"
if [ -z "$PRD" ]; then
  PRD=PRD.md
  [ -f PRD.md.new ] && { PRD=PRD.md.new; echo "note: checking against PRD.md.new, which you have not accepted yet (move it to PRD.md)"; }
fi
[ -f "$MAP" ] || { echo "check-map: $MAP not found (run /adopt)" >&2; exit 2; }

exec $PY -I - "$MAP" "$PRD" <<'PY'
import re, sys
from pathlib import Path

rows, errs, opened = [], [], []
for line in Path(sys.argv[1]).read_text(encoding="utf-8").splitlines():
    if re.match(r"^\|\s*C\d+\s*\|", line):
        rows.append([c.strip() for c in re.split(r"(?<!\\)\|", line)[1:-1]])
prd = Path(sys.argv[2]).read_text(encoding="utf-8") if Path(sys.argv[2]).is_file() else ""
epics = {}
for eid, block in re.findall(r"^### (E\d+)\b(.*?)(?=^### |^## |\Z)", prd, re.M | re.S):
    m = re.search(r"^- \*\*Status:\*\*\s*(\w+)", block, re.M)
    epics[eid] = m.group(1).lower() if m else ""

ALLOWED = {"match": {"keep"}, "extra": {"keep", "change", "remove"}, "differs": {"keep", "change"}, "missing": {"build", "drop"}}
ids, caps = set(), set()
if not rows:
    errs.append("no rows (expected `| C01 | capability | ...`)")
for r in rows:
    if len(r) != 9:
        errs.append(f"{r[0]}: {len(r)} columns, expected 9")
        continue
    cid, cap, area, evidence, tests, state, decision, epic, spec = r
    if cid in ids:
        errs.append(f"{cid}: duplicate id")
    if cap in caps:
        errs.append(f"{cid}: duplicate capability {cap}")
    ids.add(cid); caps.add(cap)
    if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", cap):
        errs.append(f"{cid}: capability '{cap}' must be kebab-case (it becomes a spec folder)")
    if state not in ALLOWED:
        errs.append(f"{cid}: PRD must be one of {', '.join(ALLOWED)}")
        continue
    paths = [re.sub(r":\d+(-\d+)?$", "", p) for p in re.findall(r"`([^`]+)`", evidence)]
    if state != "missing" and not paths:
        errs.append(f"{cid}: built, but no evidence path in backticks")
    errs += [f"{cid}: evidence {p} does not exist" for p in paths if not Path(p).exists()]
    if spec not in ("none", "baselined"):
        errs.append(f"{cid}: Spec must be none or baselined")
    elif spec == "baselined" and not Path(f"openspec/specs/{cap}/spec.md").is_file():
        errs.append(f"{cid}: baselined, but openspec/specs/{cap}/spec.md is missing")
    if decision == "?":
        opened.append(f"{cid} {cap} ({state})")
        continue
    if decision not in ALLOWED[state]:
        errs.append(f"{cid}: decision '{decision}' does not fit '{state}' ({', '.join(sorted(ALLOWED[state]))}, or ?)")
    elif decision == "drop":
        if epic in epics and epics[epic] != "cut":
            errs.append(f"{cid}: dropped, but {epic} is {epics[epic]}")
    elif epic not in epics:
        errs.append(f"{cid}: epic '{epic}' is not in the PRD")
    elif decision == "keep" and epics[epic] != "done":
        errs.append(f"{cid}: already built and kept, but {epic} is {epics[epic]}, not done")
    elif decision != "keep" and epics[epic] not in ("planned", "active", "deferred"):
        errs.append(f"{cid}: '{decision}' is work to do, but {epic} is {epics[epic]}")

for e in errs:
    print(f"MAP: {e}")
for o in opened:
    print(f"open: {o}")
print(f"check-map: {len(rows)} capabilities, {len(errs)} problems, {len(opened)} open decisions")
sys.exit(1 if errs else 3 if opened else 0)
PY
