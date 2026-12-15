-- Little Alchemists: visual-only client animation library. No timing, input or score authority.
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local M = {}
local active = setmetatable({}, {__mode = "k"})
local function valid(obj)
    return typeof(obj) == "Instance" and (obj:IsA("Model") or obj:IsA("BasePart")) and obj.Parent ~= nil
end
local function pose(obj, cf)
    if valid(obj) then obj:PivotTo(cf) end
end
local function ease(t) return t*t*(3-2*t) end
local function clamp(t) return math.clamp(t,0,1) end
local function call(fn, ...)
    if fn then
        local ok, err = pcall(fn, ...)
        if not ok then warn("PrepVisuals callback: " .. tostring(err)) end
    end
end
-- Cancel restores the captured base pose by default. Pass false to keep current pose.
function M.Stop(obj, restore)
    local cancel = active[obj]
    if cancel then cancel(restore ~= false) end
end
local function play(obj, duration, base, update, done, restoreOnFinish)
    assert(valid(obj), "Expected a parented Model or BasePart")
    M.Stop(obj)
    base = base or obj:GetPivot()
    duration = math.max(duration or .3,.03)
    local conn, cancelled, elapsed = nil, false, 0
    local function cancel(restore)
        if cancelled then return end
        cancelled = true
        if conn then conn:Disconnect() end
        if active[obj] == cancel then active[obj] = nil end
        if restore ~= false then pose(obj,base) end
    end
    active[obj] = cancel
    conn = RunService.Heartbeat:Connect(function(dt)
        if not valid(obj) then cancel(false); return end
        elapsed += dt
        local t = clamp(elapsed/duration)
        update(t,base)
        if cancelled then return end
        if t >= 1 then
            cancel(restoreOnFinish ~= false)
            call(done,obj)
        end
    end)
    return cancel
end
-- Rest pose must be the original leaf/root CFrame, not last frame's pivot.
function M.SetBend(leaf, rest, amount, angle)
    M.Stop(leaf,false)
    amount = math.clamp(amount or 0,-1,1)
    pose(leaf,rest*CFrame.Angles(math.rad(28)*amount,0,math.rad(angle or 10)*amount))
end
function M.PlayLeafWobble(leaf, opt)
    opt = opt or {}
    return play(leaf,opt.duration or .28,opt.rest,function(t,b)
        pose(leaf,b*CFrame.Angles(math.rad(12)*math.sin(t*math.pi*3)*(1-t),0,math.rad(6)*math.sin(t*math.pi*3)*(1-t)))
    end,opt.onFinished)
end
function M.StartIdleSway(obj,opt)
    opt=opt or {};assert(valid(obj),"Expected a parented plant")
    M.Stop(obj);local b=opt.rest or obj:GetPivot();local elapsed=0;local conn;local stopped=false
    local function cancel(restore)
        if stopped then return end;stopped=true
        if conn then conn:Disconnect() end
        if active[obj]==cancel then active[obj]=nil end
        if restore~=false then pose(obj,b) end
    end
    active[obj]=cancel
    conn=RunService.Heartbeat:Connect(function(dt)
        if not valid(obj) then cancel(false);return end
        elapsed += dt
        local s=elapsed*(opt.speed or 1.8)+(opt.phase or 0)
        local a=math.rad(opt.degrees or 3)
        pose(obj,b*CFrame.Angles(a*math.sin(s),0,a*.55*math.cos(s*.83)))
    end)
    return cancel
end
function M.PlayRecoil(obj,opt)
    opt=opt or {}
    return play(obj,opt.duration or .36,opt.rest,function(t,b)
        local a=math.sin(t*math.pi*4)*math.exp(-5*t)
        pose(obj,b*CFrame.Angles(math.rad(12)*a,0,math.rad(-7)*a))
    end,opt.onFinished)
end
-- Successful pluck is an already-decided visual event. Callback at detachment, not scoring.
-- Move a separate leaf instance. Keep it parented until onFinished. Optional destination CFrame.
function M.PlayPluck(leaf,opt)
    opt=opt or {};M.Stop(leaf,false)
    local base=opt.rest or leaf:GetPivot()
    local bend=base*CFrame.Angles(math.rad(-26),0,math.rad(12))*CFrame.new(0,.08,.10)
    local dest=opt.destination or (base*CFrame.new(.25,.65,.65)*CFrame.Angles(0,0,math.rad(65)))
    local fired=false
    return play(leaf,opt.duration or .48,base,function(t,b)
        if t<.32 then pose(leaf,b:Lerp(bend,ease(t/.32))) else
            if not fired then fired=true;call(opt.onDetach,leaf) end
            local u=clamp((t-.32)/.68)
            local arc=Vector3.new(0,math.sin(u*math.pi)*.28,0)
            pose(leaf,bend:Lerp(dest,ease(u))+arc)
        end
    end,opt.onFinished,false)
