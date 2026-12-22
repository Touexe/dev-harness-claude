#!/usr/bin/env bash
# scripts/install.sh: fresh install, conflicts, merge of settings, update.
. "$(dirname "$0")/lib.sh"
export HARNESS_SKIP_OPENSPEC=1
inst() { run bash "$HARNESS/scripts/install.sh" "$R" "$@"; }
bare() { git rm -rq --cached . ; rm -rf .claude scripts openspec; }

t "existing product: settings merged, own hooks and config kept, second run is a no-op"
bare
mkdir -p .claude .husky openspec; echo '{"model":"opus","permissions":{"allow":["x"]},"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"mine"}]}]}}' > .claude/settings.json
echo "schema: mine" > openspec/config.yaml; echo "# Mine" > AGENTS.md
inst --dry-run
expect_rc 0
if [ -e scripts ]; then bad "dry run wrote files"; else ok; fi
inst
expect_rc 0
expect_out "kept your model setting 'opus'"
expect_out "kept your git hooks"
expect_file .claude/skills/project-adopt/SKILL.md
expect_file openspec/schemas/intent-driven/schema.yaml
if [ -x scripts/task.sh ] && [ ! -e lefthook.yml ] && [ ! -e scripts/install.sh ]; then ok; else bad "file set wrong"; fi
if grep -q '"mine"' .claude/settings.json && grep -q guard-dispatch .claude/settings.json && grep -q '"allow"' .claude/settings.json; then ok; else bad "settings not merged"; fi
if [ "$(cat openspec/config.yaml AGENTS.md)" = "schema: mine
# Mine" ]; then ok; else bad "own files changed"; fi
cp .claude/settings.json s1
inst
expect_out "0 new, 0 to update, [0-9]+ unchanged, 0 conflicts"
if cmp -s s1 .claude/settings.json; then ok; else bad "hooks added twice"; fi

t "update widens the matcher of a hook it installed earlier"
bare
inst
sed -i 's/"Bash|PowerShell"/"Bash"/' .claude/settings.json
inst
if [ "$(grep -c 'Bash|PowerShell' .claude/settings.json)" = 1 ] && [ "$(grep -c guard-archive .claude/settings.json)" = 1 ]; then ok; else bad "matcher not updated"; fi

t "conflict: nothing written; --new writes beside it"
bare
mkdir scripts; echo mine > scripts/fix.sh
inst
expect_rc 1
expect_out "conflict: scripts/fix.sh"
if [ -e .claude ] || [ -e .harness ]; then bad "wrote despite conflict"; else ok; fi
inst --new
expect_rc 0
if [ "$(cat scripts/fix.sh)" = mine ] && [ -s scripts/fix.sh.new ]; then ok; else bad "conflict file not kept"; fi

t "update: replaces files it installed, stops on ones you changed"
bare
inst
echo old > scripts/gate.sh
sed -i "s/\(\"scripts\/gate.sh\": \"\)[0-9a-f]*/\1$(printf 'old\n' | sha256sum | cut -c1-64)/" .harness/manifest.json
inst
expect_rc 0
expect_out "1 to update"
if cmp -s scripts/gate.sh "$HARNESS/scripts/gate.sh"; then ok; else bad "not updated"; fi
echo "# edit" >> scripts/gate.sh
inst
expect_rc 1
expect_out "conflict: scripts/gate.sh"

done_tests
