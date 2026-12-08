#!/usr/bin/env bash
# Publishes a built place file to Roblox with the Open Cloud Place Publishing API.
# https://create.roblox.com/docs/cloud/reference/features/places
#
# Needs these environment variables (set from GitHub secrets in CI):
#   ROBLOX_API_KEY      Open Cloud API key with universe-places:write on the experience
#   ROBLOX_UNIVERSE_ID  the experience (universe) ID
#   ROBLOX_PLACE_ID     the place ID inside that experience
#
# Usage: scripts/publish-place.sh <place.rbxl> [Published|Saved]
# Override the host with ROBLOX_API_BASE (only used for local testing).
set -euo pipefail

place="${1:?usage: publish-place.sh <place.rbxl> [Published|Saved]}"
version_type="${2:-Published}"
api_base="${ROBLOX_API_BASE:-https://apis.roblox.com}"

for var in ROBLOX_API_KEY ROBLOX_UNIVERSE_ID ROBLOX_PLACE_ID; do
	if [ -z "${!var:-}" ]; then
		echo "::error::${var} is not set"
		exit 1
	fi
done

case "$place" in
*.rbxlx) content_type="application/xml" ;;
*) content_type="application/octet-stream" ;;
esac

url="${api_base}/universes/v1/${ROBLOX_UNIVERSE_ID}/places/${ROBLOX_PLACE_ID}/versions?versionType=${version_type}"
size=$(wc -c <"$place" | tr -d ' ')
echo "Uploading ${place} (${size} bytes) as ${version_type} to place ${ROBLOX_PLACE_ID}"

body="$(mktemp)"
trap 'rm -f "$body"' EXIT

# Retry on rate limiting (429, limit is 30 requests a minute), server errors and
# "server is busy" answers, waiting 30s, 60s, 90s and 120s.
attempt=1
max_attempts=5
while :; do
	status=$(curl -sS -o "$body" -w '%{http_code}' -X POST "$url" \
		-H "x-api-key: ${ROBLOX_API_KEY}" \
		-H "Content-Type: ${content_type}" \
		--data-binary "@${place}") || status=000

	if [ "$status" = "200" ]; then
		version=$(jq -r '.versionNumber // empty' "$body")
		echo "Published version ${version:-unknown}"
		if [ -n "${GITHUB_OUTPUT:-}" ]; then
			echo "version=${version}" >>"$GITHUB_OUTPUT"
		fi
		exit 0
	fi

	retryable=false
	case "$status" in
	429 | 500 | 502 | 503 | 504 | 000) retryable=true ;;
	# Roblox answers "Save failed. Server is busy..." with a 400 when the place
	# is locked (for example open in Studio / Team Create) or its backend is busy.
	400) if grep -qi "busy" "$body"; then retryable=true; fi ;;
	esac

	if [ "$retryable" = true ] && [ "$attempt" -lt "$max_attempts" ]; then
		wait=$((attempt * 30))
		echo "Got HTTP ${status}: $(head -c 200 "$body")"
		echo "Retrying in ${wait}s (attempt ${attempt}/${max_attempts})"
		sleep "$wait"
		attempt=$((attempt + 1))
		continue
	fi

	echo "::error::Publish failed with HTTP ${status}: $(head -c 500 "$body")"
	case "$status" in
	400) echo "If it says the server is busy, close Studio on the test place and run the workflow again." ;;
	401) echo "Check the API key, its universe-places:write permission on this experience, and its IP allow list (0.0.0.0/0)." ;;
	403) echo "Publishing is not allowed on this place. The key must belong to the experience owner." ;;
	404) echo "ROBLOX_UNIVERSE_ID or ROBLOX_PLACE_ID is wrong." ;;
	409) echo "The place is not part of that universe. Check the two IDs are not swapped." ;;
	esac
	exit 1
done
