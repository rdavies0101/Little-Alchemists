-- LocalScript in StarterPlayer > StarterPlayerScripts. Cosmetic animation only.
-- The model must be named LA_CentralHub by SetupHub_CommandBar.lua.
local RunService=game:GetService('RunService')
local hub=workspace:WaitForChild('LA_CentralHub',30)
if not hub then return end
local function get(name) return hub:FindFirstChild(name,true) end
local f=get('Foundation'); if not f then return end
local center=Vector3.new(f.Position.X,0,f.Position.Z)
local items={}
local function add(name, speed, bob, phase)
    local p=get(name); if p and p:IsA('BasePart') then table.insert(items,{part=p,base=p.CFrame,speed=speed,bob=bob,phase=phase}) end
end
add('FX_Crystal',.30,.55,0)
add('FX_OrbitRing1',.25,.55,0)
add('FX_OrbitRing2',-.19,.55,0)
for i=1,3 do add('FX_Shard'..i,.20,.7,i*2.1) end
local tick=0; local elapsed=0
RunService.RenderStepped:Connect(function(dt)
    elapsed+=dt; tick+=dt
    local cam=workspace.CurrentCamera
    if not cam or (cam.CFrame.Position-f.Position).Magnitude>450 or tick<1/30 then return end
    tick=0
    for _,v in ipairs(items) do
        if v.part.Parent then
            local pivot=Vector3.new(center.X,v.base.Position.Y,center.Z)
            v.part.CFrame=CFrame.new(pivot+Vector3.new(0,math.sin(elapsed*1.2+v.phase)*v.bob,0))*CFrame.Angles(0,elapsed*v.speed,0)*CFrame.new(-pivot)*v.base
        end
    end
end)
