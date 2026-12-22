#!/usr/bin/env bash
# Claude Code PreToolUse hook for Bash and PowerShell.
# Keeps the main session from running `openspec archive` itself (only a real invocation; mentions in echo, heredocs or commit messages pass): archiving goes through the closeout-clerk
# subagent, which this hook recognizes by its agent_type. Blocks the command with exit 2 and a message Claude can act on.
# Allowed on purpose:
#   - the closeout-clerk subagent, or
#   - env HARNESS_ALLOW_ARCHIVE=1. Every use is appended to .git/harness-direct-edits.log.
# A guard against habit, not a security boundary: a session can still run the CLI another way.
INPUT=$(cat)
. "$(dirname "$0")/../../scripts/py.sh"

PYCODE=$(cat <<'PY'
import json, os, re, sys, time
from pathlib import Path

try:
    data = json.loads(os.environ["HOOK_INPUT"])
except Exception:
    sys.exit(0)
cmd = (data.get("tool_input", {}) or {}).get("command", "") or ""
import shlex

WRAPPERS = {"sudo", "env", "command", "time", "nohup", "exec", "npx", "bunx", "pnpx"}
SHELLS = {"sh", "bash", "zsh", "dash"}

def strip_heredocs(text):
    pat = re.compile(r"(<<-?\s*(['\"]?)(\w+)\2[^\n]*\n)(.*?)(\n[ \t]*\3[ \t]*(?:\n|$))", re.S)
    return pat.sub(lambda m: m.group(1) + m.group(5), text)

def is_archive_call(text, depth=0):
    # True only when `openspec ... archive` is actually invoked: at command position, not when the words
    # appear inside quotes, a heredoc, a commit message or an echo.
    try:
        lex = shlex.shlex(strip_heredocs(text), posix=True, punctuation_chars=True)
        lex.whitespace_split = True
        toks = list(lex)
    except ValueError:
        return bool(re.search(r"(^|[;&|(\s])openspec\s+(?:--?\S+\s+)*archive\b", text))  # unparseable: stay strict
    ops = {";", "&&", "||", "|", "&", "(", ")", "|&", ";;"}
    i, n = 0, len(toks)
    at_start = True
    while i < n:
        t = toks[i]
        if t in ops or set(t) <= set(";&|()<>"):
            at_start = True
            i += 1
            continue
        if not at_start:
            i += 1
            continue
        # command position: skip env assignments and wrappers
        j = i
        while j < n and (re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", toks[j]) or toks[j].rsplit("/", 1)[-1] in WRAPPERS or toks[j] in ("exec", "exec")):
            j += 1
        if j < n and toks[j].rsplit("/", 1)[-1] in ("pnpm", "npm", "yarn"):
            k = j + 1
            if k < n and toks[k] in ("exec", "dlx", "x"):
                j = k + 1
        if j < n:
            prog = toks[j].rsplit("/", 1)[-1]
            args = []
            k = j + 1
            while k < n and not (toks[k] in ops or set(toks[k]) <= set(";&|()<>")):
                args.append(toks[k]); k += 1
            if prog in ("openspec", "openspec.cmd") and "archive" in args[:4]:
                return True
            if prog in SHELLS and depth < 2:
                for a, b in zip(args, args[1:]):
                    if a.startswith("-") and "c" in a and is_archive_call(b, depth + 1):
                        return True
            if prog == "eval" and depth < 2 and args and is_archive_call(" ".join(args), depth + 1):
                return True
            i = k
        else:
            i = j
        at_start = False
    return False

if data.get("tool_name") == "PowerShell":
    # `bash` in PowerShell is usually WSL: other tools, other paths. Harness scripts belong in the Bash tool.
    if re.search(r"(?:^|[\s;&|(\"'])(?:bash|sh)(?:\.exe)?[\"']?\s[^;|&]*\bscripts[\\/][\w-]+\.sh", cmd, re.I):
        sys.stderr.write("Blocked: run harness scripts with the Bash tool. In PowerShell, `bash` is usually WSL, not Git Bash. "
                         "If there is no Bash tool, use `scripts\\run <script> [args]`.\n")
        sys.exit(2)
    # PowerShell quoting differs from sh: look for the call at a command position instead of parsing it
    archive = bool(re.search(r"(?:^|[;&|({\n])\s*(?:&\s*)?(?:npx\s+)?[\"']?openspec(?:\.cmd|\.ps1)?[\"']?\s+(?:--?\S+\s+)*archive\b", cmd, re.I))
else:
    archive = is_archive_call(cmd)
if not archive:
    sys.exit(0)

root = Path(os.environ.get("CLAUDE_PROJECT_DIR") or data.get("cwd") or os.getcwd()).resolve()

def log(why):
    gd = root / ".git"
    if gd.is_dir():
        with open(gd / "harness-direct-edits.log", "a") as f:
            f.write(f"{time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())}\t{why}\topenspec archive\n")

if os.environ.get("HARNESS_ALLOW_ARCHIVE") == "1":
    log("archive-env"); sys.exit(0)
if data.get("agent_id") and data.get("agent_type") == "closeout-clerk":
    log("archive-clerk"); sys.exit(0)

sys.stderr.write(
    "Blocked: `openspec archive` in the main session. Archiving goes through the closeout-clerk subagent: "
    "dispatch it with the change name. If it stops on an error, fix that error, then dispatch it again. "
    "For a genuine exception, ask the user before using HARNESS_ALLOW_ARCHIVE=1.\n")
sys.exit(2)
PY
)
HOOK_INPUT="$INPUT" exec $PY -I -c "$PYCODE"
