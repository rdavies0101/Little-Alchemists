#!/usr/bin/env bash
# Checks that every model in assets/ made it into a built XML place file.
# Usage: scripts/check-place-assets.sh <place.rbxlx>
set -euo pipefail

place="${1:?usage: check-place-assets.sh <place.rbxlx>}"

if [ ! -d assets ]; then
	echo "No assets/ folder in this build, nothing to check."
	exit 0
fi

missing=0
found=0
for file in assets/*.rbxmx; do
	[ -e "$file" ] || continue
	name="$(basename "$file" .rbxmx)"
	if grep -q "<string name=\"Name\">${name}</string>" "$place"; then
		echo "ok: ${name}"
		found=$((found + 1))
	else
		echo "::error::${name} (from ${file}) is missing from the built place"
		missing=$((missing + 1))
	fi
done

echo "${found} asset model(s) found, ${missing} missing."
[ "$missing" -eq 0 ]
