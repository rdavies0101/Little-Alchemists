-- Visual layout planner. Call on server for authoritative round state.
-- The existing controller still owns scoring, time, input and progression.
local M = {}
local damage = {"Wilted", "Spotted", "Torn"}
local function shuffle(t, rng)
    for i = #t, 2, -1 do
        local j = rng:NextInteger(1, i)
        t[i], t[j] = t[j], t[i]
    end
end
local function mask(slots)
    local out = {}
    for i, s in ipairs(slots) do out[i] = s.state == "Healthy" and "1" or "0" end
    return table.concat(out)
end
function M.generate(layout, rng, options)
    options = options or {}
    rng = rng or Random.new()
    local n = #layout.slots
    local target = options.requiredHealthy or layout.requiredHealthy
    local good = options.healthyCount or target
    assert(n == layout.total and target >= 1 and target <= good and good <= n and target % 1 == 0 and good % 1 == 0, "Invalid harvest counts")
    local order = {}
    for i = 1, n do order[i] = i end
    shuffle(order, rng)
    local isGood = {}
    for i = 1, good do isGood[order[i]] = true end
    local slots = {}
    for i, s in ipairs(layout.slots) do
        slots[i] = {id=s.id, position={s.position[1],s.position[2],s.position[3]}, yawDegrees=s.yawDegrees, scale=s.scale, state=isGood[i] and "Healthy" or damage[rng:NextInteger(1,#damage)]}
    end
    -- Avoid the same healthy positions twice in a row, if possible.
    if options.previousMask == mask(slots) and good < n then
        local a = order[rng:NextInteger(1,good)]
        local b = order[rng:NextInteger(good+1,n)]
        slots[a].state, slots[b].state = slots[b].state, slots[a].state
    end
    return {slots=slots, mask=mask(slots), requiredHealthy=target, healthyCount=good, total=n,
        pieceType=layout.pieceType, rarity=layout.rarity,
        yawDegrees=options.allowHalfTurn and rng:NextInteger(0,1)*180 or 0,
        proposedSeconds=layout.proposedSeconds}
end
-- templates = {Stem=Model, Healthy=Model, Wilted=Model, Spotted=Model, Torn=Model}
-- All template pivots must be calibrated to V2 authored origins. Do not use preview assemblies.
-- Returns lookup for the existing controller; do not replicate this table to clients.
function M.assemble(plan, templates, origin, parent, scale)
    scale = scale or 1
    assert(scale > 0, "Invalid scale")
    local root = Instance.new("Model")
    root.Name = "Sprig"
    local frame = origin * CFrame.Angles(0, math.rad(plan.yawDegrees), 0)
    local function place(template, name, cf, factor, selectable)
        assert(template and template:IsA("Model"), "Expected calibrated model for " .. name)
        local m = template:Clone()
        m.Name = name
        m:ScaleTo(template:GetScale()*factor)
        m:PivotTo(cf)
        for _, p in ipairs(m:GetDescendants()) do
            if p:IsA("BasePart") then
                p.Anchored = true
                p.CanCollide = false
                p.CanTouch = false
                p.CanQuery = selectable
            end
        end
        m.Parent = root
        return m
    end
    local lookup = {}
    local ok, err = pcall(function()
        place(templates.Stem, "Stem", frame, scale, false)
        for _, s in ipairs(plan.slots) do
            local p = s.position
            local cf = frame * CFrame.new(p[1]*scale,p[2]*scale,p[3]*scale) * CFrame.Angles(0,math.rad(s.yawDegrees),0)
            local model = place(templates[s.state], s.id, cf, scale*s.scale, true)
            lookup[s.id] = {model=model, state=s.state, rest=cf}
        end
    end)
    if not ok then root:Destroy(); error(err) end
    root.WorldPivot = frame
    root.Parent = parent
    return root, lookup
end
return M

