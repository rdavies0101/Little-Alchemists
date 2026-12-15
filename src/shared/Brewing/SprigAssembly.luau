local b = script.Parent
local layout = require(b.PlantLayout)
local random = require(b.RandomSprig)
local S = {}
local stemHeightScale = 0.48
local boardSurface = 0.025
local stemClearance = 0.05

local function verticalBounds(model)
	local bounds, size = model:GetBoundingBox()
	local center = model:GetPivot():PointToObjectSpace(bounds.Position)
	return center.Y - size.Y * 0.5, center.Y + size.Y * 0.5
end

local function lowerStem(stem, scale)
	local pivot = stem:GetPivot()
	for _, part in stem:GetDescendants() do
		if part:IsA("MeshPart") then
			local relative = pivot:ToObjectSpace(part.CFrame)
			local position = relative.Position
			local height = boardSurface * scale
			part.Size = Vector3.new(part.Size.X, part.Size.Y * stemHeightScale, part.Size.Z)
			part.CFrame = pivot
				* CFrame.new(
					position.X,
					height + (position.Y - height) * stemHeightScale,
					position.Z
				)
				* relative.Rotation
		end
	end
end
function S.key(id)
	return if id == "fourleaf_clover" then "FourleafClover" else id:sub(1, 1):upper() .. id:sub(2)
end
function S.assemble(round, parent, cf, scale)
	local key = S.key(round.ingredientId)
	local set = b.SprigModels[key]
	local plan = { slots = {}, yawDegrees = 0 }
	local templates = { Stem = set.Stem }
	local _, stemTop = verticalBounds(set.Stem)
	local minimumHeight = boardSurface + (stemTop - boardSurface) * stemHeightScale + stemClearance
	local lowestPiece = math.huge
	for _, condition in { "healthy", "wilted", "spotted", "torn" } do
		local bottom = verticalBounds(set[condition])
		lowestPiece = math.min(lowestPiece, bottom)
	end
	for i, condition in round.leaves do
		local slot = table.clone(layout[key].slots[i])
		local x, y, z = unpack(slot.position)
		-- All condition variants share one attachment point, above the support stem.
		slot.position = { x, math.max(y, minimumHeight - lowestPiece * slot.scale), z }
		slot.state = condition
		templates[condition] = set[condition]
		plan.slots[i] = slot
	end
	local model, lookup = random.assemble(plan, templates, cf, parent, scale)
	lowerStem(model.Stem, scale)
	for i, s in plan.slots do
		local entry = lookup[s.id]
		lookup[i] = entry
		entry.model.Name = "Leaf_" .. i
		if round.picked[i] then
			entry.model:Destroy()
		end
	end
	return model, lookup, key, layout[key].pieceType
end
return S
