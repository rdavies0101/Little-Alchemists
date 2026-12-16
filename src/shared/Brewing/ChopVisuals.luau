-- Little Alchemists: fixed-pattern physical chopping. Client visual layer only.
-- The existing controller owns gesture scoring, timer, grade, inventory and rewards.
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Manifest = require(script.Parent.CutManifest)
local Visuals = {}
Visuals.__index = Visuals
local function vec(t)
	return Vector3.new(t[1], t[2], t[3])
end
local function poseCF(p)
	return CFrame.new(vec(p.offset))
		* CFrame.Angles(0, math.rad(p.yaw), 0)
		* CFrame.Angles(math.rad(p.pitch), 0, 0)
end
-- These ingredients' meshes load turned half a turn about Y, so the pieces
-- come apart wrongly. Each piece keeps its position; only its facing is turned.
local MESH_FLIPPED = {
	Moonberry = true,
	Coppercarrot = true,
	LanternSquash = true,
	Swiftreed = true,
}
local FLIP = CFrame.Angles(0, math.pi, 0)
local function ease(t)
	return 1 - (1 - t) ^ 3
end
local function frameLine(parent, a, b, width, color, alpha)
	local d = b - a
	local f = Instance.new("Frame")
	f.Name = "StrokeSegment"
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2)
	f.Size = UDim2.fromOffset(math.max(d.Magnitude + 1, 1), width)
	f.Rotation = math.deg(math.atan2(d.Y, d.X))
	f.BackgroundColor3 = color
	f.BackgroundTransparency = alpha
	f.BorderSizePixel = 0
	f.ZIndex = 5
	f.Active = false
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = f
	f.Parent = parent
	return f
end
-- templates: dictionary of ingredient -> folder with MeshParts named as manifest.
-- boardCF: surface origin, +X right and +Z down from camera. No scale multiplier.
-- overlayParent: full-screen Frame, matching viewport coordinates and IgnoreGuiInset=true.
function Visuals.new(ingredient, templates, boardCF, parent, overlayParent, camera)
	local data = assert(Manifest[ingredient], "Unknown chopping ingredient")
	local self = setmetatable({
		data = data,
		ingredient = ingredient,
		board = boardCF,
		parts = {},
		offsets = {},
		released = {},
		step = 0,
		serial = 0,
		dead = false,
		camera = camera,
		overlayParent = overlayParent,
		scars = {},
		meshRot = if MESH_FLIPPED[ingredient] then FLIP else CFrame.identity,
	}, Visuals)
	self.model = Instance.new("Model")
	self.model.Name = "LA_PhysicalChop_" .. ingredient
	self.model.Parent = parent
	self.pose = poseCF(data.poses[data.initialPose])
	self.phase = data.initialPose
	for _, desc in ipairs(data.pieces) do
		local template = assert(templates:FindFirstChild(desc.name), "Missing mesh: " .. desc.name)
		if template:IsA("Model") then
			local m = template:Clone()
			m:PivotTo(boardCF * self.pose * CFrame.new(vec(desc.position)) * self.meshRot)
			m.Parent = self.model
			self.parts[desc.name] = m
			self.offsets[desc.name] = Vector3.zero
			continue
		end
		local part = template:Clone()
		part.Name = desc.name
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.Size = vec(desc.size)
		part.CFrame = boardCF * self.pose * CFrame.new(vec(desc.position)) * self.meshRot
		part.Parent = self.model
		self.parts[desc.name] = part
		self.offsets[desc.name] = Vector3.zero
	end
	self.guide = Instance.new("Frame")
	self.guide.Name = "CutGuides"
	self.guide.BackgroundTransparency = 1
	self.guide.Size = UDim2.fromScale(1, 1)
	self.guide.Active = false
	self.guide.Parent = overlayParent
	self.scarLayer = self.guide:Clone()
	self.scarLayer.Name = "CompletedCuts"
	self.scarLayer.Parent = overlayParent
	return self
end
function Visuals:_place()
	for _, desc in ipairs(self.data.pieces) do
		if not self.released[desc.name] then
			self.parts[desc.name]:PivotTo(
				self.board
					* self.pose
					* CFrame.new(vec(desc.position) + self.offsets[desc.name])
					* self.meshRot
			)
		end
	end
