"""Derive a stack profile from what a repo already uses. Called by scripts/stack.sh detect.

A command is only proposed when the repo shows it: a script it defines, a tool it configures or depends on, or the
standard build tool of a manifest it has. Nothing is guessed: code without a known check is listed as uncovered.
"""
import json, os, re, subprocess, sys
from collections import Counter
from pathlib import Path

SKIP = {"node_modules", "vendor", "third_party", "testdata", "fixtures", "examples", "example", "templates", "dist",
        "build", "target", ".venv", "venv", ".git", ".claude", ".harness", ".next", "openspec"}
CODE = {".py": "python", ".go": "go", ".rs": "rust", ".java": "jvm", ".kt": "jvm", ".kts": "jvm", ".scala": "jvm", ".groovy": "jvm",
        ".cs": "dotnet", ".fs": "dotnet", ".vb": "dotnet", ".rb": "ruby", ".php": "php", ".ex": "elixir", ".exs": "elixir",
        ".dart": "dart", ".swift": "swift", ".ts": "node", ".tsx": "node", ".js": "node", ".jsx": "node", ".mjs": "node", ".cjs": "node",
        ".vue": "node", ".svelte": "node", ".astro": "node", ".c": "c", ".cc": "c", ".cpp": "c", ".h": "c", ".hpp": "c", ".zig": "zig",
        ".lua": "lua", ".clj": "clojure", ".hs": "haskell", ".ml": "ocaml", ".erl": "erlang", ".jl": "julia", ".r": "r", ".R": "r",
        ".sol": "solidity", ".gd": "godot", ".nim": "nim", ".pl": "perl", ".tf": "terraform"}
JS = ["*.ts", "*.tsx", "*.js", "*.jsx", "*.mjs", "*.cjs"]


def list_files():
    r = subprocess.run(["git", "ls-files", "-co", "--exclude-standard"], capture_output=True, text=True)
    if r.returncode == 0:
        names = r.stdout.splitlines()
    else:
        names = [p.as_posix() for p in Path(".").rglob("*") if p.is_file()]
    return [n for n in names if not (set(Path(n).parts[:-1]) & SKIP) and Path(n).is_file()]


files = list_files()
dirs = {}
for n in files:
    dirs.setdefault(Path(n).parent.as_posix(), set()).add(Path(n).name)

fix, gate, commands, notes, covered, stack = [], [], {}, [], set(), []


def read(d, name):
    try:
        return (Path(d) / name).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def label(d, name):
    return name if d == "." else f"{d}: {name}"


def add_fix(d, name, globs, fixcmd, check):
    e = {"name": label(d, name), "glob": globs, "fix": fixcmd + " {files}", "check": check + " {files}"}
    if d != ".":
        e["dir"] = d
    fix.append(e)


def add_gate(d, name, cmd, kind=None):
    e = {"name": label(d, name), "cmd": cmd}
    if d != ".":
        e["dir"] = d
    gate.append(e)
    if kind:
        commands.setdefault(label(d, kind), cmd if d == "." else f"cd {d} && {cmd}")


def found(lang, d, what):
    covered.add(lang)
    stack.append(what if d == "." else f"{what} ({d})")


def up(d):
    """The directory and its parents, nearest first."""
    p = Path(d)
    return [d] + [q.as_posix() for q in p.parents if q.as_posix() != d]


def inside(d, roots):
    return any(p in roots for p in up(d)[1:])


order = sorted(dirs, key=lambda d: (0 if d == "." else d.count("/") + 1, d))

