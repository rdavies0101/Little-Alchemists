--!strict
-- Test layout switch (Config.Testing.ShopsAtCampOne): where each shop stands.
-- Returns nil when the switch is off, so the shop uses its normal place.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local CampLayout = require(ReplicatedStorage.Shared.Util.CampLayout)

local ShopSpots = {}

-- Ground position for `name` ("UpgradeStation", "Wholesaler", "GrandBrewShop",
-- "PremiumShop") in the test row by the chosen camp, or nil.
function ShopSpots.override(name: string): Vector3?
	local cfg = Config.Testing.ShopsAtCampOne
	local tangent = cfg.Offsets[name]
	if not cfg.Enabled or tangent == nil then
		return nil
	end
	local camps = Config.Camps
	local angle = CampLayout.slotAngle(cfg.Slot, camps.SlotCount)
	-- Camp slot frame: hub centre, turned by the slot angle, out by Radius.
	local frame = CFrame.new(camps.HubCenter) * CFrame.Angles(0, angle, 0)
	return (frame * CFrame.new(tangent, 0, cfg.Radius)).Position
end

return ShopSpots