end
function Visuals:GetWorldPath(index, useCurrentPose)
	local step = assert(self.data.steps[index], "Invalid stroke")
	local pose = useCurrentPose and self.pose or poseCF(self.data.poses[step.phase])
	local points = {}
	for _, p in ipairs(step.points) do
		table.insert(points, (self.board * pose):PointToWorldSpace(vec(p)))
	end
	return points
end
-- Return the exact path the guide uses, in viewport pixels. Use this in existing input controller.
function Visuals:GetScreenPath(index, useCurrentPose)
	local points = {}
	for _, p in ipairs(self:GetWorldPath(index, useCurrentPose)) do
		local t = require(script.Parent.CutTrace)
		table.insert(
			points,
			(
				Vector2.new(0.5, 0.5)
				+ Vector2.new(p.X, p.Z) * (t.height / (t.height - p.Y) / t.width)
			) * self.overlayParent.AbsoluteSize.X
		)
	end
	return points
end
function Visuals:HideGuides()
	self.guide:ClearAllChildren()
end
function Visuals:_draw(layer, index, scar)
	local points = self:GetScreenPath(index, true)
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		if scar then
			frameLine(layer, a, b, 2, Color3.fromRGB(78, 39, 30), 0.14)
		else
			frameLine(layer, a, b, 9, Color3.fromRGB(255, 167, 48), 0.72)
			frameLine(layer, a, b, 3, Color3.fromRGB(255, 237, 161), 0.03)
		end
	end
	if not scar then
		local a = points[1]
		local label = Instance.new("TextLabel")
		label.Name = "StrokeOrder"
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Position = UDim2.fromOffset(a.X, a.Y)
		label.Size = UDim2.fromOffset(23, 23)
		label.BackgroundColor3 = Color3.fromRGB(75, 43, 82)
		label.TextColor3 = Color3.fromRGB(255, 229, 157)
		label.Font = Enum.Font.GothamBold
		label.TextSize = 14
		label.Text = tostring(index)
		label.BorderSizePixel = 0
		label.ZIndex = 6
		label.Parent = layer
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(1, 0)
		c.Parent = label
	end
end
function Visuals:PreviewPhase(phase)
	self:HideGuides()
	for i, s in ipairs(self.data.steps) do
		if s.phase == phase and i > self.step then
			self:_draw(self.guide, i, false)
		end
	end
end
-- Called once preview time has elapsed; never reveal good/bad score or change timer here.
function Visuals:FadeGuides(seconds)
	local duration = seconds or 0.18
	local old = self.guide:GetChildren()
	for _, f in ipairs(old) do
		local props = { BackgroundTransparency = 1 }
		if f:IsA("TextLabel") then
			props.TextTransparency = 1
		end
		TweenService:Create(f, TweenInfo.new(duration), props):Play()
	end
	task.delay(duration, function()
		for _, f in ipairs(old) do
			if f.Parent then
				f:Destroy()
			end
		end
	end)
end
function Visuals:_redrawScars()
	self.scarLayer:ClearAllChildren()
	for _, i in ipairs(self.scars) do
		self:_draw(self.scarLayer, i, true)
	end
end
-- Yields for the pose transition; call from a task, not RenderStepped.
function Visuals:SetPhase(phase, duration)
	if self.dead then
		return
	end
	local target = poseCF(assert(self.data.poses[phase], "Unknown phase"))
	self:HideGuides()
	self.scarLayer:ClearAllChildren()
	local from = self.pose
	self.serial += 1
	local serial = self.serial
	local elapsed = 0
	duration = duration or 0.28
	while elapsed < duration and not self.dead and self.serial == serial do
		elapsed += RunService.RenderStepped:Wait()
		self.pose = from:Lerp(target, ease(math.clamp(elapsed / duration, 0, 1)))
		self:_place()
	end
	if self.dead or self.serial ~= serial then
		return
	end
	self.pose = target
	self.phase = phase
	self:_place()
	-- Cleared after orientation change: prior strokes have already left physical gaps.
	self.scars = {}
