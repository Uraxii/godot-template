#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
[[ -f src/project.godot ]] || { echo "error: missing src/project.godot" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

run_godot() {
	local log="$1"
	shift
	mise exec -- godot --headless --path src "$@" 2>&1 | tee "$log"
	if grep -Eq '^(SCRIPT ERROR|ERROR):|Parse Error' "$log"; then
		echo "error: Godot reported an import or script error" >&2
		exit 1
	fi
}

run_godot "$work/import.log" --import
run_godot "$work/gut.log" -s addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit
if ! grep -q "All tests passed" "$work/gut.log"; then
	echo "error: GUT did not report \"All tests passed\"; no tests ran, or the run ended early" >&2
	exit 1
fi
