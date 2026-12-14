--!strict
-- Pure camp ring geometry. Camp templates are authored with their narrow
-- (tower) end at the local origin and the wide end along +Z, so a slot's
-- CFrame places that origin on the ring with +Z pointing away from the hub.

local CampLayout = {}

export type LayoutConfig = {
	SlotCount: number,
	HubCenter: Vector3,
	InnerRadius: number,
}

function CampLayout.slotAngle(slot: number, slotCount: number): number
	return (slot - 1) * (2 * math.pi / slotCount)
end

function CampLayout.slotCFrame(slot: number, layout: LayoutConfig): CFrame
	local angle = CampLayout.slotAngle(slot, layout.SlotCount)
	return CFrame.new(layout.HubCenter)
		* CFrame.Angles(0, angle, 0)
		* CFrame.new(0, 0, layout.InnerRadius)
end

-- First free slot in claim order; nil when the ring is full.
function CampLayout.firstFree(
	claimOrder: { number },
	slotCount: number,
	taken: { [number]: boolean }
): number?
	for _, slot in claimOrder do
		if slot >= 1 and slot <= slotCount and not taken[slot] then
			return slot
		end
	end
	-- Fall back to any free slot not listed in the claim order.
	for slot = 1, slotCount do
		if not taken[slot] then
			return slot
		end
	end
	return nil
end

-- Is a world position inside a camp wedge? The camp's footprint is described
-- in its local space: from z = 0 to depth, half-width growing linearly.
function CampLayout.isInside(
	campCFrame: CFrame,
	position: Vector3,
	depth: number,
	halfWidthNear: number,
	halfWidthFar: number,
	margin: number
): boolean
	local localPos = campCFrame:PointToObjectSpace(position)
	if localPos.Z < -margin or localPos.Z > depth + margin then
		return false
	end
	local t = math.clamp(localPos.Z / depth, 0, 1)
	local halfWidth = halfWidthNear + (halfWidthFar - halfWidthNear) * t
	return math.abs(localPos.X) <= halfWidth + margin
end

return CampLayout
