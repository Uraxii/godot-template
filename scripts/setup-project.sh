#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

usage() {
	echo 'Usage: scripts/setup-project.sh ["Game Name" | --rename "New Name"]'
}

die() {
	echo "error: $*" >&2
	exit 1
}

name=""
rename=false
case $# in
	0) ;;
	1)
		case "$1" in
			-h|--help) usage; exit 0 ;;
			-*|"") usage >&2; exit 1 ;;
		esac
		name="$1"
		;;
	2)
		[[ "$1" == --rename && -n "$2" ]] || { usage >&2; exit 1; }
		rename=true
		name="$2"
		;;
	*) usage >&2; exit 1 ;;
esac

project=src/project.godot
sentinel='config/name="<repo>"'
[[ -f "$project" ]] || die "missing $project; restore the starter project"
current="$(grep '^config/name=' "$project")" || die "$project has no config/name"
[[ "$name" != '<repo>' && "$name" != *[[:cntrl:]]* ]] || die "invalid game name"
escaped="${name//\\/\\\\}"
escaped="${escaped//\"/\\\"}"
requested="config/name=\"$escaped\""

if [[ "$current" == "$sentinel" && -z "$name" ]]; then
	usage >&2
	die "a game name is required on first run"
fi
if [[ "$current" != "$sentinel" && -n "$name" && "$current" != "$requested" && "$rename" == false ]]; then
	die "the project already has a name; use --rename to change it"
fi

mise install
if [[ -n "$name" && "$current" != "$requested" ]]; then
	contents="$(<"$project")"
	printf '%s\n' "${contents/"$current"/"$requested"}" >"$project"
	if [[ "$current" == "$sentinel" ]]; then
		for path in README.md AGENTS.md; do
			contents="$(<"$path")"
			printf '%s\n' "${contents//<repo>/"$name"}" >"$path"
		done
	fi
fi

echo "Open the project: mise exec -- godot --path src -e"
