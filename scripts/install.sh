#!/usr/bin/env bash
# Install the harness into a project, new or existing, or update an earlier install. Safe to run again.
# usage: scripts/install.sh <project-dir> [--dry-run] [--new]
#
# It never overwrites a file you wrote or changed. Files it installed are listed with their hash in .harness/manifest.json;
# on an update, unchanged ones are replaced. If a file it needs already exists with other content, it lists the conflicts and
# writes nothing (exit 1). --new installs the rest and puts the harness version next to each conflict as <file>.new.
# Merged, not replaced: .claude/settings.json (hooks added; your model and other settings kept).
# Only created when absent: openspec/config.yaml, and lefthook.yml if you have no other git hook tool.
# Not touched: PRD, AGENTS.md, CLAUDE.md, your code. /bootstrap and /adopt handle the docs.
set -uo pipefail
. "$(dirname "$0")/py.sh"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:-}"
[ -n "$TARGET" ] && [ -d "$TARGET" ] || { sed -n '3p' "$0"; exit 2; }
shift
cd "$TARGET" || exit 2
git rev-parse --git-dir >/dev/null 2>&1 || { echo "install: $TARGET is not a git repository (run git init first)"; exit 2; }
[ -e "$HERE/.claude/settings.json" ] && [ ! "$(pwd -P)" = "$(cd "$HERE" && pwd -P)" ] || { echo "install: give a project folder, not the harness itself"; exit 2; }

$PY -I - "$(cygpath -m "$HERE" 2>/dev/null || echo "$HERE")" "$@" <<'PY' || exit $?
import hashlib, json, os, sys
from pathlib import Path

src, opts = Path(sys.argv[1]), set(sys.argv[2:])
if opts - {"--dry-run", "--new"}:
    print("install: unknown option", *(opts - {"--dry-run", "--new"}))
    sys.exit(2)
dry = "--dry-run" in opts
norm = lambda b: b.replace(b"\r\n", b"\n")
sha = lambda b: hashlib.sha256(norm(b)).hexdigest()

owned = [p for top in (".claude/agents", ".claude/commands", ".claude/hooks", ".claude/skills", "openspec/schemas", "scripts")
         for p in sorted((src / top).rglob("*")) if p.is_file() and "__pycache__" not in p.parts]
owned = [p for p in owned if p.name != "install.sh"] + [src / "docs/facts.md", src / "docs/fact.example.json"]
# opsx/ commands and openspec-* skills belong to the OpenSpec CLI
rels = [p.relative_to(src).as_posix() for p in owned]
rels = [r for r in rels if not r.startswith((".claude/commands/opsx/", ".claude/skills/openspec-")) or "openspec-epic-management" in r]

mfile = Path(".harness/manifest.json")
manifest = json.loads(mfile.read_text()) if mfile.is_file() else {}
new, update, same, conflict = [], [], [], []
for r in rels:
    data, dst = (src / r).read_bytes(), Path(r)
    if not dst.exists():
        new.append(r)
    elif dst.is_file() and sha(dst.read_bytes()) == sha(data):
        same.append(r)
    elif dst.is_file() and sha(dst.read_bytes()) == manifest.get(r):
        update.append(r)
    else:
        conflict.append(r)

print(f"install: {len(new)} new, {len(update)} to update, {len(same)} unchanged, {len(conflict)} conflicts")
for r in conflict:
    print(f"  conflict: {r} exists with your own content")
if conflict and "--new" not in opts:
    print("Nothing written. Rename or remove yours, or run again with --new to get the harness version as <file>.new and merge by hand.")
    sys.exit(1)
if dry:
    print("dry run, nothing written")
    sys.exit(0)

def put(r, dst):
    dst.parent.mkdir(parents=True, exist_ok=True)
    data = norm((src / r).read_bytes())
    dst.write_bytes(data.replace(b"\n", b"\r\n") if r.endswith(".cmd") else data)
    if dst.suffix == ".sh" or r.endswith(".sh"):
        os.chmod(dst, 0o755)

for r in new + update:
    put(r, Path(r))
for r in conflict:
    put(r, Path(r + ".new"))
for r in new + update + same:
    manifest[r] = sha((src / r).read_bytes())
for d in ("openspec/specs", "openspec/changes/archive"):
    Path(d).mkdir(parents=True, exist_ok=True)
    if not any(Path(d).iterdir()):
        (Path(d) / ".gitkeep").touch()

if not Path("openspec/config.yaml").exists():
    put("openspec/config.yaml", Path("openspec/config.yaml"))
hooks = [p for p in ("lefthook.yml", "lefthook.yaml", ".lefthook.yml", ".husky", ".pre-commit-config.yaml") if Path(p).exists()]
if not hooks:
    put("lefthook.yml", Path("lefthook.yml"))
elif hooks != ["lefthook.yml"] or sha(Path("lefthook.yml").read_bytes()) != sha((src / "lefthook.yml").read_bytes()):
    print(f"note: kept your git hooks ({hooks[0]}). To have them check too: scripts/fix.sh --check <staged files>, scripts/gate.sh")

sfile, theirs = Path(".claude/settings.json"), json.loads((src / ".claude/settings.json").read_text())
mine = json.loads(sfile.read_text()) if sfile.exists() else {}
matchers = {h["command"]: g.get("matcher") for gs in theirs["hooks"].values() for g in gs for h in g["hooks"]}
for gs in mine.get("hooks", {}).values():
    for g in gs:
        cmds = [h.get("command") for h in g.get("hooks", [])]
        if len(cmds) == 1 and cmds[0] in matchers:
            g["matcher"] = matchers[cmds[0]]
for event, groups in theirs["hooks"].items():
    have = {h.get("command") for g in mine.setdefault("hooks", {}).setdefault(event, []) for h in g.get("hooks", [])}
    mine["hooks"][event] += [g for g in groups if g["hooks"][0]["command"] not in have]
if mine.setdefault("model", theirs["model"]) != theirs["model"]:
    print(f"note: kept your model setting '{mine['model']}' for the main session (the harness is designed for {theirs['model']})")
sfile.write_text(json.dumps(mine, indent=2) + "\n")
mfile.parent.mkdir(exist_ok=True)
mfile.write_text(json.dumps(dict(sorted(manifest.items())), indent=1) + "\n")
print("installed." + (" Merge the .new files before you use the harness." if conflict else ""))
PY

for a in "$@"; do [ "$a" = --dry-run ] && exit 0; done
if [ ! -d .claude/commands/opsx ]; then
  if [ "${HARNESS_SKIP_OPENSPEC:-0}" != 1 ] && command -v openspec >/dev/null 2>&1; then
    openspec init --tools claude >/dev/null 2>&1 && echo "OpenSpec commands added (/opsx:propose, /opsx:apply, ...)" || echo "note: openspec init failed, run it yourself: openspec init --tools claude"
  else
    echo "next: npm install -g @fission-ai/openspec && openspec init --tools claude"
  fi
fi
[ -f .harness/stack.json ] || bash scripts/stack.sh detect --write
echo "next: commit, start Claude Code here, then /adopt (product already has code) or /bootstrap (new product)"
