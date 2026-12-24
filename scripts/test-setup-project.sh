#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() {
	echo "FAIL: $*" >&2
	exit 1
}
pass() { echo "ok: $*"; }

expect_error() {
	local message="$1"
	shift
	if "$@" >"$tmp/error.log" 2>&1; then
		fail "expected an error: $*"
	fi
	grep -Fq -- "$message" "$tmp/error.log" || { cat "$tmp/error.log"; fail "$message"; }
}

(cd "$repo" && tar --exclude=./.git --exclude=./.ai --exclude=./src/.godot -cf - .) |
	tar -xf - -C "$tmp"
cd "$tmp"

expect_error "a game name is required on first run" bash scripts/setup-project.sh
expect_error "invalid game name" bash scripts/setup-project.sh '<repo>'
expect_error "Usage:" bash scripts/setup-project.sh --godot 4.5
grep -Fxq 'config/name="<repo>"' src/project.godot || fail "first-run sentinel changed"
pass "missing or invalid first-run arguments are rejected without changing the sentinel"

mise trust
index="$(cksum INDEX.md)"
project_name='Test & "Game" \ Name'
bash scripts/setup-project.sh "$project_name"
grep -Fxq 'config/name="Test & \"Game\" \\ Name"' src/project.godot || fail "project name escaping"
grep -Fxq "# \`${project_name}\`" README.md || fail "README name"
grep -Fq "$project_name" AGENTS.md || fail "AGENTS name"
[[ "$(cksum INDEX.md)" == "$index" ]] || fail "setup rewrote INDEX.md"
pass "first run names the starter project without rewriting INDEX.md"

original="$(cksum src/project.godot README.md AGENTS.md CLAUDE.md INDEX.md)"
bash scripts/setup-project.sh
bash scripts/setup-project.sh "$project_name"
expect_error "use --rename" bash scripts/setup-project.sh "Other Name"
[[ "$(cksum src/project.godot README.md AGENTS.md CLAUDE.md INDEX.md)" == "$original" ]] ||
	fail "repeat run changed the project"
pass "repeat setup preserves all files and requires --rename for a different name"

docs="$(cksum README.md AGENTS.md CLAUDE.md INDEX.md)"
bash scripts/setup-project.sh --rename "Other Name"
grep -Fxq 'config/name="Other Name"' src/project.godot || fail "rename did not set game name"
[[ "$(cksum README.md AGENTS.md CLAUDE.md INDEX.md)" == "$docs" ]] || fail "rename rewrote documentation"
pass "explicit rename changes only the project name"

mv src/project.godot "$tmp/project.godot"
expect_error "missing src/project.godot" bash scripts/setup-project.sh "Other Name"
mv "$tmp/project.godot" src/project.godot
pass "setup does not replace a missing project"

pin="$(mise config get tools.godot | tr -d '"')"
version="$(mise exec -- godot --version)"
[[ "$version" == "${pin%-stable}.stable."* ]] || fail "Godot $version does not match $pin"
pass "mise runs the pinned Godot $version"

if ! bash scripts/run-tests.sh >"$tmp/tests.log" 2>&1; then
	tail -60 "$tmp/tests.log"
	fail "starter project tests"
fi
pass "headless import and starter GUT test pass"

printf 'extends GutTest\n\n\nfunc test_fails() -> void:\n\tassert_eq(1, 2)\n' >src/tests/test_failing.gd
expect_error "[Failed]:" bash scripts/run-tests.sh
pass "a failing test makes run-tests.sh exit non-zero"
printf 'extends GutTest\nfunc test_broken( -> void:\n' >src/tests/test_failing.gd
expect_error "Parse Error" bash scripts/run-tests.sh
pass "a test that does not parse makes run-tests.sh exit non-zero"
rm -f src/tests/test_failing.gd src/tests/test_failing.gd.uid
mv src/tests "$tmp/tests-aside"
mkdir src/tests
expect_error "no tests ran" bash scripts/run-tests.sh
pass "an empty suite makes run-tests.sh exit non-zero"

echo "All setup-project checks passed."
