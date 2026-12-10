#!/usr/bin/env bash
# Uploads every PNG under art/ui/ to Roblox as an Image asset with the Open
# Cloud Assets API and prints a JSON map of file name -> image asset id.
# https://create.roblox.com/docs/cloud/guides/usage-assets
#
# Needs (set from GitHub secrets in CI):
#   ROBLOX_API_KEY       Open Cloud key with Assets read + write
#   ROBLOX_CREATOR_ID    user id that will own the images (the experience owner)
# Optional: ROBLOX_CREATOR_TYPE=group to upload to a group instead.
#
# Usage: scripts/upload-ui-art.sh [art dir] > ids.json
set -euo pipefail

dir="${1:-art/ui}"
api="${ROBLOX_API_BASE:-https://apis.roblox.com}/assets/v1"
creator_type="${ROBLOX_CREATOR_TYPE:-user}"

for var in ROBLOX_API_KEY ROBLOX_CREATOR_ID; do
	if [ -z "${!var:-}" ]; then
		echo "::error::${var} is not set" >&2
		exit 1
	fi
done

if [ "$creator_type" = "group" ]; then
	creator="{\"groupId\":\"${ROBLOX_CREATOR_ID}\"}"
else
	creator="{\"userId\":\"${ROBLOX_CREATOR_ID}\"}"
fi

body="$(mktemp)"
trap 'rm -f "$body"' EXIT

# POST with retries on rate limits and server errors.
post_file() {
	local file="$1" name="$2" attempt=1 status
	while :; do
		status=$(curl -sS -o "$body" -w '%{http_code}' -X POST "${api}/assets" \
			-H "x-api-key: ${ROBLOX_API_KEY}" \
			--form-string "request={\"assetType\":\"Image\",\"displayName\":\"LA ${name}\",\"description\":\"Little Alchemists codex art\",\"creationContext\":{\"creator\":${creator}}}" \
			-F "fileContent=@${file};type=image/png") || status=000
		if [ "$status" = "200" ]; then
			return 0
		fi
		if [ "$attempt" -ge 5 ] || ! [[ "$status" =~ ^(429|5..|000)$ ]]; then
			echo "::error::upload of ${file} failed (HTTP ${status}): $(cat "$body")" >&2
			return 1
		fi
		sleep $((attempt * 15))
		attempt=$((attempt + 1))
	done
}

# Wait for an upload operation to finish and print its asset id.
wait_for() {
	local op="$1" i
	for i in $(seq 1 30); do
		curl -sS -o "$body" "${api}/${op}" -H "x-api-key: ${ROBLOX_API_KEY}" || true
		if [ "$(jq -r '.done // false' "$body")" = "true" ]; then
			jq -r '.response.assetId // empty' "$body"
			return 0
		fi
		sleep 2
	done
	echo "::error::${op} did not finish: $(cat "$body")" >&2
	return 1
}

echo "{"
first=true
failed=0
for file in $(find "$dir" -name '*.png' | sort); do
	name="$(basename "$file" .png)"
	id=""
	if post_file "$file" "$name"; then
		op="$(jq -r '.path // empty' "$body")"
		if [ -n "$op" ]; then
			id="$(wait_for "$op")" || id=""
		else
			id="$(jq -r '.response.assetId // empty' "$body")"
		fi
	fi
	if [ -z "$id" ]; then
		failed=$((failed + 1))
		continue
	fi
	echo "uploaded ${name} -> ${id}" >&2
	if $first; then first=false; else echo ","; fi
	printf '  "%s": "%s"' "$name" "$id"
	sleep 1
done
echo ""
echo "}"
[ "$failed" -eq 0 ]
