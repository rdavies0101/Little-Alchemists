--!strict
-- Shared potion posts. The server verifies proximity and ownership.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Recipes = require(ReplicatedStorage.Shared.Brewing.Recipes)

local Network = require(script.Parent.Network)
local PotionService = require(script.Parent.PotionService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local DispenserService = {}

local MAX_VERTICAL_REACH = 6

local MAX_LOADOUT = 12 -- doses per load-out request (above any satchel size)
local function isNear(player: Player, marker: BasePart): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return false
	end
	local delta = root.Position - marker.Position
	return Vector2.new(delta.X, delta.Z).Magnitude <= Config.Dispensers.InteractRange
		and math.abs(delta.Y) <= MAX_VERTICAL_REACH
end

local function nearby(player: Player): boolean
 local folder=workspace:FindFirstChild("Dispensers")
 if not folder then return false end
 for _,post in folder:GetChildren() do
  local marker=post:FindFirstChild("Interact")
  if marker and marker:IsA("BasePart") and isNear(player,marker) then
   local prompt=marker:FindFirstChild("Dispenser")
   if prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled then return true end
  end
 end
 return false
end

-- Load out: a list of recipe ids, one entry per dose, taken in order into the
-- satchel from this player's stock. Allowed at any dispenser.
local function loadOut(player: Player, list: unknown)
	if typeof(list) ~= "table" or player.Parent ~= Players then
		return
	end
	if not RateLimiter.allow(player, "loadout", 1, 2) then
		return
	end
	if not nearby(player) then return end
 local ids: { string } = {}
	for i, id in list :: { unknown } do
		if typeof(i) ~= "number" or typeof(id) ~= "string" or not Recipes.byId[id] then
			return
		end
		table.insert(ids, id)
		if #ids > MAX_LOADOUT then
			return
		end
	end
	-- Stops at the first dose that doesn't fit (full satchel or out of stock).
	for _, id in ids do
		local item = PotionService.pickup(player, id)
		if not item then
			break
		end
	end
end

function DispenserService.init()
	Network.get("PotionAction").OnServerEvent
		:Connect(function(player: Player, verb: unknown, arg: unknown)
			if verb == "returnDose" then
                local cfg=Config.Dispensers
                if typeof(arg)=="string" and Recipes.byId[arg] and player.Parent==Players
                    and RateLimiter.allow(player,"dispenser",cfg.ActionsPerSecond,cfg.ActionBurst)
                    and nearby(player) then
                    PotionService.putBack(player,arg)
                end
            elseif verb == "loadout" then
                loadOut(player,arg)
            end
        end)
end

function DispenserService.start()
 -- Physical posts and their prompts live in Workspace.Dispensers.
end

return DispenserService