#!/usr/bin/env bash
# Uploads a 3D model file (.glb, .gltf or .fbx) to Roblox as a Model asset with
# the Open Cloud Assets API and prints the new asset id.
# https://create.roblox.com/docs/cloud/guides/usage-assets
#
# Needs these environment variables:
#   ROBLOX_API_KEY   Open Cloud API key with the Assets API permissions
#                    asset:read and asset:write
#   CREATOR_USER_ID  Roblox user id that will own the asset (the experience
#                    owner, so the game can load it with InsertService)
#   or CREATOR_GROUP_ID instead, when the experience belongs to a group
#
# Usage: scripts/upload-model.sh <model.glb> "<display name>" ["description"]
set -euo pipefail

file="${1:?usage: upload-model.sh <model.glb> <display name> [description]}"
name="${2:?display name required}"
description="${3:-}"
api_base="${ROBLOX_API_BASE:-https://apis.roblox.com}"

if [ -z "${ROBLOX_API_KEY:-}" ]; then
	echo "::error::ROBLOX_API_KEY is not set"
	exit 1
fi

case "$file" in
*.glb) content_type="model/gltf-binary" ;;
*.gltf) content_type="model/gltf+json" ;;
*.fbx) content_type="model/fbx" ;;
*)
	echo "::error::unsupported model file: $file"
	exit 1
	;;
esac

for var in CREATOR_USER_ID CREATOR_GROUP_ID; do
	if [ -n "${!var:-}" ] && ! [[ "${!var}" =~ ^[0-9]+$ ]]; then
		echo "::error::${var} must be a number"
		exit 1
	fi
done

if [ -n "${CREATOR_GROUP_ID:-}" ]; then
	creator=$(jq -nc --arg id "$CREATOR_GROUP_ID" '{groupId: $id}')
elif [ -n "${CREATOR_USER_ID:-}" ]; then
	creator=$(jq -nc --arg id "$CREATOR_USER_ID" '{userId: $id}')
else
	echo "::error::set CREATOR_USER_ID (or CREATOR_GROUP_ID)"
	exit 1
fi

request=$(jq -nc --arg name "$name" --arg description "$description" --argjson creator "$creator" \
	'{assetType: "Model", displayName: $name, description: $description, creationContext: {creator: $creator}}')

body="$(mktemp)"
trap 'rm -f "$body"' EXIT

echo "Uploading ${file} ($(wc -c <"$file" | tr -d ' ') bytes) as a Model asset"
status=$(curl -sS -o "$body" -w '%{http_code}' -X POST "${api_base}/assets/v1/assets" \
	-H "x-api-key: ${ROBLOX_API_KEY}" \
	--form-string "request=${request}" \
	-F "fileContent=@${file};type=${content_type}") || status=000
if [ "$status" != "200" ]; then
	echo "::error::upload failed with HTTP ${status}: $(head -c 500 "$body")"
	exit 1
fi

operation=$(jq -r '.operationId // (.path // "" | sub("^operations/"; ""))' "$body")
if [ -z "$operation" ]; then
	echo "::error::no operation id in the answer: $(head -c 500 "$body")"
	exit 1
fi
echo "Upload accepted (operation ${operation}); waiting for Roblox to process it"

for attempt in $(seq 1 40); do
	sleep 5
	status=$(curl -sS -o "$body" -w '%{http_code}' "${api_base}/assets/v1/operations/${operation}" \
		-H "x-api-key: ${ROBLOX_API_KEY}") || status=000
	if [ "$status" != "200" ]; then
		echo "Check ${attempt}: HTTP ${status}"
		continue
	fi
	if [ "$(jq -r '.done // false' "$body")" = "true" ]; then
		asset_id=$(jq -r '.response.assetId // empty' "$body")
		if [ -z "$asset_id" ]; then
			echo "::error::Roblox finished without an asset id: $(head -c 800 "$body")"
			exit 1
		fi
		moderation=$(jq -r '.response.moderationResult.moderationState // "unknown"' "$body")
		echo "Asset id: ${asset_id} (moderation: ${moderation})"
		if [ -n "${GITHUB_OUTPUT:-}" ]; then
			{
				echo "asset_id=${asset_id}"
				echo "moderation=${moderation}"
			} >>"$GITHUB_OUTPUT"
		fi
		exit 0
	fi
done
echo "::error::Roblox did not finish processing the upload in time; check Creator Hub > Creations > Models"
exit 1
