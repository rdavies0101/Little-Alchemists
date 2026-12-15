-- Scales every character to fit the town kit (doors ~4.3 studs).
local SCALE = workspace:GetAttribute("CharacterScale") or 0.75
local Players = game:GetService("Players")
local function onCharacter(char)
	local hum = char:WaitForChild("Humanoid")
	if not char:IsDescendantOf(workspace) then
		char.AncestryChanged:Wait()
	end
	task.wait()
	char:ScaleTo(SCALE)
	hum.UseJumpPower = false
	hum.JumpHeight = 7.2 * SCALE
end
Players.PlayerAdded:Connect(function(p)
	p.CharacterAdded:Connect(onCharacter)
	if p.Character then
		onCharacter(p.Character)
	end
end)
for _, p in Players:GetPlayers() do
	p.CharacterAdded:Connect(onCharacter)
	if p.Character then
		task.spawn(onCharacter, p.Character)
	end
end
