--!strict
-- Rare customer looks, loaded only when a rare request asks for one.
--
-- The rare pack lives in ServerStorage.Assets.RareLooks (one Model per look,
-- named by its look id). A server without that folder, or with it empty, simply
-- has no rare looks: `mount` returns nil and the caller uses an ordinary look
-- for the same seed, so a rare customer is never missing or blank. Models are
-- cloned one at a time when a rare card opens and sit in the player's portrait
-- folder only until the request ends; nothing rare is built at server start or
-- sent to any client before it is wanted. See the character asset budget doc:
-- at most 2 rare looks on screen at once.
local ServerStorage = game:GetService("ServerStorage")

local RareLooks = {}

local templates: { [string]: Model } = {}
local ids: { string } = {}

-- Index the pack (call once at start; safe to call again after assets change).
function RareLooks.refresh()
	table.clear(templates)
	table.clear(ids)
	local assets = ServerStorage:FindFirstChild("Assets")
	local pack = assets and assets:FindFirstChild("RareLooks")
	if not pack then
		return
	end
	for _, item in pack:GetChildren() do
		if item:IsA("Model") and item:FindFirstChildWhichIsA("BasePart", true) then
			templates[item.Name] = item
			table.insert(ids, item.Name)
		end
	end
	table.sort(ids)
end

-- True when this server holds at least one rare look.
function RareLooks.available(): boolean
	return #ids > 0
end

-- The look id a seed maps to on this server (nil without the pack).
function RareLooks.pick(seed: number): string?
	if #ids == 0 then
		return nil
	end
	return ids[Random.new(seed):NextInteger(1, #ids)]
end

-- Build the rare look for `seed` into `parent`, standing on `floorCFrame`.
-- Returns its height, or nil when this server has no rare pack (use a normal look).
function RareLooks.mount(
	parent: Instance,
	floorCFrame: CFrame,
	seed: number,
	preferredHeight: number?
): number?
	local id = RareLooks.pick(seed)
	local template = if id then templates[id] else nil
	if not id or not template or not template.Parent then
		return nil
	end
	local model = template:Clone()
	model.Name = "Appearance"
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.CastShadow = false
			part.Massless = true
			if part:IsA("MeshPart") then
				part.CollisionFidelity = Enum.CollisionFidelity.Box
			end
		end
	end
	if preferredHeight then
		model:ScaleTo(preferredHeight / model:GetExtentsSize().Y)
	end
	local bounds, size = model:GetBoundingBox()
	local bottom = bounds.Position.Y - size.Y * 0.5
	model:PivotTo(floorCFrame * CFrame.new(0, -bottom, 0) * CFrame.Angles(0, math.pi, 0))
	model.Parent = parent
	parent:SetAttribute("VisualVariant", "Rare_" .. id)
	return size.Y
end

return RareLooks
