local b = game.ReplicatedStorage.Shared.Brewing
local assembly = require(b.SprigAssembly)
-- Warm up the condition artwork without blocking HUD startup.
task.defer(function()
	local models = b:WaitForChild("SprigModels", 30)
	if models then
		local ok, err = pcall(function()
			game:GetService("ContentProvider"):PreloadAsync({ models })
		end)
		if not ok then
			warn("Sprig preload failed", err)
		end
	end
end)
local art = require(b.PluckVisuals)
local _input = game:GetService("UserInputService")
local Panel = {}
Panel.__index = Panel
export type Panel = any
local function title(frame, y)
	local t = Instance.new("TextLabel")
	t.Parent = frame
	t.BackgroundTransparency = 1
	t.TextColor3 = Color3.fromRGB(255, 236, 191)
	t.Font = Enum.Font.GothamBold
	t.TextScaled = true
	t.Position = UDim2.fromScale(0.02, y)
	t.Size = UDim2.fromScale(0.96, 0.085)
	Instance.new("UITextSizeConstraint", t).MaxTextSize = 21
	return t
end
function Panel.new(parent, send)
	local f = Instance.new("Frame")
	f.Name = "PluckPanel"
	f.BackgroundColor3 = Color3.fromRGB(55, 33, 73)
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(0.5, 0.5)
	f.ZIndex = 15
	f.Visible = false
	f.Parent = parent
	Instance.new("UICorner", f).CornerRadius = UDim.new(0, 16)
	local line = Instance.new("UIStroke")
	line.Parent = f
	line.Color = Color3.fromRGB(231, 175, 81)
	line.Thickness = 2
	local function resize()
		local w = math.min(parent.AbsoluteSize.X * 0.95, parent.AbsoluteSize.Y * 1.04, 640)
		f.Size = UDim2.fromOffset(w, w * 0.804)
	end
	resize()
	parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	local v = Instance.new("ViewportFrame")
	v.Parent = f
	v.Size = UDim2.fromScale(0.98, 0.80)
	v.Position = UDim2.fromScale(0.01, 0.10)
	v.BackgroundColor3 = Color3.fromRGB(163, 112, 72)
	v.Ambient = Color3.fromRGB(186, 180, 167)
	v.LightDirection = Vector3.new(-0.35, -1, 0.3)
	v.Active = true
	Instance.new("UICorner", v).CornerRadius = UDim.new(0, 10)
	local self = setmetatable(
		{ frame = f, bed = v, title = title(f, 0.006), status = title(f, 0.907), send = send },
		Panel
	)
	v.InputBegan:Connect(function(obj)
		if
			not self.id
			or self.held
			or (
				obj.UserInputType ~= Enum.UserInputType.Touch
				and obj.UserInputType ~= Enum.UserInputType.MouseButton1
			)
		then
			return
		end
		local pt = Vector2.new(obj.Position.X, obj.Position.Y) - v.AbsolutePosition
		local best, dist = nil, math.max(20, v.AbsoluteSize.X * 0.085)
		for i, e in ipairs(self.items) do
			if not e.done and not e.pending and e.model.Parent then
				local q = e.model:GetBoundingBox().Position
				local target = v.AbsoluteSize * 0.5
					+ Vector2.new(q.X, q.Z) * v.AbsoluteSize.Y * 14 / (3.52 * (14 - q.Y))
				if (target - pt).Magnitude < dist then
					best = i
					dist = (target - pt).Magnitude
				end
			end
		end
		if not best then
			return
		end
		self.held = obj
		local e = self.items[best]
		local id = self.id
		art.bend(e.model, e.rest, Vector3.xAxis, 0.62)
		local con
		con = obj:GetPropertyChangedSignal("UserInputState"):Connect(function()
			if
				obj.UserInputState ~= Enum.UserInputState.End
				and obj.UserInputState ~= Enum.UserInputState.Cancel
			then
				return
			end
			con:Disconnect()
			if self.id ~= id then
				return
			end
			self.held = nil
			if obj.UserInputState == Enum.UserInputState.Cancel then
				art.release(e.model, e.rest)
				return
			end
			e.pending = true
			self.send(id, best)
			task.delay(0.8, function()
				if self.id == id and not e.done then
					e.pending = false
					art.release(e.model, e.rest)
				end
			end)
		end)
	end)
	return self
end
function Panel:remove(i)
	local e = self.items[i]
	if e.done or not e.model.Parent then
		return
	end
	e.done = true
	art.detach(e.model, CFrame.new(-2.15, 0.6, 1.23), function()
		e.model:Destroy()
	end)
end
function Panel:render(round)
	if not round then
		if self.id then
			for i, e in ipairs(self.items) do
				if e.pending and not e.done then
					self:remove(i)
				end
			end
			self.id = nil
			self.held = nil
			task.delay(0.27, function()
				if not self.id then
					self.frame.Visible = false
					self.bed:ClearAllChildren()
				end
			end)
		end
		return
	end
	if self.id ~= round.id then
		self.id = round.id
		self.held = nil
		self.bed:ClearAllChildren()
		local cam = Instance.new("Camera")
		cam.Parent = self.bed
		cam.CFrame = CFrame.lookAt(Vector3.yAxis * 14, Vector3.zero, -Vector3.zAxis)
		cam.FieldOfView = math.deg(2 * math.atan(3.52 / 28))
		self.bed.CurrentCamera = cam
		local _model, items, key, kind = assembly.assemble(round, self.bed, CFrame.identity, 1)
		self.items = items
		self.title.Text = key
			.. "   •   Pick healthy "
			.. ({ Head = "clovers", Bell = "bells", Petal = "petals", Leaf = "leaves" })[kind]
		local mat = b.SprigModels:FindFirstChild("PreparationMat")
		if mat then
			mat:Clone().Parent = self.bed
		end
		local dish = b.SprigModels:FindFirstChild("CollectionDish")
		if dish then
			local m = dish:Clone()
			m:ScaleTo(0.59)
			m:PivotTo(CFrame.new(-2.15, 0.05, 1.23))
			m.Parent = self.bed
		end
		self.frame.Visible = true
	end
	self.status.Text = string.format(
		"%d / %d healthy     •     %d damaged picked",
		round.collected,
		round.goal,
		round.mistakes
	)
	for i, picked in round.picked do
		if picked then
			self:remove(i)
		end
	end
end
return Panel