# --- JavaScript / TypeScript -----------------------------------------------------------------------------------------
LOCKS = {"bun.lock": "bun", "bun.lockb": "bun", "pnpm-lock.yaml": "pnpm", "yarn.lock": "yarn", "package-lock.json": "npm"}
node_scripts = {}
for d in order:
    if dirs[d] & {"deno.json", "deno.jsonc"}:
        found("node", d, "deno")
        add_fix(d, "deno fmt", JS, "deno fmt --quiet", "deno fmt --check --quiet")
        add_gate(d, "deno lint", "deno lint --quiet")
        add_gate(d, "deno test", "deno test --quiet", "test")
        continue
    if "package.json" not in dirs[d]:
        continue
    try:
        pkg = json.loads(read(d, "package.json"))
    except ValueError:
        notes.append(f"{d}/package.json is not valid JSON, skipped")
        continue
    pm = next((LOCKS[l] for p in up(d) for l in LOCKS if l in dirs.get(p, ())), None)
    pm = pm or (pkg.get("packageManager") or "npm").split("@")[0]
    scripts = pkg.get("scripts") or {}
    deps = {**(pkg.get("dependencies") or {}), **(pkg.get("devDependencies") or {})}
    names = dirs[d]
    # A workspace root that defines a script normally runs it for its packages: do not run it again per package.
    workspace = bool(pkg.get("workspaces")) or "pnpm-workspace.yaml" in names
    above = set().union(*[node_scripts[p] for p in up(d)[1:] if p in node_scripts]) if up(d)[1:] else set()
    kinds = {}
    for kind, aliases in {"typecheck": ["typecheck", "type-check", "check-types", "tsc"], "lint": ["lint"], "test": ["test"], "build": ["build"]}.items():
        s = next((a for a in aliases if a in scripts and "no test specified" not in scripts[a]), None)
        if s:
            kinds[kind] = s
    node_scripts[d] = set(kinds) if workspace else set()
    found("node", d, f"node/{pm}")
    has = lambda tool, *cfg: tool in deps or any(n.startswith(c) for c in cfg for n in names)
    if has("@biomejs/biome", "biome.json"):
        add_fix(d, "biome", JS + ["*.json", "*.jsonc", "*.css"], "biome check --write --no-errors-on-unmatched", "biome check --no-errors-on-unmatched")
    if has("prettier", ".prettierrc", "prettier.config"):
        add_fix(d, "prettier", JS + ["*.json", "*.css", "*.scss", "*.html", "*.vue", "*.svelte", "*.astro"],
                "prettier --write --log-level warn --ignore-unknown", "prettier --check --log-level warn --ignore-unknown")
    if has("eslint", ".eslintrc", "eslint.config"):
        add_fix(d, "eslint", JS + (["*.vue"] if "vue" in deps else []), "eslint --fix", "eslint")
    for kind, s in kinds.items():
        if kind not in above:
            add_gate(d, kind, f"{pm} run {s}", kind)
    if "typecheck" not in kinds and "typecheck" not in above and "typescript" in deps and "tsconfig.json" in names:
        add_gate(d, "typecheck", "tsc --noEmit", "typecheck")
    run = next((s for s in ("dev", "start") if s in scripts), None)
    if run:
        commands.setdefault(label(d, "run"), (f"cd {d} && " if d != "." else "") + f"{pm} run {run}")

# --- Python ----------------------------------------------------------------------------------------------------------
py_roots = set()
PY = {"pyproject.toml", "setup.py", "setup.cfg", "requirements.txt", "Pipfile", "manage.py"}
for d in order:
    if not dirs[d] & PY or inside(d, py_roots):
        continue
    py_roots.add(d)
    names = dirs[d]
    text = "\n".join(read(d, n) for n in names if n in PY - {"manage.py"} or re.match(r"(requirements.*\.txt|tox\.ini|\.pre-commit-config\.yaml)$", n))
    under = [n for n in files if n.endswith(".py") and (d == "." or n.startswith(d + "/"))]
    tests = [n for n in under if re.match(r"(test_.*|.*_test)\.py$", Path(n).name)]
    run = "uv run " if "uv.lock" in names else "poetry run " if "poetry.lock" in names else "pipenv run " if "Pipfile.lock" in names else ""
    uses = lambda tool, *cfg: bool(re.search(rf"\b{re.escape(tool)}\b", text)) or bool(names & set(cfg))
    found("python", d, "python" + (f"/{run.split()[0]}" if run else ""))
    if uses("ruff", "ruff.toml", ".ruff.toml"):
        q = f"{run}ruff"
        fix.append({"name": label(d, "ruff"), "glob": ["*.py"], "fix": f"{q} format --quiet {{files}}; {q} check --fix --quiet {{files}}",
                    "check": f"{q} check --quiet {{files}} && {q} format --check --quiet {{files}}", **({"dir": d} if d != "." else {})})
    else:
        if uses("isort", ".isort.cfg"):
            add_fix(d, "isort", ["*.py"], f"{run}isort --quiet", f"{run}isort --check --quiet")
        if uses("black"):
            add_fix(d, "black", ["*.py"], f"{run}black --quiet", f"{run}black --check --quiet")
        if uses("flake8", ".flake8"):
            add_gate(d, "flake8", f"{run}flake8", "lint")
    if uses("mypy", "mypy.ini", ".mypy.ini"):
        add_gate(d, "mypy", f"{run}mypy .", "typecheck")
    if uses("pyright", "pyrightconfig.json"):
        add_gate(d, "pyright", f"{run}pyright", "typecheck")
    if uses("pytest", "pytest.ini", "conftest.py"):
        add_gate(d, "pytest", f"{run}pytest -q", "test")
    elif "manage.py" in names:
        add_gate(d, "django test", f"{run}python manage.py test", "test")
    elif tests:
        notes.append(f"{d}: {len(tests)} python test file(s) but no test runner is declared; add the test command to the gate")

