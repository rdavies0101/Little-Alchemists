--!strict
-- Little Alchemists server entry point. Two-phase bootstrap: init() every
-- module in Systems, then start() them all.

local Systems = script:FindFirstChild("Systems")

local loaded: { [string]: any } = {}
if Systems then
	for _, child in Systems:GetChildren() do
		if child:IsA("ModuleScript") then
			-- One broken system must not stop the others from starting.
			local ok, module = pcall(require :: any, child)
			if ok then
				loaded[child.Name] = module
			else
				warn(`[Little Alchemists] could not load {child.Name}: {module}`)
			end
		end
	end
end

for _, system in loaded do
	if typeof(system.init) == "function" then
		local ok, err = pcall(system.init)
		if not ok then
			warn(`[Little Alchemists] init failed: {err}`)
		end
	end
end

for _, system in loaded do
	if typeof(system.start) == "function" then
		task.spawn(system.start)
	end
end

print("[Little Alchemists] server started")
