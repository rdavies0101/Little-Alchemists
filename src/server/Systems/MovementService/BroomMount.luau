-- Little Alchemists | BroomMount V3 (classic mesh fitting)
-- Visual fitting only. No flight, entitlement, purchase, or movement authority.
local BroomMount = {}
local POINTS = {
    SeatContact = Vector3.new(0, .26, .10),
    LeftGrip = Vector3.new(-.10, .61, -1.55),
    RightGrip = Vector3.new(.10, .47, -1.10),
    LeftFoot = Vector3.new(-.66, -.67, .30),
    RightFoot = Vector3.new(.66, -.67, .30),
    LeftElbowPole = Vector3.new(-1.7, 1.05, -.36),
    RightElbowPole = Vector3.new(1.7, 1.05, -.36),
    LeftKneePole = Vector3.new(-1.15, .20, -1.55),
    RightKneePole = Vector3.new(1.15, .20, -1.55),
    TrailLeft = Vector3.new(-.37, -.37, 3.75),
    TrailRight = Vector3.new(.37, -.37, 3.75),
}
local BOUNDS_CENTER = Vector3.new(-.00460753, .00195528, .41731213)
local BOUNDS_SIZE = Vector3.new(1.48115637, 1.88605543, 7.55462426)
local NEW_BOUNDS_CENTER = Vector3.new(0.02491260, -0.14906055, 0.40718758)
local NEW_BOUNDS_SIZE = Vector3.new(1.61203122, 2.18808711, 7.53437495)
local function attachment(root, name)
    local a = root:FindFirstChild(name)
    assert(a and a:IsA('Attachment'), 'Missing attachment: '..name)
    return a
end
function BroomMount.CreateTargets(root)
    assert(root:IsA('BasePart'), 'Pass a BasePart at the broom datum')
    for name, position in pairs(POINTS) do
        local a = root:FindFirstChild(name)
        if not a then
            a = Instance.new('Attachment')
            a.Name = name
            a.Position = position
            a.Parent = root
        else
            assert(a:IsA('Attachment'), name..' must be an Attachment')
        end
    end
end
-- For a single correctly oriented GLB MeshPart whose CFrame is the bounds centre.
-- For other import configurations manually create an invisible BasePart at the perch
-- datum with LookVector pointing toward the handle tip; then call CreateTargets.
function BroomMount.CreatePreviewRoot(mesh)
    assert(mesh:IsA('MeshPart'), 'Select the imported ClassicBroom MeshPart')
    local oldDistance = (mesh.Size - BOUNDS_SIZE).Magnitude
    local newDistance = (mesh.Size - NEW_BOUNDS_SIZE).Magnitude
    local center = newDistance < oldDistance and NEW_BOUNDS_CENTER or BOUNDS_CENTER
    assert(math.min(oldDistance, newDistance) < .12,
        'Check import scale and axes. Expected Classic V3 Size '..tostring(NEW_BOUNDS_SIZE))
    local root = Instance.new('Part')
    root.Name = 'BroomMountRoot'
    root.Size = Vector3.new(.2,.2,.2)
    root.CFrame = mesh.CFrame * CFrame.new(-center)
    root.Transparency = 1
    root.Anchored = true
    root.CanCollide = false
    root.CanTouch = false
    root.CanQuery = false
    root.Parent = mesh.Parent
    mesh.Anchored = true
    mesh.CanCollide = false
    mesh.CanTouch = false
    BroomMount.CreateTargets(root)
    return root
end
-- Add the visual pose to a character already positioned by the game mount system.
-- Call once per rider; invoke returned cleanup function on dismount.
function BroomMount.ApplyPose(character, root, options)
    options = options or {}
    local hum = assert(character:FindFirstChildOfClass('Humanoid'), 'No Humanoid')
    assert(hum.RigType == Enum.HumanoidRigType.R15, 'R15 only in V1')
    local definitions = {
        {'LeftUpperArm','LeftHand','LeftGrip','LeftElbowPole'},
        {'RightUpperArm','RightHand','RightGrip','RightElbowPole'},
        {'LeftUpperLeg','LeftFoot','LeftFoot','LeftKneePole'},
        {'RightUpperLeg','RightFoot','RightFoot','RightKneePole'},
    }
    for _,d in ipairs(definitions) do
        assert(character:FindFirstChild(d[1]) and character:FindFirstChild(d[2]), 'Missing R15 limb '..d[1])
        attachment(root,d[3]); attachment(root,d[4])
    end
    assert(not hum:FindFirstChild('LA_BroomIK_LeftHand'), 'Broom pose already applied')
    local controls = {}
    local cleaned = false
    for i,d in ipairs(definitions) do
        local ik = Instance.new('IKControl')
        ik.Name = 'LA_BroomIK_'..d[2]
        ik.Type = Enum.IKControlType.Position
        ik.ChainRoot = character[d[1]]
        ik.EndEffector = character[d[2]]
        ik.Target = attachment(root,d[3])
        ik.Pole = attachment(root,d[4])
        ik.Priority = 10+i
        ik.SmoothTime = .08
        ik.Weight = 1
        ik.Parent = hum
        table.insert(controls,ik)
    end
    local function cleanup()
        if cleaned then return end
        cleaned = true
        for _,ik in ipairs(controls) do ik:Destroy() end
        
    end
    return cleanup, controls