end
function M.PlayBadPull(leaf,opt)
    opt=opt or {}
    return play(leaf,opt.duration or .34,opt.rest,function(t,b)
        local wobble=math.sin(t*math.pi*5)*(1-t)
        pose(leaf,b*CFrame.Angles(math.rad(-18)*math.sin(math.pi*t),0,math.rad(10)*wobble))
    end,opt.onFinished)
end
-- Contact pose = knife edge at board height; knife model local +X points toward tip.
-- Strike callback fires once at visual contact. Timing/scoring must already be determined by caller.
function M.PlayChop(knife,opt)
    opt=opt or {};local fired=false
    local contact=opt.contact or knife:GetPivot()
    local lift=opt.lift or .65
    local raised=contact*CFrame.new(0,lift,0)*CFrame.Angles(0,0,math.rad(24))
    return play(knife,opt.duration or .32,contact,function(t,b)
        local cf
        if t<.27 then cf=b:Lerp(raised,ease(t/.27))
        elseif t<.49 then cf=raised:Lerp(b,ease((t-.27)/.22))
        else
            if not fired then fired=true;pose(knife,b);call(opt.onContact,knife) end
            cf=b*CFrame.new(0,math.sin((t-.49)/.51*math.pi)*.10,0)
        end
        pose(knife,cf)
    end,opt.onFinished)
end
-- Supply independent fragment instances and optional target CFrames. No physics / no score effects.
function M.PlayScatter(fragments,opt)
    opt=opt or {};local handles={};local rng=Random.new(opt.seed or 721)
    for i,fragment in ipairs(fragments) do
        if valid(fragment) then
            local b=fragment:GetPivot();local a=rng:NextNumber(0,math.pi*2)
            local distance=rng:NextNumber(.06,opt.distance or .32)
            local target=(opt.targets and opt.targets[i]) or (b+Vector3.new(math.cos(a)*distance,0,math.sin(a)*distance))*CFrame.Angles(0,rng:NextNumber(-1,1),0)
            handles[#handles+1]=play(fragment,opt.duration or .25,b,function(t,rest)
                pose(fragment,rest:Lerp(target,ease(t))+Vector3.new(0,math.sin(t*math.pi)*.13,0))
            end,nil,false)
        end
    end
    return function(restore) for _,cancel in ipairs(handles) do cancel(restore) end end
end
-- Native geometry feedback. Optional uploaded texture IDs enhance it, never required.
local colors={Perfect=Color3.fromRGB(255,211,105),Good=Color3.fromRGB(150,215,145),Miss=Color3.fromRGB(193,155,122),Damage=Color3.fromRGB(206,138,119)}
function M.EmitFeedback(parent,position,quality,opt)
    opt=opt or {};local color=colors[quality] or colors.Good
    local root=Instance.new("Part");root.Name="PrepVisualFeedback";root.Size=Vector3.new(.05,.05,.05);root.Transparency=1
    root.Anchored=true;root.CanCollide=false;root.CanQuery=false;root.CanTouch=false;root.CFrame=CFrame.new(position);root.Parent=parent
    local rng=Random.new(opt.seed or 27);local n=quality=="Perfect" and 8 or quality=="Good" and 5 or 3
    for i=1,n do
        local p=Instance.new("Part");p.Name="Spark";p.Shape=Enum.PartType.Ball;p.Size=Vector3.new(.065,.065,.065)
        p.Color=color;p.Material=Enum.Material.Neon;p.Anchored=true;p.CanCollide=false;p.CanQuery=false;p.CanTouch=false;p.Position=position;p.Parent=root
        local a=i*math.pi*2/n;local target=position+Vector3.new(math.cos(a)*.28,rng:NextNumber(.18,.53),math.sin(a)*.28)
        TweenService:Create(p,TweenInfo.new(.34,Enum.EasingStyle.Quad,Enum.EasingDirection.Out),{Position=target,Transparency=1,Size=Vector3.new(.02,.02,.02)}):Play()
    end
    if opt.textureId then
        local attachment=Instance.new("Attachment");attachment.Parent=root
        local e=Instance.new("ParticleEmitter");e.Texture=opt.textureId;e.Color=ColorSequence.new(color);e.Rate=0;e.Lifetime=NumberRange.new(.22,.4)
        e.Speed=NumberRange.new(.4,1.2);e.SpreadAngle=Vector2.new(80,80);e.LightEmission=.5;e.Size=NumberSequence.new(.13,0);e.Parent=attachment;e:Emit(n)
    end
    Debris:AddItem(root,.8)
end
return M
