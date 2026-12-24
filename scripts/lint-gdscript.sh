#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
files=()
while IFS= read -r -d '' file; do
	files+=("$file")
done < <(find src \( -path src/.godot -o -path src/addons/gecs -o -path src/addons/gut \
	-o -path src/script_templates -o -path src/scene_templates -o -path src/resource_templates \) \
	-prune -o -type f -name '*.gd' -print0)

if [[ "${#files[@]}" == 0 ]]; then
	echo "error: no first-party GDScript files found" >&2
	exit 1
fi

gdformat --check "${files[@]}"
gdlint "${files[@]}"