# --- Single build tool per root --------------------------------------------------------------------------------------
roots = {}


def tops(lang, match):
    for d in order:
        if any(re.fullmatch(match, n) for n in dirs[d]) and not inside(d, roots.setdefault(lang, set())):
            roots[lang].add(d)
            yield d


for d in order:  # every go.mod is its own module
    if "go.mod" in dirs[d]:
        found("go", d, "go")
        add_fix(d, "gofmt", ["*.go"], "gofmt -w", "gofmt -l")
        fix[-1]["check"] = 'test -z "$(gofmt -l {files})"'
        add_gate(d, "go build", "go build ./...", "build")
        add_gate(d, "go vet", "go vet ./...")
        add_gate(d, "go test", "go test ./...", "test")
        if any(n.startswith(".golangci") for n in dirs[d]):
            add_gate(d, "golangci-lint", "golangci-lint run", "lint")
for d in tops("rust", r"Cargo\.toml"):
    found("rust", d, "rust")
    m = re.search(r'^\s*edition\s*=\s*"(\d{4})"', read(d, "Cargo.toml"), re.M)
    ed = f" --edition {m.group(1)}" if m else " --edition 2021"
    add_fix(d, "rustfmt", ["*.rs"], "rustfmt" + ed, "rustfmt --check" + ed)
    add_gate(d, "cargo build", "cargo build --quiet", "build")
    add_gate(d, "cargo test", "cargo test --quiet", "test")
for d in tops("gradle", r"(build|settings)\.gradle(\.kts)?"):
    found("jvm", d, "gradle")
    add_gate(d, "gradle check", ("./gradlew" if "gradlew" in dirs[d] else "gradle") + " check -q", "test")
for d in tops("maven", r"pom\.xml"):
    found("jvm", d, "maven")
    add_gate(d, "maven verify", ("./mvnw" if "mvnw" in dirs[d] else "mvn") + " -q verify", "test")
for d in tops("dotnet", r".*\.(sln|slnx)") or ():
    found("dotnet", d, "dotnet")
    if ".editorconfig" in dirs[d]:
        add_fix(d, "dotnet format", ["*.cs", "*.fs", "*.vb"], "dotnet format --include", "dotnet format --verify-no-changes --include")
    add_gate(d, "dotnet build", "dotnet build -nologo -v q", "build")
    add_gate(d, "dotnet test", "dotnet test -nologo -v q", "test")
for d in tops("dotnet", r".*\.(cs|fs|vb)proj"):
    found("dotnet", d, "dotnet")
    add_gate(d, "dotnet build", "dotnet build -nologo -v q", "build")
    add_gate(d, "dotnet test", "dotnet test -nologo -v q", "test")