end
local function animatePart(part, target, time)
	local up = part.CFrame + CFrame.new(0, 0.16, 0).Position
	local a = TweenService:Create(
		part,
		TweenInfo.new(time * 0.35, Enum.EasingStyle.Quad),
		{ CFrame = up }
	)
	a:Play()
	a.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed and part.Parent then
			TweenService:Create(
				part,
				TweenInfo.new(time * 0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ CFrame = target }
			):Play()
		end
	end)
end
-- Advance only after controller accepts this stroke (or resolves a quality-only miss).
-- A rejected stroke can simply keep the existing geometry; this does not score the gesture.
function Visuals:ApplyCut(index)
	if self.dead then
		return false
	end
	assert(index == self.step + 1, "Cuts must be applied in fixed order")
	local step = assert(self.data.steps[index], "Invalid cut")
	assert(self.phase == step.phase, "SetPhase must complete before ApplyCut")
	self:HideGuides()
	self.step = index
	for name, delta in pairs(step.offsets) do
		if not self.released[name] then
			self.offsets[name] += vec(delta)
			local part = self.parts[name]
			-- The offset is in board-pose space, so undo the mesh turn around it.
			local dest = part:GetPivot()
				* self.meshRot:Inverse()
				* CFrame.new(vec(delta))
				* self.meshRot
			if part:IsA("Model") then
				local value = Instance.new("CFrameValue")
				value.Value = part:GetPivot()
				value.Changed:Connect(function(cf)
					if part.Parent then
						part:PivotTo(cf)
					end
				end)
				TweenService:Create(value, TweenInfo.new(0.16), { Value = dest }):Play()
				task.delay(0.22, function()
					value:Destroy()
				end)
				continue
			end
			-- Offset is ingredient-local, not mesh-local rotation; all parts share the root pose.
			TweenService:Create(
				part,
				TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ CFrame = dest }
			):Play()
		end
	end
	for _, name in ipairs(step.extract) do
		if not self.released[name] then
			self.released[name] = true
			local part = self.parts[name]
			local dest
			if self.ingredient == "Swiftreed" then
				local i = tonumber(string.match(name, "%d+$")) or 1
				dest = self.board
					* CFrame.new(
						-1.25 + (i - 1) % 4 * 0.68,
						part.Size.Y / 2 + 0.06,
						1.04 + math.floor((i - 1) / 4) * 0.37
					)
					* CFrame.Angles(0, math.rad(i % 2 == 0 and -12 or 12), 0)
			elseif string.sub(name, 1, 5) == "Pearl" then
				local i = tonumber(string.match(name, "%d+$")) or 1
				dest = self.board * CFrame.new(1.3, part.Size.Y / 2 + 0.06, -0.6 + (i - 1) * 0.39)
			elseif name == "DiamondCore" then
				dest = self.board
					* CFrame.new(1.26, part.Size.Y / 2 + 0.06, 0.38)
					* CFrame.Angles(0, math.rad(-15), 0)
			elseif string.sub(name, 1, 4) == "Stem" then
				local i = tonumber(string.match(name, "%d+$")) or 1
				dest = self.board
					* CFrame.new(-1.35, part.Size.Z / 2 + 0.06, 0.52 + (i - 1) * 0.4)
					* CFrame.Angles(math.rad(90), 0, 0)
			else
				dest = self.board * CFrame.new(-1.35, part.Size.Y / 2 + 0.06, -1.04)
			end
			animatePart(part, dest * self.meshRot, 0.32)
		end
	end
	if step.cutSeam then
		table.insert(self.scars, index)
		self:_redrawScars()
	end
	return true, self.data.steps[index + 1] and self.data.steps[index + 1].phase or nil
end
-- Optional camera CFrame, not an automatic camera controller. Restore player camera at exit.
function Visuals.CameraCFrame(boardCF, height)
	return CFrame.lookAt(
		boardCF.Position + boardCF.UpVector * (height or 6.4),
		boardCF.Position,
		boardCF.LookVector
	)
end
function Visuals:Destroy()
	self.dead = true
	self.serial += 1
	self.model:Destroy()
	self.guide:Destroy()
	self.scarLayer:Destroy()
end
return Visuals