end
-- Diagnostic only; report actual effector centre miss after the animator settles.
function BroomMount.MeasureFit(controls)
    local report = {}
    for _,ik in ipairs(controls) do
        if ik.Parent and ik.EndEffector:IsA('BasePart') and ik.Target:IsA('Attachment') then
            report[ik.Name] = (ik.EndEffector.Position - ik.Target.WorldPosition).Magnitude
        end
    end
    return report
end
-- STATIC FIT TEST: use an R15 Rig Builder dummy in Play mode, not a live player.
-- Keep this separate from the eventual movement/mount controller.
function BroomMount.MountPreview(character, root, options)
    options = options or {}
    local hrp = assert(character:FindFirstChild('HumanoidRootPart'), 'Missing HumanoidRootPart')
    local lower = assert(character:FindFirstChild('LowerTorso'), 'R15 only')
    local hum = assert(character:FindFirstChildOfClass('Humanoid'), 'Missing Humanoid')
    assert(hum.RigType == Enum.HumanoidRigType.R15,'R15 only')
    BroomMount.CreateTargets(root)
    local oldPivot, oldAnchor, oldSit = character:GetPivot(),hrp.Anchored,hum.Sit
    local animate = character:FindFirstChild('Animate')
    local oldDisabled
    if animate and animate:IsA('BaseScript') then oldDisabled=animate.Disabled; animate.Disabled=true end
    local animator=hum:FindFirstChildOfClass('Animator')
    if animator then for _,track in ipairs(animator:GetPlayingAnimationTracks()) do track:Stop(0) end end
    -- Infer hip/perch height from standing lower-torso geometry; refine via options.
    local lowerBottom = hrp.CFrame:PointToObjectSpace(lower.CFrame:PointToWorldSpace(Vector3.new(0,-lower.Size.Y/2,0)))
    local seat = attachment(root,'SeatContact').Position
    local offset = Vector3.new(0, seat.Y-lowerBottom.Y+(options.HeightOffset or .03), seat.Z+(options.ForeAftOffset or 0))
    local desired = root.CFrame * CFrame.new(offset)
    local pivotToRoot = character:GetPivot():ToObjectSpace(hrp.CFrame)
    hrp.Anchored=true
    character:PivotTo(desired * pivotToRoot:Inverse())
    local ok, stopPose, controls = pcall(BroomMount.ApplyPose,character,root,options)
    local function restore()
        if character.Parent then character:PivotTo(oldPivot) end
        if hrp.Parent then hrp.Anchored=oldAnchor end
        if hum.Parent then hum.Sit=oldSit end
        if oldDisabled~=nil and animate.Parent then animate.Disabled=oldDisabled end
    end
    if not ok then restore(); error(stopPose) end
    local function cleanup() stopPose(); restore() end
    return cleanup, controls
end
function BroomMount.CreateTrail(root, options)
    options = options or {}
    BroomMount.CreateTargets(root)
    local old = root:FindFirstChild('BroomCosmeticTrail')
    if old then old:Destroy() end
    local trail = Instance.new('Trail')
    trail.Name = 'BroomCosmeticTrail'
    trail.Attachment0 = attachment(root,'TrailLeft')
    trail.Attachment1 = attachment(root,'TrailRight')
    trail.Color = options.Color or ColorSequence.new(Color3.fromRGB(255,224,155),Color3.fromRGB(187,142,74))
    trail.Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0,.32),NumberSequenceKeypoint.new(1,1)})
    trail.Lifetime = options.Lifetime or .28
    trail.MinLength = .08
    trail.LightEmission = .35
    trail.Enabled = false -- mount controller enables only while moving
    if options.Texture then trail.Texture=options.Texture end
    trail.Parent = root
    return trail
end
return BroomMount