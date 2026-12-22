#!/usr/bin/env bash
# .claude/hooks and .claude/agents: who may start, edit and archive, and that the models stay as designed.
. "$(dirname "$0")/lib.sh"
C=openspec/changes/c1
start() { hook guard-dispatch "{\"tool_input\":{\"subagent_type\":\"$1\"${2:-}}}"; }
edit() { hook guard-direct-edit "{\"tool_input\":{\"file_path\":\"$1\"}${2:-}}"; }
as() { printf ',"agent_id":"a1","agent_type":"%s"' "$1"; }

t "workers and adversarial-reviewer start only inside their own dispatch"
start senior-dev
expect_rc 2
expect_out "task.sh begin senior-dev"
start code-searcher
expect_rc 0
start spec-reviewer
expect_rc 0
bash scripts/task.sh begin senior-dev 1.1 $C >/dev/null
start senior-dev
expect_rc 0
start adversarial-reviewer
expect_rc 2
expect_out "open dispatch is for senior-dev"
start senior-dev ',"model":"opus"'
expect_rc 2
expect_out "do not pass a model"

t "only the dispatched worker edits code"
edit src/add.js
expect_rc 2
expect_out "task.sh begin"
edit docs/x.py
expect_rc 0
edit README.md
expect_rc 0
edit src/add.js "$(as senior-dev)"
expect_rc 2
expect_out "no dispatch is open"
bash scripts/task.sh begin senior-dev 1.1 $C >/dev/null
edit src/add.js "$(as senior-dev)"
expect_rc 0
edit src/add.js "$(as principal-dev)"
expect_rc 2
edit src/add.js "$(as general-purpose)"
expect_rc 2
edit src/add.js
expect_rc 2
if [ -e .git/harness-direct-edits.log ]; then bad "worker edit logged as a direct edit"; else ok; fi

t "marker lets the main session make a small fix, logged"
mkdir -p .harness; echo why > .harness/allow-direct
edit src/add.js
expect_rc 0
if grep -q marker .git/harness-direct-edits.log; then ok; else bad "marker use not logged"; fi

t "only closeout-clerk archives; the words in a commit message pass"
A='{"tool_input":{"command":"openspec archive c1 --yes"}'
hook guard-archive "$A}"
expect_rc 2
hook guard-archive "$A$(as senior-dev)}"
expect_rc 2
hook guard-archive "$A$(as closeout-clerk)}"
expect_rc 0
if grep -q archive-clerk .git/harness-direct-edits.log; then ok; else bad "archive not logged"; fi
hook guard-archive '{"tool_input":{"command":"git commit -m \"openspec archive c1\""}}'
expect_rc 0

t "every agent pins its model, Haiku only for mechanical roles, and author and reviewer differ"
m() { sed -n 's/^model: //p' ".claude/agents/$1.md"; }
for f in .claude/agents/*.md; do
  a="$(basename "$f" .md)"
  case "$a:$(m "$a")" in
    test-runner:claude-haiku-5-5|code-searcher:claude-haiku-5-5|closeout-clerk:claude-haiku-5-5) ok ;;
    *:claude-sonnet-5-6|*:claude-opus-5-6) ok ;;
    *) bad "$f: model '$(m "$a")' is not allowed for this role" ;;
  esac
done
if [ "$(m senior-dev)" != "$(m adversarial-reviewer)" ] && [ "$(m senior-qa)" != "$(m adversarial-reviewer)" ]; then ok; else bad "adversarial-reviewer shares the Sonnet workers' model"; fi
if [ "$(m principal-dev)" != "$(m spec-reviewer)" ]; then ok; else bad "spec-reviewer shares principal-dev's model"; fi
if grep -q '"model": "claude-sonnet-5-6"' "$HARNESS/.claude/settings.json"; then ok; else bad "settings.json model"; fi

t "every skill an agent preloads or the schema lists is in the repo"
for s in $(sed -n '/^skills:/,/^---/s/^  - //p' .claude/agents/*.md) $(cat "$HARNESS/openspec/schemas/intent-driven/skills.txt"); do
  if [ -f "$HARNESS/.claude/skills/$s/SKILL.md" ]; then ok; else bad "missing skill $s"; fi
done

t "the bootstrap AGENTS.md carries the same routing rules as AGENTS.claude-section.md"
rules() { sed -n '/^## Model routing/,$p' "$1" | grep -v '^Append this section' | cat -s; }
if diff <(rules "$HARNESS/AGENTS.claude-section.md") <(rules "$HARNESS/.claude/skills/project-bootstrap/templates/AGENTS.md") >/dev/null; then ok; else bad "the two copies differ"; fi

done_tests