for d in tops("ruby", r"Gemfile"):
    found("ruby", d, "ruby")
    text = read(d, "Gemfile") + read(d, "Gemfile.lock")
    if "rubocop" in text:
        add_fix(d, "rubocop", ["*.rb"], "bundle exec rubocop -a --format quiet", "bundle exec rubocop --format quiet")
    if "rspec" in text:
        add_gate(d, "rspec", "bundle exec rspec", "test")
    elif "rails" in text:
        add_gate(d, "rails test", "bundle exec rails test", "test")
    elif "Rakefile" in dirs[d]:
        add_gate(d, "rake test", "bundle exec rake test", "test")
for d in tops("php", r"composer\.json"):
    found("php", d, "php")
    text = read(d, "composer.json")
    try:
        scripts = json.loads(text).get("scripts") or {}
    except ValueError:
        scripts = {}
    if "laravel/pint" in text:
        add_fix(d, "pint", ["*.php"], "php vendor/bin/pint --quiet", "php vendor/bin/pint --test --quiet")
    elif "php-cs-fixer" in text:
        add_fix(d, "php-cs-fixer", ["*.php"], "php vendor/bin/php-cs-fixer fix --quiet", "php vendor/bin/php-cs-fixer fix --dry-run --quiet")
    if "phpstan" in text or "larastan" in text:
        add_gate(d, "phpstan", "php vendor/bin/phpstan analyse --no-progress", "lint")
    if "test" in scripts:
        add_gate(d, "composer test", "composer run test", "test")
    elif "pestphp" in text:
        add_gate(d, "pest", "php vendor/bin/pest", "test")
    elif "phpunit" in text:
        add_gate(d, "phpunit", "php vendor/bin/phpunit", "test")
for d in tops("elixir", r"mix\.exs"):
    found("elixir", d, "elixir")
    add_fix(d, "mix format", ["*.ex", "*.exs"], "mix format", "mix format --check-formatted")
    add_gate(d, "mix compile", "mix compile", "build")
    add_gate(d, "mix test", "mix test", "test")
for d in order:
    if "pubspec.yaml" in dirs[d]:
        tool = "flutter" if re.search(r"^\s+sdk:\s*flutter", read(d, "pubspec.yaml"), re.M) else "dart"
        found("dart", d, tool)
        add_fix(d, "dart format", ["*.dart"], "dart format --output=write", "dart format --output=none --set-exit-if-changed")
        add_gate(d, f"{tool} analyze", f"{tool} analyze", "lint")
        add_gate(d, f"{tool} test", f"{tool} test", "test")
for d in tops("swift", r"Package\.swift"):
    found("swift", d, "swift")
    add_gate(d, "swift build", "swift build", "build")
    add_gate(d, "swift test", "swift test", "test")

# --- Task runners: any language ------------------------------------------------------------------------------------
gated = {e.get("dir", ".") for e in gate}
for d in order:
    for name, tool, pat in (("Makefile", "make", r"^(test|check|lint|build)\s*:(?!=)"), ("justfile", "just", r"^(test|check|lint|build)\b[^:=\n]*:(?!=)"),
                            ("Taskfile.yml", "task", r"^  (test|check|lint|build):")):
        if name not in dirs[d]:
            continue
        targets = list(dict.fromkeys(re.findall(pat, read(d, name), re.M)))
        if not targets:
            continue
        if d in gated or (d == "." and gated):
            notes.append(f"{label(d, name)} also has: {', '.join(targets)}. If the team runs those, use them in the gate instead")
            continue
        stack.append(label(d, tool))
        for x in targets:
            add_gate(d, f"{tool} {x}", f"{tool} {x}", x)

langs = Counter(CODE[Path(n).suffix] for n in files if Path(n).suffix in CODE and Path(n).parts[0] != "scripts")
runner = any(e["cmd"].split()[0] in ("make", "just", "task") for e in gate)
uncovered = [] if runner else [f"{lang} ({n} files)" for lang, n in langs.most_common() if lang not in covered]
no_test = bool(gate) and not any("test" in e["name"] or "check" in e["name"] or "verify" in e["name"] or "pest" in e["name"] or "rspec" in e["name"] for e in gate)

json.dump({"profile": {"stack": stack, "fix": fix, "gate": gate, "commands": commands, "notes": notes},
           "uncovered": uncovered, "no_test": no_test}, sys.stdout)
