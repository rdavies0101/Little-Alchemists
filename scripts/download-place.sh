#!/usr/bin/env bash
# Downloads the latest saved or published version of the place with the Open
# Cloud Asset Delivery API, so CI can merge the repo's code into it instead of
# replacing the hand-built town.
# https://create.roblox.com/docs/cloud/reference/domains/assetdelivery
#
# Needs ROBLOX_API_KEY (with legacy-asset:manage) and ROBLOX_PLACE_ID.
# Usage: scripts/download-place.sh <out.rbxl>
set -euo pipefail

out="${1:?usage: download-place.sh <out.rbxl>}"
api_base="${ROBLOX_API_BASE:-https://apis.roblox.com}"

for var in ROBLOX_API_KEY ROBLOX_PLACE_ID; do
	if [ -z "${!var:-}" ]; then
		echo "::error::${var} is not set"
		exit 1
	fi
done

# Optional: ROBLOX_PLACE_BASE_VERSION downloads that saved version instead of the latest.
version_path=""
if [ -n "${ROBLOX_PLACE_BASE_VERSION:-}" ]; then
	version_path="/version/${ROBLOX_PLACE_BASE_VERSION}"
fi

body="$(mktemp)"
trap 'rm -f "$body"' EXIT

attempt=1
while :; do
	status=$(curl -sS -o "$body" -w '%{http_code}' \
		"${api_base}/asset-delivery-api/v1/assetId/${ROBLOX_PLACE_ID}${version_path}" \
		-H "x-api-key: ${ROBLOX_API_KEY}") || status=000
	if [ "$status" = "200" ]; then
		break
	fi
	case "$status" in
	429 | 500 | 502 | 503 | 504 | 000)
		if [ "$attempt" -lt 4 ]; then
			echo "Got HTTP ${status}, retrying in $((attempt * 15))s"
			sleep $((attempt * 15))
			attempt=$((attempt + 1))
			continue
		fi
		;;
	esac
	echo "::error::Place download failed with HTTP ${status}: $(head -c 500 "$body")"
	case "$status" in
	401 | 403) echo "The API key needs the legacy-asset:manage permission (Legacy Assets > Manage) and must belong to the place owner." ;;
	404) echo "ROBLOX_PLACE_ID is wrong." ;;
	esac
	exit 1
done

location=$(jq -r '.location // empty' "$body")
if [ -z "$location" ]; then
	echo "::error::No download location in the answer: $(head -c 500 "$body")"
	exit 1
fi

# The CDN file may be gzipped; --compressed decodes it.
curl -sSfL --compressed -o "$out" "$location"
size=$(wc -c <"$out" | tr -d ' ')
echo "Downloaded place ${ROBLOX_PLACE_ID} (${size} bytes)"
if [ "$size" -lt 1000 ]; then
	echo "::error::The downloaded place is suspiciously small"
	exit 1
fi
