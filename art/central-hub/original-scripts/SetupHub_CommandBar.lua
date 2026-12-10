-- Run in Studio EDIT mode with the imported LA_CentralHub model selected.
-- Assumes upright Y axis, original orientation and unmirrored geometry.
local Selection = game:GetService('Selection')
local hub = Selection:Get()[1]
assert(hub and hub:IsA('Model'), 'Select the imported hub Model first')
local function find(name)
    local obj = hub:FindFirstChild(name, true)
    assert(obj and obj:IsA('BasePart'), 'Missing MeshPart: '..name..' (rename imported nodes to match)')
    return obj
end
local foundation = find('Foundation')
local crystal = find('FX_Crystal')
local liquid = find('FX_Liquid')
for _, name in ipairs({'FX_OrbitRing1','FX_OrbitRing2','FX_Shard1','FX_Shard2','FX_Shard3'}) do find(name) end
local scale = math.max(foundation.Size.X, foundation.Size.Z)/58
assert(math.abs(scale-1)<0.03, 'Scale entire model so Foundation diameter is 58 studs before setup')
assert(math.abs(foundation.Size.Y-4.52)<0.12, 'Foundation must be upright (Y up)')
local origin = Vector3.new(foundation.Position.X, foundation.Position.Y+2.14, foundation.Position.Z)
-- Foundation extent -4.4 to +0.12; its midpoint is -2.14.
hub.Name = 'LA_CentralHub'
hub:SetAttribute('LAHub', true)
local old=hub:FindFirstChild('HubCollision'); if old then old:Destroy() end
local oldMarkers=hub:FindFirstChild('HubMarkers'); if oldMarkers then oldMarkers:Destroy() end
for _, p in ipairs(hub:GetDescendants()) do
    if p:IsA('BasePart') then
        p.Anchored=true; p.CanCollide=false; p.CanTouch=false; p.CanQuery=true
    end
end
local collision=Instance.new('Folder'); collision.Name='HubCollision'; collision.Parent=hub
local markers=Instance.new('Folder'); markers.Name='HubMarkers'; markers.Parent=hub
local function collider(name, pos, size, cylinder)
    local p=Instance.new('Part'); p.Name=name; p.Anchored=true; p.Transparency=1; p.CanTouch=false; p.CastShadow=false
    if cylinder then p.Shape=Enum.PartType.Cylinder; p.Size=Vector3.new(size.Y,size.X,size.Z); p.CFrame=CFrame.new(origin+pos)*CFrame.Angles(0,0,math.pi/2)
    else p.Size=size; p.Position=origin+pos end
    p.Parent=collision; return p
end
-- Walkable annulus: never put a full cylinder across the recessed pit.
-- Terrain or existing plaza floor must be cut away separately beneath the pit.
collider('PitFloor',Vector3.new(0,-3.64,0),Vector3.new(30.4,1.52,30.4),true)
for i=0,71 do
    local a=i*2*math.pi/72
    local p=collider('WalkRing_'..i,Vector3.new(21.75*math.cos(a),-1.38,21.75*math.sin(a)),Vector3.new(13.5,3,2.52),false)
    p.CFrame*=CFrame.Angles(0,-a,0)
end
for i=0,5 do
    local a=math.pi/6+i*math.pi/3
    for j=0,4 do
        local r=11.3+(j+.5)*.8
        local h=(j+1)*.6
        local p=collider('PitStep_'..i..'_'..j,Vector3.new(r*math.cos(a),-2.88+h/2,r*math.sin(a)),Vector3.new(.8,h,8),false)
        p.CFrame*=CFrame.Angles(0,-a,0)
    end
end
collider('Dais',Vector3.new(0,-2.46,0),Vector3.new(16.8,.84,16.8),true)
collider('Cauldron',Vector3.new(0,.35,0),Vector3.new(9.4,4.75,9.4),true)
for i=0,5 do
    local a=i*math.pi/3
    local p=collider('Pillar_'..(i+1),Vector3.new(23*math.cos(a),7.4,23*math.sin(a)),Vector3.new(3.5,14.8,3.5),false)
    p.CFrame*=CFrame.Angles(0,-a,0)
    local b=a+math.pi/6
    local marker=Instance.new('Part'); marker.Name='GrandBrewApproach_'..(i+1); marker.Size=Vector3.new(1,1,1); marker.Anchored=true; marker.CanCollide=false; marker.CanTouch=false; marker.CanQuery=false; marker.Transparency=1
    local location=origin+Vector3.new(10.5*math.cos(b),-2.84,10.5*math.sin(b)); marker.CFrame=CFrame.lookAt(location,Vector3.new(origin.X,location.Y,origin.Z)); marker.Parent=markers
end
local function light(part,name,color,range,brightness)
    local obj=part:FindFirstChild(name) or Instance.new('PointLight'); obj.Name=name; obj.Color=color; obj.Range=range; obj.Brightness=brightness; obj.Shadows=false; obj.Parent=part
end
local function particles(part,name,color,rate,life,speed,size)
    local obj=part:FindFirstChild(name) or Instance.new('ParticleEmitter'); obj.Name=name; obj.Color=ColorSequence.new(color); obj.Rate=rate; obj.Lifetime=NumberRange.new(life,life*1.4); obj.Speed=NumberRange.new(speed,speed*1.3); obj.SpreadAngle=Vector2.new(20,20); obj.LightEmission=.85; obj.Size=NumberSequence.new({NumberSequenceKeypoint.new(0,size),NumberSequenceKeypoint.new(1,0)}); obj.Transparency=NumberSequence.new({NumberSequenceKeypoint.new(0,.25),NumberSequenceKeypoint.new(1,1)}); obj.Parent=part
end
crystal.Material=Enum.Material.Neon; liquid.Material=Enum.Material.Neon
light(crystal,'CrystalLight',Color3.fromRGB(181,99,255),32,2)
light(liquid,'BrewLight',Color3.fromRGB(190,78,255),18,2)
particles(crystal,'CrystalMotes',Color3.fromRGB(215,146,255),4,3,.6,.3)
particles(liquid,'BrewMotes',Color3.fromRGB(224,145,255),9,2,1.6,.5)
-- A single subtle vertical beacon; cosmetic only, not a gameplay marker.
local anchor=Instance.new('Part'); anchor.Name='BeaconAnchor'; anchor.Anchored=true; anchor.CanCollide=false; anchor.CanQuery=false; anchor.CanTouch=false; anchor.Transparency=1; anchor.Size=Vector3.one; anchor.Position=origin+Vector3.new(0,66,0); anchor.Parent=markers
local low=Instance.new('Attachment'); low.Parent=anchor
local high=Instance.new('Attachment'); high.Position=Vector3.new(0,28,0); high.Parent=anchor
local beam=Instance.new('Beam'); beam.Name='Beacon'; beam.Attachment0=low; beam.Attachment1=high; beam.FaceCamera=true; beam.Width0=2.2; beam.Width1=.3; beam.Color=ColorSequence.new(Color3.fromRGB(192,108,255)); beam.Transparency=NumberSequence.new({NumberSequenceKeypoint.new(0,.68),NumberSequenceKeypoint.new(1,1)}); beam.LightEmission=1; beam.Parent=anchor
print('V2 hub setup complete. Ensure the central pit is cleared of terrain/old plaza geometry; test all six stairways. Add HubAnimation.client.lua to StarterPlayerScripts.')
