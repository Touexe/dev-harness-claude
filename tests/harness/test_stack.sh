#!/usr/bin/env bash
# scripts/stack.sh detect and init, and how gate.sh and fix.sh run the profile.
. "$(dirname "$0")/lib.sh"
P=.harness/stack.json
f() { mkdir -p "$(dirname "$1")"; printf '%b' "${2:-}" > "$1"; }
detect() { run bash scripts/stack.sh detect "$@"; }

t "detects many stacks in one repo, each in its folder"
f web/package.json '{"scripts":{"test":"vitest","type-check":"tsc"},"devDependencies":{"eslint":"9"}}'; f web/pnpm-lock.yaml
f plain/package.json '{"scripts":{"test":"echo \\"Error: no test specified\\" && exit 1"}}'
f ml/pyproject.toml '[dependency-groups]\ndev=["pytest","ruff"]\n'; f ml/uv.lock; f ml/a.py
f dj/requirements.txt 'django\n'; f dj/manage.py
f api/go.mod 'module x\n'; f rs/Cargo.toml '[workspace]\nmembers=["a"]\n'; f rs/a/Cargo.toml '[package]\nedition="2021"\n'
f jv/build.gradle.kts; f jv/gradlew; f jv/sub/build.gradle.kts; f mv/pom.xml
f cs/App.sln; f cs/app/App.csproj; f rb/Gemfile 'gem "rspec"\ngem "rubocop"\n'
f ph/composer.json '{"require-dev":{"phpunit/phpunit":"1","laravel/pint":"1"}}'; f ex/mix.exs
f fl/pubspec.yaml 'dependencies:\n  flutter:\n    sdk: flutter\n'; f sw/Package.swift
detect
expect_rc 0
for want in 'web: test: pnpm run test' 'web: typecheck: pnpm run type-check' 'web: eslint: eslint --fix' 'ml: pytest: uv run pytest -q' 'ml: ruff: uv run ruff format' \
  'dj: django test: python manage.py test' 'api: go test: go test' 'rs: cargo test: cargo test' 'jv: gradle check: ./gradlew check' 'mv: maven verify: mvn -q verify' \
  'cs: dotnet test: dotnet test' 'rb: rspec: bundle exec rspec' 'rb: rubocop: ' 'ph: phpunit: php vendor/bin/phpunit' 'ph: pint: ' 'ex: mix test: mix test' \
  'fl: flutter test: flutter test' 'sw: swift test: swift test'; do expect_out "$want"; done
expect_no 'rs/a:|jv/sub:|cs/app:|plain: test'
expect_out "nothing written"
if [ -e $P ]; then bad "detect wrote without --write"; else ok; fi

t "workspace root script is not repeated per package; unknown code and no test are named; Makefile covers any language"
f package.json '{"workspaces":["p/*"],"scripts":{"test":"turbo test"}}'; f p/a/package.json '{"scripts":{"test":"x","lint":"y"}}'
detect
expect_out '\+ gate test: npm run test'
expect_out 'p/a: lint'
expect_no 'p/a: test'
rm -rf package.json p src; f game/main.lua
detect
expect_out "no check known for lua \(1 files\)"
f Makefile 'VAR := x\ntest: deps\n\techo\nlint:\n\techo\n'
detect
expect_out '\+ gate make test: make test'
expect_out 'make lint'
expect_no "no check known"

t "--write adds what is missing and keeps edited entries"
f api/go.mod 'module x\n'
detect --write
sed -i 's#go test ./...#go test -race ./...#' $P
f rs/Cargo.toml '[package]\nedition="2021"\n'
detect --write
expect_out '\+ gate rs: cargo test'
expect_no '\+ gate api:'
if grep -q 'go test -race' $P; then ok; else bad "edited entry lost"; fi

t "init places several backends with @dir"
HARNESS_HOME="$HARNESS" run bash scripts/stack.sh init backend-go@services/api backend-fastapi@services/ml
expect_rc 0
if grep -q '"dir": "services/api"' $P && grep -q '"dir": "services/ml"' $P; then ok; else bad "dir missing"; fi
HARNESS_HOME="$HARNESS" run bash scripts/stack.sh init backend-cobol --force
expect_rc 2
expect_out "detect --write"

t "gate: dir, nothing checked is exit 3, baseline marks known failures only"
run bash scripts/gate.sh
expect_rc 3
expect_out "NOTHING CHECKED"
f a/ok.txt; f $P '{"fix":[],"gate":[{"name":"a","cmd":"test -f ok.txt","dir":"a"},{"name":"b","cmd":"test -f fixed"},{"name":"c","cmd":"test ! -f broken"},{"name":"gone","cmd":"false","dir":"nope"}]}'
run bash scripts/gate.sh
expect_rc 1
expect_out "pass  a"
expect_out "skip  gone"
run bash scripts/gate.sh --baseline
expect_rc 0
run bash scripts/gate.sh
expect_rc 0
expect_out "KNOWN b"
f broken
run bash scripts/gate.sh
expect_rc 1
expect_out "FAIL  c"
f fixed
run bash scripts/gate.sh
expect_out "pass  b \(was a known failure"
run bash scripts/gate.sh zzz
expect_rc 3

t "fix: runs in the entry's folder on its files only"
f a/x.txt 'x'; f b/x.txt 'x'
f $P '{"fix":[{"glob":["*.txt"],"dir":"a","fix":"echo fixed >> {files}; test -f x.txt","check":"false"}],"gate":[]}'
run bash scripts/fix.sh a/x.txt b/x.txt
expect_rc 0
if grep -q fixed a/x.txt && ! grep -q fixed b/x.txt; then ok; else bad "wrong files fixed"; fi

done_tests
