-- Coordinates in board studs. Each path follows the seam as it sits after the previous cut.
local function piece(name,x,y,z,w,h,d)
 return {name=name,position={x,y,z},size={w,h,d}}
end
local function cut(action,points,offsets)
 return {action=action,points=points,offsets=offsets,phase="main",extract={},cutSeam=false}
end
local function set(rarity,yaw,pieces,steps)
 return {rarity=rarity,initialPose="main",poses={main={offset={0,0,0},yaw=yaw,pitch=0}},pieces=pieces,steps=steps}
end
return {
 Emberroot=set("Uncommon",-21,{
  piece("Crown",-1.13,.47,0,.62,.68,1.12),
  piece("Shoulder",-.49,.46,0,.66,.92,.92),
  piece("Heart",.19,.46,0,.7,.8,.8),
  piece("Tip",.97,.46,0,.86,.6,.6),
  piece("Shoot",.16,.45,.79,.43,.43,.78)
 },{
  cut("Trim the crown",{{-.82,.48,-.45},{-.82,.9,0},{-.82,.48,.45}},{Crown={-.18,0,-.13}}),
  cut("Snip the shoot",{{-.09,.49,.39},{.14,.64,.39},{.39,.49,.39}},{Shoot={.15,0,.29}}),
  cut("Slice the shoulder",{{-.16,.48,-.46},{-.16,.92,0},{-.16,.48,.46}},{Shoulder={-.13,0,0},Crown={-.08,0,0}}),
  cut("Cut off the tip",{{.54,.46,.4},{.54,.86,0},{.54,.46,-.4}},{Tip={.18,0,.04}})
 }),
 RainwillowBark=set("Common",13,{
  piece("UpperLeft",-.91,.19,-.34,.98,.32,.68),
  piece("UpperRight",.49,.19,-.34,1.82,.32,.68),
  piece("LowerLeft",-.49,.19,.34,1.82,.32,.68),
  piece("LowerRight",.91,.19,.34,.98,.32,.68)
 },{
  cut("Split along the grain",{{-1.4,.35,0},{0,.35,0},{1.4,.35,0}},{UpperLeft={0,0,-.14},UpperRight={0,0,-.14},LowerLeft={0,0,.14},LowerRight={0,0,.14}}),
  cut("Trim the upper strip",{{-.42,.28,-.82},{-.42,.36,-.48},{-.42,.36,-.14}},{UpperLeft={-.18,0,0}}),
  cut("Trim the lower strip",{{.42,.36,.14},{.42,.36,.48},{.42,.28,.82}},{LowerRight={.18,0,0}})
 })
}