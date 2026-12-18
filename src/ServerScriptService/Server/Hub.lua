local Hub = {}
local ORIGIN = Vector3.new(0, 50, 0)
local HALL_HW = 62
local HALL_Z_S = -92
local HALL_Z_N = 112
local FLOOR_Y = ORIGIN.Y
local CEIL_Y = ORIGIN.Y + 74
local WALL_T = 6
Hub.points = {
spawn = Vector3.new(ORIGIN.X, FLOOR_Y + 5, ORIGIN.Z + HALL_Z_S + 12),
heroSelect = Vector3.new(ORIGIN.X - 34, FLOOR_Y, ORIGIN.Z - 40),
forge = Vector3.new(ORIGIN.X + 30, FLOOR_Y, ORIGIN.Z - 40),
dungeonEntry = Vector3.new(ORIGIN.X, FLOOR_Y, ORIGIN.Z + 6),
}
function Hub.spawnCFrame(): CFrame
return CFrame.lookAt(Hub.points.spawn, Hub.points.spawn + Vector3.new(0, 0, 1))
end
local function part(props): BasePart
local p = Instance.new("Part")
p.Anchored = true
p.CanCollide = true
for k, v in props do
(p :: any)[k] = v
end
return p
end
local function wedge(props): BasePart
local p = Instance.new("WedgePart")
p.Anchored = true
p.CanCollide = true
for k, v in props do
(p :: any)[k] = v
end
return p
end
local STONE = Color3.fromRGB(96, 96, 108)
local STONE_DARK = Color3.fromRGB(64, 64, 74)
local STONE_DARKER = Color3.fromRGB(44, 44, 52)
local STONE_LIGHT = Color3.fromRGB(126, 126, 138)
local MARBLE = Color3.fromRGB(58, 54, 56)
local MARBLE_LIGHT = Color3.fromRGB(70, 70, 84)
local GOLD = Color3.fromRGB(196, 160, 78)
local CARPET = Color3.fromRGB(66, 20, 28)
local CARPET_TRIM = Color3.fromRGB(150, 120, 60)
local WOOD = Color3.fromRGB(74, 52, 32)
local BANNER_RED = Color3.fromRGB(120, 30, 40)
local BANNER_BLUE = Color3.fromRGB(40, 56, 120)
local GRASS = Color3.fromRGB(70, 104, 52)
local HEDGE = Color3.fromRGB(46, 86, 44)
local model: Model

-- place a generated prop from ReplicatedStorage.Assets.Hub, standing on
-- `ground` and turned to `yaw` degrees; false when the asset isn't there
local function prop(name: string, ground: Vector3, yaw: number?, scale: number?): boolean
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Hub")
	local src = folder and folder:FindFirstChild(name)
	if not (src and src:IsA("Model")) then return false end
	local m = src:Clone()
	if scale and scale ~= 1 then m:ScaleTo(m:GetScale() * scale) end
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then d.Anchored = true end
	end
	local cf, size = m:GetBoundingBox()
	local pivotOffset = m:GetPivot().Position - cf.Position
	local target = CFrame.new(ground + Vector3.new(0, size.Y / 2, 0) + pivotOffset)
		* CFrame.Angles(0, math.rad(yaw or 0), 0)
	m:PivotTo(target)
	m.Parent = model
	return true
end
local function torch(pos: Vector3, faceDir: Vector3)
local bracket = part({ Name = "Sconce", Size = Vector3.new(0.8, 0.8, 1),
CFrame = CFrame.lookAt(pos, pos + faceDir), Color = Color3.fromRGB(40, 34, 28),
Material = Enum.Material.Metal, CanCollide = false })
bracket.Parent = model
local hp = pos + faceDir * 1.0 + Vector3.new(0, 0.6, 0)
part({ Name = "TorchHandle", Size = Vector3.new(0.35, 2.2, 0.35),
CFrame = CFrame.lookAt(hp, hp + faceDir) * CFrame.Angles(math.rad(58), 0, 0),
Color = WOOD, Material = Enum.Material.Wood, CanCollide = false }).Parent = model
local flame = part({ Name = "TorchFlame", Shape = Enum.PartType.Ball, Size = Vector3.new(1.1, 1.5, 1.1),
Position = hp + faceDir * 0.7 + Vector3.new(0, 1.5, 0), Color = Color3.fromRGB(255, 150, 40),
Material = Enum.Material.Neon, Transparency = 0.1, CanCollide = false })
local fire = Instance.new("Fire"); fire.Heat = 6; fire.Size = 4
fire.Color = Color3.fromRGB(255, 170, 60); fire.SecondaryColor = Color3.fromRGB(255, 80, 20); fire.Parent = flame
local pl = Instance.new("PointLight"); pl.Color = Color3.fromRGB(255, 160, 70); pl.Brightness = 3.5; pl.Range = 26; pl.Parent = flame
flame.Parent = model
end
local function brazier(pos: Vector3, scale: number?)
local s = scale or 1
part({ Name = "BrazierStand", Size = Vector3.new(1.4*s, 5*s, 1.4*s), Position = pos + Vector3.new(0, 2.5*s, 0),
Color = STONE_DARK, Material = Enum.Material.Metal }).Parent = model
local bowl = part({ Name = "BrazierBowl", Shape = Enum.PartType.Cylinder, Size = Vector3.new(2*s, 4*s, 4*s),
CFrame = CFrame.new(pos + Vector3.new(0, 5.2*s, 0)) * CFrame.Angles(0, 0, math.rad(90)),
Color = STONE_DARKER, Material = Enum.Material.Metal })
bowl.Parent = model
local fl = part({ Name = "BrazierFire", Shape = Enum.PartType.Ball, Size = Vector3.new(3.5*s, 3.5*s, 3.5*s),
Position = pos + Vector3.new(0, 6.5*s, 0), Color = Color3.fromRGB(255, 140, 50),
Material = Enum.Material.Neon, Transparency = 0.2, CanCollide = false })
local fire = Instance.new("Fire"); fire.Heat = 12; fire.Size = 9*s
fire.Color = Color3.fromRGB(255, 165, 55); fire.SecondaryColor = Color3.fromRGB(255, 70, 15); fire.Parent = fl
local pl = Instance.new("PointLight"); pl.Color = Color3.fromRGB(255, 150, 60); pl.Brightness = 5; pl.Range = 40*s; pl.Parent = fl
fl.Parent = model
end
local function column(pos: Vector3, height: number, radius: number)
part({ Name = "ColBase", Size = Vector3.new(radius*2.6, 3, radius*2.6), Position = pos + Vector3.new(0, 1.5, 0),
Color = STONE_DARK, Material = Enum.Material.Marble }).Parent = model
part({ Name = "ColShaft", Shape = Enum.PartType.Cylinder, Size = Vector3.new(height-6, radius*2, radius*2),
CFrame = CFrame.new(pos + Vector3.new(0, height/2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
Color = STONE_LIGHT, Material = Enum.Material.Marble }).Parent = model
for i = 0, 7 do
local a = (i/8) * math.pi * 2
part({ Name = "ColFlute", Size = Vector3.new(0.5, height-8, 0.5),
Position = pos + Vector3.new(math.cos(a)*radius, height/2, math.sin(a)*radius),
Color = STONE, Material = Enum.Material.Marble, CanCollide = false }).Parent = model
end
part({ Name = "ColCap", Size = Vector3.new(radius*2.8, 3.5, radius*2.8), Position = pos + Vector3.new(0, height-1.5, 0),
Color = STONE_DARK, Material = Enum.Material.Marble }).Parent = model
part({ Name = "ColCapTop", Size = Vector3.new(radius*3.2, 1.5, radius*3.2), Position = pos + Vector3.new(0, height+0.7, 0),
Color = GOLD, Material = Enum.Material.Metal, Transparency = 0.05 }).Parent = model
end
local function banner(topPos: Vector3, length: number, width: number, color: Color3)
part({ Name = "Banner", Size = Vector3.new(width, length, 0.4), Position = topPos + Vector3.new(0, -length/2, 0),
Color = color, Material = Enum.Material.Fabric, CanCollide = false }).Parent = model
part({ Name = "BannerRod", Size = Vector3.new(width+1.5, 0.5, 0.5), Position = topPos,
Color = GOLD, Material = Enum.Material.Metal, CanCollide = false }).Parent = model
for _, sx in { -1, 1 } do
wedge({ Name = "BannerTip", Size = Vector3.new(width/2, 3, 0.4),
CFrame = CFrame.new(topPos + Vector3.new(sx*width/4, -length - 1.5, 0)) * CFrame.Angles(0, sx>0 and 0 or math.rad(180), 0),
Color = color, Material = Enum.Material.Fabric, CanCollide = false }).Parent = model
end
part({ Name = "BannerEmblem", Size = Vector3.new(width*0.4, width*0.4, 0.5),
CFrame = CFrame.new(topPos + Vector3.new(0, -length*0.45, -0.3)) * CFrame.Angles(0, 0, math.rad(45)),
Color = GOLD, Material = Enum.Material.Metal, CanCollide = false }).Parent = model
end
local function chandelier(centerTop: Vector3, drop: number, ringR: number)
part({ Name = "Chain", Size = Vector3.new(0.3, drop, 0.3), Position = centerTop + Vector3.new(0, -drop/2, 0),
Color = STONE_DARK, Material = Enum.Material.Metal, CanCollide = false }).Parent = model
local hubY = centerTop.Y - drop
part({ Name = "ChandRing", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.6, ringR*2, ringR*2),
CFrame = CFrame.new(Vector3.new(centerTop.X, hubY, centerTop.Z)) * CFrame.Angles(0, 0, math.rad(90)),
Color = STONE_DARKER, Material = Enum.Material.Metal, CanCollide = false }).Parent = model
for i = 0, 7 do
local a = (i/8) * math.pi * 2
local cp = Vector3.new(centerTop.X + math.cos(a)*ringR, hubY+1.5, centerTop.Z + math.sin(a)*ringR)
part({ Name = "Candle", Size = Vector3.new(0.4, 1.4, 0.4), Position = cp, Color = Color3.fromRGB(225,220,200),
Material = Enum.Material.SmoothPlastic, CanCollide = false }).Parent = model
local fl = part({ Name = "CandleFire", Shape = Enum.PartType.Ball, Size = Vector3.new(0.7,1,0.7),
Position = cp + Vector3.new(0, 1.1, 0), Color = Color3.fromRGB(255,180,80), Material = Enum.Material.Neon,
Transparency = 0.2, CanCollide = false })
fl.Parent = model
end
local pl = Instance.new("PointLight"); pl.Color = Color3.fromRGB(255,190,110); pl.Brightness = 4; pl.Range = 50
local anchor = part({ Name="ChandLight", Size=Vector3.new(1,1,1), Position=Vector3.new(centerTop.X, hubY, centerTop.Z), Transparency=1, CanCollide=false })
pl.Parent = anchor; anchor.Parent = model
end
local function barrel(pos: Vector3)
part({ Name = "Barrel", Shape = Enum.PartType.Cylinder, Size = Vector3.new(3.5, 2.4, 2.4),
CFrame = CFrame.new(pos + Vector3.new(0, 1.75, 0)) * CFrame.Angles(0, 0, math.rad(90)),
Color = WOOD, Material = Enum.Material.Wood }).Parent = model
for _, yy in { 0.6, 1.75, 2.9 } do
part({ Name = "BarrelHoop", Shape = Enum.PartType.Cylinder, Size = Vector3.new(3.6, 2.5, 2.5),
CFrame = CFrame.new(pos + Vector3.new(0, yy, 0)) * CFrame.Angles(0, 0, math.rad(90)),
Color = Color3.fromRGB(50,40,28), Material = Enum.Material.Metal, CanCollide=false }).Parent = model
end
end
local function crate(pos: Vector3, s: number?)
local sz = s or 3
part({ Name = "Crate", Size = Vector3.new(sz, sz, sz), Position = pos + Vector3.new(0, sz/2, 0),
Color = Color3.fromRGB(96,68,38), Material = Enum.Material.WoodPlanks,
Orientation = Vector3.new(0, math.random(0,90), 0) }).Parent = model
end
local function weaponRack(pos: Vector3)
part({ Name="RackFrame", Size=Vector3.new(6,0.5,1.5), Position=pos+Vector3.new(0,6,0), Color=WOOD, Material=Enum.Material.Wood }).Parent=model
part({ Name="RackFrame", Size=Vector3.new(6,0.5,1.5), Position=pos+Vector3.new(0,1,0), Color=WOOD, Material=Enum.Material.Wood }).Parent=model
for _, sx in { -2.5, 2.5 } do
part({ Name="RackPost", Size=Vector3.new(0.5,6,0.5), Position=pos+Vector3.new(sx,3.5,0), Color=WOOD, Material=Enum.Material.Wood }).Parent=model
end
for i=-2,2 do
part({ Name="Spear", Size=Vector3.new(0.25,7,0.25), Position=pos+Vector3.new(i*1.1, 3.5, 0.3),
Color=Color3.fromRGB(120,120,128), Material=Enum.Material.Metal, CanCollide=false }).Parent=model
part({ Name="SpearTip", Size=Vector3.new(0.5,1,0.5), Position=pos+Vector3.new(i*1.1, 7.2, 0.3),
Color=Color3.fromRGB(160,160,170), Material=Enum.Material.Metal, CanCollide=false }).Parent=model
end
end
local function statue(pos: Vector3, faceYaw: number)
local c = STONE
part({ Name="StatuePedestal", Size=Vector3.new(6,4,6), Position=pos+Vector3.new(0,2,0), Color=STONE_DARK, Material=Enum.Material.Marble }).Parent=model
local cf = CFrame.new(pos+Vector3.new(0,4,0)) * CFrame.Angles(0, math.rad(faceYaw), 0)
local function p(name,size,off,mat)
part({ Name=name, Size=size, CFrame=cf*CFrame.new(off), Color=c, Material=mat or Enum.Material.Concrete, CanCollide=false }).Parent=model
end
p("StatueLegL", Vector3.new(1.4,6,1.6), Vector3.new(-1.1,3,0))
p("StatueLegR", Vector3.new(1.4,6,1.6), Vector3.new(1.1,3,0))
p("StatueTorso", Vector3.new(4,6,2.4), Vector3.new(0,8.5,0))
p("StatueHead", Vector3.new(2,2.2,2), Vector3.new(0,12.6,0))
p("StatueArmL", Vector3.new(1.2,5,1.2), Vector3.new(-2.6,8.5,0))
p("StatueArmR", Vector3.new(1.2,5,1.2), Vector3.new(2.6,8.5,0))
p("StatueSword", Vector3.new(0.4,8,1.2), Vector3.new(0,5,1.6), Enum.Material.Metal)
p("StatueGuard", Vector3.new(2.4,0.5,1.4), Vector3.new(0,8.6,1.6), Enum.Material.Metal)
end
local function archWindow(centerPos: Vector3, faceAxis: string, w: number, h: number, color: Color3)
local fw = faceAxis == "Z" and Vector3.new(w+2, h+2, 1) or Vector3.new(1, h+2, w+2)
part({ Name="WindowFrame", Size=fw, Position=centerPos, Color=STONE_DARK, Material=Enum.Material.Brick, CanCollide=false }).Parent=model
local gw = faceAxis == "Z" and Vector3.new(w, h, 0.4) or Vector3.new(0.4, h, w)
local glass = part({ Name="WindowGlass", Size=gw, Position=centerPos, Color=color, Material=Enum.Material.Neon, Transparency=0.45, CanCollide=false })
glass.Parent=model
if faceAxis=="Z" then
part({ Name="Mullion", Size=Vector3.new(0.4,h,0.5), Position=centerPos, Color=STONE_DARKER, CanCollide=false }).Parent=model
part({ Name="Mullion", Size=Vector3.new(w,0.4,0.5), Position=centerPos, Color=STONE_DARKER, CanCollide=false }).Parent=model
else
part({ Name="Mullion", Size=Vector3.new(0.5,h,0.4), Position=centerPos, Color=STONE_DARKER, CanCollide=false }).Parent=model
part({ Name="Mullion", Size=Vector3.new(0.5,0.4,w), Position=centerPos, Color=STONE_DARKER, CanCollide=false }).Parent=model
end
local pl = Instance.new("PointLight"); pl.Color = color; pl.Brightness = 1.2; pl.Range = 22
pl.Parent = glass
end
local function cobweb(pos: Vector3)
for i=0,2 do
wedge({ Name="Cobweb", Size=Vector3.new(4-i, 4-i, 0.1), CFrame=CFrame.new(pos)*CFrame.Angles(0, math.rad(i*30), math.rad(45)),
Color=Color3.fromRGB(210,210,215), Material=Enum.Material.SmoothPlastic, Transparency=0.6, CanCollide=false }).Parent=model
end
end
local function heroPedestal(pos: Vector3)
part({ Name="HeroDais", Shape=Enum.PartType.Cylinder, Size=Vector3.new(2,14,14),
CFrame=CFrame.new(pos+Vector3.new(0,1,0))*CFrame.Angles(0,0,math.rad(90)), Color=STONE_DARK, Material=Enum.Material.Marble }).Parent=model
local base = part({ Name="HubInteract", Size=Vector3.new(5,6,5), Position=pos+Vector3.new(0,5,0),
Color=Color3.fromRGB(60,80,130), Material=Enum.Material.Marble })
base:SetAttribute("HubInteract","hero"); base.Parent=model
local orb = part({ Name="HeroOrb", Shape=Enum.PartType.Ball, Size=Vector3.new(3.4,3.4,3.4), Position=pos+Vector3.new(0,10,0),
Color=Color3.fromRGB(120,180,255), Material=Enum.Material.Neon, Transparency=0.1, CanCollide=false })
local pl=Instance.new("PointLight"); pl.Color=Color3.fromRGB(120,180,255); pl.Brightness=4; pl.Range=30; pl.Parent=orb
orb.Parent=model
local bb=Instance.new("BillboardGui"); bb.Size=UDim2.new(0,160,0,44); bb.StudsOffset=Vector3.new(0,4,0)
bb.AlwaysOnTop=false; bb.MaxDistance=70; bb.Adornee=orb; bb.Parent=orb
local lbl=Instance.new("TextLabel"); lbl.BackgroundTransparency=1; lbl.Size=UDim2.new(1,0,1,0)
lbl.Font=Enum.Font.GothamBold; lbl.TextSize=18; lbl.TextColor3=Color3.fromRGB(180,215,255); lbl.TextStrokeTransparency=0.4
lbl.Text="HEROES — press E"; lbl.Parent=bb
end
local function forgeSmithy(pos: Vector3)
local furnace = part({ Name="HubInteract", Size=Vector3.new(7,6,5), Position=pos+Vector3.new(0,3,2),
Color=Color3.fromRGB(86,82,80), Material=Enum.Material.Slate })
furnace:SetAttribute("HubInteract","forge"); furnace.Parent=model
local mouth = part({ Name="ForgeMouth", Size=Vector3.new(3.4,2.6,1), Position=pos+Vector3.new(0,3,-0.6),
Color=Color3.fromRGB(255,130,40), Material=Enum.Material.Neon, Transparency=0.05, CanCollide=false })
local fire=Instance.new("Fire"); fire.Heat=10; fire.Size=6; fire.Color=Color3.fromRGB(255,160,50); fire.SecondaryColor=Color3.fromRGB(255,70,10); fire.Parent=mouth
local fl=Instance.new("PointLight"); fl.Color=Color3.fromRGB(255,150,60); fl.Brightness=5; fl.Range=30; fl.Parent=mouth
mouth.Parent=model
part({ Name="Chimney", Size=Vector3.new(3,16,3), Position=pos+Vector3.new(0,14,3), Color=Color3.fromRGB(74,70,68), Material=Enum.Material.Slate }).Parent=model
local smokeP=part({ Name="ChimneyTop", Size=Vector3.new(2,1,2), Position=pos+Vector3.new(0,22,3), Transparency=1, CanCollide=false })
local smoke=Instance.new("Smoke"); smoke.Size=3; smoke.Opacity=0.22; smoke.RiseVelocity=6; smoke.Color=Color3.fromRGB(90,90,95); smoke.Parent=smokeP
smokeP.Parent=model
part({ Name="AnvilStump", Size=Vector3.new(2.4,3,2.4), Position=pos+Vector3.new(-5,1.5,-2), Color=WOOD, Material=Enum.Material.Wood }).Parent=model
part({ Name="AnvilBody", Size=Vector3.new(3,1.1,1.5), Position=pos+Vector3.new(-5,3.5,-2), Color=Color3.fromRGB(48,48,54), Material=Enum.Material.Metal }).Parent=model
part({ Name="AnvilHorn", Size=Vector3.new(1.4,0.8,1), Position=pos+Vector3.new(-6.6,3.5,-2), Color=Color3.fromRGB(48,48,54), Material=Enum.Material.Metal }).Parent=model
part({ Name="Ingot", Size=Vector3.new(1.2,0.3,0.6), Position=pos+Vector3.new(-5,4.2,-2), Color=Color3.fromRGB(255,150,60), Material=Enum.Material.Neon, Transparency=0.1, CanCollide=false }).Parent=model
part({ Name="Trough", Size=Vector3.new(4,1.6,2), Position=pos+Vector3.new(5,0.8,-2), Color=Color3.fromRGB(70,52,34), Material=Enum.Material.Wood }).Parent=model
part({ Name="TroughWater", Size=Vector3.new(3.6,0.4,1.7), Position=pos+Vector3.new(5,1.5,-2), Color=Color3.fromRGB(60,110,140), Material=Enum.Material.Glass, Transparency=0.35, CanCollide=false }).Parent=model
weaponRack(pos+Vector3.new(8.5,0,1))
local sign=part({ Name="ForgeSign", Size=Vector3.new(5,2.5,0.3), Position=pos+Vector3.new(0,9.5,-4.3), Color=Color3.fromRGB(50,38,26), Material=Enum.Material.Wood, CanCollide=false })
local bb=Instance.new("BillboardGui"); bb.Size=UDim2.new(0,160,0,50); bb.AlwaysOnTop=false; bb.MaxDistance=70; bb.Adornee=sign; bb.Parent=sign
local lbl=Instance.new("TextLabel"); lbl.BackgroundTransparency=1; lbl.Size=UDim2.new(1,0,1,0)
lbl.Font=Enum.Font.GothamBold; lbl.TextSize=20; lbl.TextColor3=Color3.fromRGB(255,200,120); lbl.TextStrokeTransparency=0.3
lbl.Text="⚒ FORGE — press E"; lbl.Parent=bb
end
local STAIR_HW = 18
local STAIR_HD = 16
local function greatStair(centerXZ: Vector3)
local topY = FLOOR_Y + 1
local cx, cz = centerXZ.X, centerXZ.Z
local southZ = cz - STAIR_HD
local northZ = cz + STAIR_HD
local function blackFace(p: BasePart, face: Enum.NormalId)
local sg = Instance.new("SurfaceGui")
sg.Face = face
sg.LightInfluence = 0
sg.AlwaysOnTop = false
sg.CanvasSize = Vector2.new(100, 100)
sg.Adornee = p
local f = Instance.new("Frame")
f.Size = UDim2.new(1, 0, 1, 0); f.BorderSizePixel = 0
f.BackgroundColor3 = Color3.new(0, 0, 0)
f.Parent = sg
sg.Parent = p
end
local DROP = 46
local botY = topY - DROP
local vfloor = part({ Name="VoidFloor", Size=Vector3.new(STAIR_HW*2+2, 4, STAIR_HD*2+2),
Position=Vector3.new(cx, botY, cz), Color=Color3.new(0,0,0), Material=Enum.Material.SmoothPlastic })
vfloor.Parent=model; blackFace(vfloor, Enum.NormalId.Top)
local wW = part({ Name="PitWall", Size=Vector3.new(2, DROP, STAIR_HD*2+2),
Position=Vector3.new(cx - STAIR_HW, topY - DROP/2, cz), Color=Color3.new(0,0,0), Material=Enum.Material.SmoothPlastic })
wW.Parent=model; blackFace(wW, Enum.NormalId.Right)
local wE = part({ Name="PitWall", Size=Vector3.new(2, DROP, STAIR_HD*2+2),
Position=Vector3.new(cx + STAIR_HW, topY - DROP/2, cz), Color=Color3.new(0,0,0), Material=Enum.Material.SmoothPlastic })
wE.Parent=model; blackFace(wE, Enum.NormalId.Left)
local wN = part({ Name="PitWall", Size=Vector3.new(STAIR_HW*2+2, DROP, 2),
Position=Vector3.new(cx, topY - DROP/2, northZ), Color=Color3.new(0,0,0), Material=Enum.Material.SmoothPlastic })
wN.Parent=model; blackFace(wN, Enum.NormalId.Front)
local wS = part({ Name="PitWall", Size=Vector3.new(STAIR_HW*2+2, DROP, 2),
Position=Vector3.new(cx, topY - DROP/2, southZ), Color=Color3.new(0,0,0), Material=Enum.Material.SmoothPlastic })
wS.Parent=model; blackFace(wS, Enum.NormalId.Back)
local capY = topY - (5 * 2.4) - 4
local cap = part({ Name="VoidCap", Size=Vector3.new(STAIR_HW*2-1, 0.4, STAIR_HD*2-1),
Position=Vector3.new(cx, capY, cz + 3), Color=Color3.new(0,0,0), Material=Enum.Material.SmoothPlastic, CanCollide=true })
cap.Parent=model
-- the way down: a faint violet glow and a slow mist rising out of the dark,
-- so the descent reads as a passage rather than a hole in the floor
cap.Color = Color3.fromRGB(34, 18, 52)
cap.Material = Enum.Material.Neon
cap.Transparency = 0.35
local glow = Instance.new("PointLight")
glow.Color = Color3.fromRGB(150, 96, 220)
glow.Brightness = 1.6
glow.Range = 30
glow.Parent = cap
local mist = Instance.new("ParticleEmitter")
mist.Texture = "rbxasset://textures/particles/smoke_main.dds"
mist.Color = ColorSequence.new(Color3.fromRGB(120, 80, 170), Color3.fromRGB(40, 24, 60))
mist.LightEmission = 0.4
mist.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 4), NumberSequenceKeypoint.new(1, 9) })
mist.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.75), NumberSequenceKeypoint.new(1, 1) })
mist.Lifetime = NumberRange.new(4, 6)
mist.Rate = 6
mist.Speed = NumberRange.new(1.5, 3)
mist.SpreadAngle = Vector2.new(25, 25)
mist.EmissionDirection = Enum.NormalId.Top
mist.Parent = cap
local steps = 5
local stepH = 2.4
local stepDepth = 5
for i = 0, steps-1 do
local z = southZ + stepDepth/2 + i*stepDepth
local y = topY - i*stepH - stepH/2
part({ Name="GreatStep", Size=Vector3.new(STAIR_HW*2-1, stepH, stepDepth),
Position=Vector3.new(cx, y, z), Color=STONE_LIGHT, Material=Enum.Material.Marble }).Parent=model
end
local function lip(sx, sy, sz, px, pz)
part({ Name="StairLip", Size=Vector3.new(sx, sy, sz), Position=Vector3.new(px, topY+0.75, pz),
Color=STONE, Material=Enum.Material.Marble }).Parent=model
end
lip(STAIR_HW*2+8, 1.5, 3, cx, northZ+1.5)
lip(STAIR_HW*2+8, 1.5, 3, cx, southZ-1.5)
for _, sx in { -1, 1 } do
lip(3, 1.5, STAIR_HD*2+8, cx + sx*(STAIR_HW+1.5), cz)
end
for _, sx in { -1, 1 } do
part({ Name="Newel", Size=Vector3.new(4,10,4), Position=Vector3.new(cx + sx*(STAIR_HW+3), topY+5, southZ-1),
Color=STONE_DARK, Material=Enum.Material.Marble }).Parent=model
part({ Name="NewelCap", Size=Vector3.new(5,1.5,5), Position=Vector3.new(cx + sx*(STAIR_HW+3), topY+10.5, southZ-1),
Color=GOLD, Material=Enum.Material.Metal }).Parent=model
brazier(Vector3.new(cx + sx*(STAIR_HW+3), topY+11, southZ-1), 0.8)
end
Hub.entryTrigger = {
yBelow = topY - 3,
cx = cx, hw = STAIR_HW + 2,
zMin = southZ - 2, zMax = northZ + 2,
}
end
local function buildHall()
local hw, zs, zn = HALL_HW, HALL_Z_S, HALL_Z_N
local cz = (zs+zn)/2
local depth = zn - zs
local cxS = ORIGIN.Z + Hub.points.dungeonEntry.Z - ORIGIN.Z
local sX, sZ = Hub.points.dungeonEntry.X, Hub.points.dungeonEntry.Z
local function floorSlab(cx, czz, sx, sz)
if sx<=0 or sz<=0 then return end
part({ Name="HallFloor", Size=Vector3.new(sx,2,sz), Position=Vector3.new(ORIGIN.X+cx, FLOOR_Y, ORIGIN.Z+czz),
Color=MARBLE, Material=Enum.Material.Slate }).Parent=model
end
local oxh, ozh = STAIR_HW, STAIR_HD
local oz = sZ
floorSlab(0, ((zs) + (oz-ozh))/2, hw*2, (oz-ozh)-zs)
floorSlab(0, ((oz+ozh) + zn)/2, hw*2, zn-(oz+ozh))
floorSlab(-(oxh + (hw-oxh)/2), oz, (hw-oxh), ozh*2)
floorSlab((oxh + (hw-oxh)/2), oz, (hw-oxh), ozh*2)
part({ Name="Carpet", Size=Vector3.new(14,0.3, (oz-ozh)-zs-4), Position=Vector3.new(ORIGIN.X, FLOOR_Y+1.15, ORIGIN.Z+((zs+2)+(oz-ozh))/2),
Color=CARPET, Material=Enum.Material.Fabric, CanCollide=false }).Parent=model
part({ Name="Carpet", Size=Vector3.new(14,0.3, zn-(oz+ozh)-4), Position=Vector3.new(ORIGIN.X, FLOOR_Y+1.15, ORIGIN.Z+((oz+ozh)+(zn-2))/2),
Color=CARPET, Material=Enum.Material.Fabric, CanCollide=false }).Parent=model
part({ Name="Ceiling", Size=Vector3.new(hw*2+WALL_T*2, 4, depth+WALL_T*2), Position=Vector3.new(ORIGIN.X, CEIL_Y, ORIGIN.Z+cz),
Color=STONE_DARKER, Material=Enum.Material.Slate }).Parent=model
for z = zs+16, zn-16, 24 do
part({ Name="CeilRib", Size=Vector3.new(hw*2, 2.5, 3), Position=Vector3.new(ORIGIN.X, CEIL_Y-3, ORIGIN.Z+z),
Color=STONE_DARK, Material=Enum.Material.Slate, CanCollide=false }).Parent=model
end
local wallH = CEIL_Y - FLOOR_Y
for _, sx in { -1, 1 } do
part({ Name="HallWall", Size=Vector3.new(WALL_T, wallH, depth+WALL_T*2),
Position=Vector3.new(ORIGIN.X + sx*(hw+WALL_T/2), (FLOOR_Y+CEIL_Y)/2, ORIGIN.Z+cz),
Color=STONE, Material=Enum.Material.Brick }).Parent=model
end
local doorW = 18
for _, sgn in { -1, 1 } do
local segW = (hw*2 - doorW)/2
part({ Name="HallWall", Size=Vector3.new(segW, wallH, WALL_T),
Position=Vector3.new(ORIGIN.X + sgn*(doorW/2 + segW/2), (FLOOR_Y+CEIL_Y)/2, ORIGIN.Z+zn+WALL_T/2),
Color=STONE, Material=Enum.Material.Brick }).Parent=model
end
part({ Name="HallWall", Size=Vector3.new(doorW, wallH-22, WALL_T), Position=Vector3.new(ORIGIN.X, FLOOR_Y+22+(wallH-22)/2, ORIGIN.Z+zn+WALL_T/2),
Color=STONE, Material=Enum.Material.Brick }).Parent=model
local sDoorW = 22
for _, sgn in { -1, 1 } do
local segW = (hw*2 - sDoorW)/2
part({ Name="HallWall", Size=Vector3.new(segW, wallH, WALL_T),
Position=Vector3.new(ORIGIN.X + sgn*(sDoorW/2 + segW/2), (FLOOR_Y+CEIL_Y)/2, ORIGIN.Z+zs-WALL_T/2),
Color=STONE, Material=Enum.Material.Brick }).Parent=model
end
part({ Name="HallWall", Size=Vector3.new(sDoorW, wallH-26, WALL_T), Position=Vector3.new(ORIGIN.X, FLOOR_Y+26+(wallH-26)/2, ORIGIN.Z+zs-WALL_T/2),
Color=STONE, Material=Enum.Material.Brick }).Parent=model
for _, sx in { -1, 1 } do
part({ Name="EntryPost", Size=Vector3.new(4, 28, 8), Position=Vector3.new(ORIGIN.X + sx*(sDoorW/2+2), FLOOR_Y+14, ORIGIN.Z+zs-WALL_T/2),
Color=STONE_DARK, Material=Enum.Material.Brick }).Parent=model
end
for z = zs+14, zn-14, 24 do
for _, sx in { -1, 1 } do
local px = ORIGIN.X + sx*(hw-1)
part({ Name="Pilaster", Size=Vector3.new(2, wallH, 6), Position=Vector3.new(px, (FLOOR_Y+CEIL_Y)/2, ORIGIN.Z+z),
Color=STONE_DARK, Material=Enum.Material.Brick, CanCollide=false }).Parent=model
torch(Vector3.new(ORIGIN.X + sx*(hw-3), FLOOR_Y+16, ORIGIN.Z+z), Vector3.new(-sx,0,0))
archWindow(Vector3.new(ORIGIN.X + sx*(hw-0.5), FLOOR_Y+34, ORIGIN.Z+z+12), "X", 10, 22,
(z % 48 == (zs+14) % 48) and Color3.fromRGB(120,60,180) or Color3.fromRGB(60,110,180))
end
end
for z = zs+20, zn-20, 26 do
if math.abs((ORIGIN.Z+z) - (ORIGIN.Z+sZ)) > (ozh+6) then
for _, sx in { -1, 1 } do
column(Vector3.new(ORIGIN.X + sx*36, FLOOR_Y+1, ORIGIN.Z+z), wallH-6, 3)
end
end
end
for z = zs+24, zn-24, 34 do
if math.abs((ORIGIN.Z+z) - (ORIGIN.Z+sZ)) > (ozh+8) then
chandelier(Vector3.new(ORIGIN.X, CEIL_Y-4, ORIGIN.Z+z), 14, 6)
end
end
for z = zs+24, zn-24, 52 do
for _, sx in { -1, 1 } do
banner(Vector3.new(ORIGIN.X + sx*40, FLOOR_Y+44, ORIGIN.Z+z), 22, 7, (sx<0) and BANNER_RED or BANNER_BLUE)
end
end
end
local function buildThrone()
local tz = ORIGIN.Z + HALL_Z_N - 14
for i = 0, 2 do
part({ Name="DaisStep", Size=Vector3.new(40-i*6, 2, 18-i*4), Position=Vector3.new(ORIGIN.X, FLOOR_Y+1+i*2, tz),
Color=STONE_DARK, Material=Enum.Material.Marble }).Parent=model
end
local seatY = FLOOR_Y + 7
part({ Name="ThroneSeat", Size=Vector3.new(10,2,8), Position=Vector3.new(ORIGIN.X, seatY+2, tz+2), Color=STONE_DARKER, Material=Enum.Material.Marble }).Parent=model
part({ Name="ThroneBack", Size=Vector3.new(10,18,2), Position=Vector3.new(ORIGIN.X, seatY+10, tz+6), Color=STONE_DARKER, Material=Enum.Material.Marble }).Parent=model
for _, sx in { -1, 1 } do
part({ Name="ThroneArm", Size=Vector3.new(2,4,8), Position=Vector3.new(ORIGIN.X + sx*6, seatY+4, tz+2), Color=STONE_DARK, Material=Enum.Material.Marble }).Parent=model
part({ Name="ThroneSpire", Size=Vector3.new(2,6,2), Position=Vector3.new(ORIGIN.X + sx*4.5, seatY+20, tz+6), Color=GOLD, Material=Enum.Material.Metal }).Parent=model
end
banner(Vector3.new(ORIGIN.X, FLOOR_Y+58, tz+8.5), 40, 14, BANNER_RED)
brazier(Vector3.new(ORIGIN.X-16, FLOOR_Y+3, tz-2), 1.3)
brazier(Vector3.new(ORIGIN.X+16, FLOOR_Y+3, tz-2), 1.3)
statue(Vector3.new(ORIGIN.X-24, FLOOR_Y+1, tz-6), 180)
statue(Vector3.new(ORIGIN.X+24, FLOOR_Y+1, tz-6), 180)
end
local function scatterProps()
local spots = {
Vector3.new(-52, 0, -78), Vector3.new(-46, 0, -78), Vector3.new(52, 0, -78),
Vector3.new(-54, 0, 60), Vector3.new(54, 0, 64), Vector3.new(48, 0, 90),
Vector3.new(-50, 0, -10), Vector3.new(50, 0, -20),
}
for i, s in spots do
local p = ORIGIN + s
if i % 2 == 0 then barrel(p) else crate(p, 3 + (i%3)) end
end
crate(ORIGIN + Vector3.new(-49, 0, -74), 2.5)
crate(ORIGIN + Vector3.new(49, 3, 88), 2.5)
weaponRack(ORIGIN + Vector3.new(-58, 0, -30))
weaponRack(ORIGIN + Vector3.new(58, 0, 30))
statue(ORIGIN + Vector3.new(-46, 0, -55), 90)
statue(ORIGIN + Vector3.new(46, 0, -55), -90)
statue(ORIGIN + Vector3.new(-46, 0, 70), 90)
statue(ORIGIN + Vector3.new(46, 0, 70), -90)
cobweb(ORIGIN + Vector3.new(-58, CEIL_Y-FLOOR_Y-6, -86))
cobweb(ORIGIN + Vector3.new(58, CEIL_Y-FLOOR_Y-6, -86))
cobweb(ORIGIN + Vector3.new(-58, CEIL_Y-FLOOR_Y-6, 106))
cobweb(ORIGIN + Vector3.new(58, CEIL_Y-FLOOR_Y-6, 106))
brazier(ORIGIN + Vector3.new(-20, 0, -70))
brazier(ORIGIN + Vector3.new(20, 0, -70))
end
local function buildCourtyard()
local cBase = ORIGIN + Vector3.new(0, 0, HALL_Z_N + WALL_T + 70)
local CW = 120
local CL = 120
local half = CW/2
part({ Name="CourtPath", Size=Vector3.new(18, 2, (HALL_Z_N + WALL_T + 10) - (HALL_Z_N) + 24),
Position=Vector3.new(ORIGIN.X, FLOOR_Y, ORIGIN.Z + HALL_Z_N + WALL_T + 12), Color=Color3.fromRGB(120,118,120), Material=Enum.Material.Cobblestone }).Parent=model
part({ Name="CourtGrass", Size=Vector3.new(CW+30, 3, CL+30), Position=cBase, Color=GRASS, Material=Enum.Material.Grass }).Parent=model
part({ Name="CourtFloor", Size=Vector3.new(CW, 2, CL), Position=cBase+Vector3.new(0,0.6,0), Color=Color3.fromRGB(104,98,96), Material=Enum.Material.Cobblestone }).Parent=model
local WALL_H2 = 22
local function cwall(cx,cz,sx,sz)
part({ Name="CourtWall", Size=Vector3.new(sx, WALL_H2, sz), Position=cBase+Vector3.new(cx, WALL_H2/2, cz), Color=STONE, Material=Enum.Material.Brick }).Parent=model
local along = sx>sz and sx or sz
local horiz = sx>sz
local n = math.floor(along/8)
for i=0,n-1 do
local off = -(n-1)*8/2 + i*8
local mp = horiz and Vector3.new(cx+off, WALL_H2+2, cz) or Vector3.new(cx, WALL_H2+2, cz+off)
local msz = horiz and Vector3.new(3.5,4,sz) or Vector3.new(sx,4,3.5)
part({ Name="Merlon", Size=msz, Position=cBase+mp, Color=STONE_LIGHT, Material=Enum.Material.Brick }).Parent=model
end
end
cwall(0, half, CW, WALL_T)
cwall(-half, 0, WALL_T, CL)
cwall(half, 0, WALL_T, CL)
local gap = 22
local segL = (CW-gap)/2
for _, s in { -1, 1 } do
cwall(s*(gap/2+segL/2), -half, segL, WALL_T)
end
local function ctower(cx,cz)
local H=WALL_H2+16
part({ Name="CTower", Shape=Enum.PartType.Cylinder, Size=Vector3.new(H,16,16), CFrame=CFrame.new(cBase+Vector3.new(cx,H/2,cz))*CFrame.Angles(0,0,math.rad(90)), Color=STONE, Material=Enum.Material.Brick }).Parent=model
for i=0,4 do
local r=16-i*3
part({ Name="CTowerRoof", Shape=Enum.PartType.Cylinder, Size=Vector3.new(3,r,r), CFrame=CFrame.new(cBase+Vector3.new(cx,H+2+i*2,cz))*CFrame.Angles(0,0,math.rad(90)), Color=Color3.fromRGB(80,50,60), Material=Enum.Material.Slate }).Parent=model
end
part({ Name="CFlag", Size=Vector3.new(0.3,3,4), Position=cBase+Vector3.new(cx, H+14, cz+2), Color=BANNER_RED, Material=Enum.Material.Fabric }).Parent=model
end
ctower(half, half); ctower(-half, half); ctower(half, -half); ctower(-half, -half)
local fy = cBase.Y + 1.6
if prop("Fountain", Vector3.new(cBase.X, fy, cBase.Z), 0, 2.2) then
	local spray = Instance.new("Part")
	spray.Name = "FountainSpray"; spray.Anchored = true; spray.CanCollide = false
	spray.Transparency = 1; spray.Size = Vector3.new(1, 1, 1)
	spray.Position = cBase + Vector3.new(0, 18.5, 0); spray.Parent = model
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(Color3.fromRGB(190, 225, 255))
	pe.Size = NumberSequence.new(0.35, 0.1)
	pe.Transparency = NumberSequence.new(0.3, 1)
	pe.Lifetime = NumberRange.new(1, 1.4); pe.Rate = 40
	pe.Speed = NumberRange.new(8, 11); pe.SpreadAngle = Vector2.new(18, 18)
	pe.Acceleration = Vector3.new(0, -24, 0)
	pe.Parent = spray
else
part({ Name="FountainBase", Shape=Enum.PartType.Cylinder, Size=Vector3.new(2,22,22), CFrame=CFrame.new(cBase+Vector3.new(0,1,0))*CFrame.Angles(0,0,math.rad(90)), Color=STONE_LIGHT, Material=Enum.Material.Marble }).Parent=model
part({ Name="FountainWater", Shape=Enum.PartType.Cylinder, Size=Vector3.new(1,18,18), CFrame=CFrame.new(cBase+Vector3.new(0,2,0))*CFrame.Angles(0,0,math.rad(90)), Color=Color3.fromRGB(70,120,160), Material=Enum.Material.Glass, Transparency=0.3, CanCollide=false }).Parent=model
part({ Name="FountainPillar", Size=Vector3.new(3,8,3), Position=cBase+Vector3.new(0,5,0), Color=STONE_LIGHT, Material=Enum.Material.Marble }).Parent=model
part({ Name="FountainTop", Shape=Enum.PartType.Ball, Size=Vector3.new(4,4,4), Position=cBase+Vector3.new(0,10,0), Color=Color3.fromRGB(90,140,180), Material=Enum.Material.Glass, Transparency=0.25, CanCollide=false }).Parent=model
end
for _, c in { Vector3.new(-38,0,38), Vector3.new(38,0,38), Vector3.new(-38,0,-38), Vector3.new(38,0,-38) } do
part({ Name="Hedge", Size=Vector3.new(20,6,6), Position=cBase+c+Vector3.new(0,3,0), Color=HEDGE, Material=Enum.Material.Grass }).Parent=model
part({ Name="Hedge", Size=Vector3.new(6,6,20), Position=cBase+c+Vector3.new(0,3,0), Color=HEDGE, Material=Enum.Material.Grass }).Parent=model
end
local function dummy(off)
local p = cBase + off
part({ Name="DummyPost", Size=Vector3.new(1,8,1), Position=p+Vector3.new(0,4,0), Color=WOOD, Material=Enum.Material.Wood }).Parent=model
part({ Name="DummyBody", Size=Vector3.new(3,5,2), Position=p+Vector3.new(0,7,0), Color=Color3.fromRGB(150,120,80), Material=Enum.Material.Fabric }).Parent=model
part({ Name="DummyHead", Shape=Enum.PartType.Ball, Size=Vector3.new(2,2,2), Position=p+Vector3.new(0,10.5,0), Color=Color3.fromRGB(150,120,80), Material=Enum.Material.Fabric }).Parent=model
end
dummy(Vector3.new(-44, 0, 0)); dummy(Vector3.new(44, 0, 0)); dummy(Vector3.new(-30, 0, 30))
barrel(cBase+Vector3.new(-50,0,-44)); barrel(cBase+Vector3.new(50,0,-44)); crate(cBase+Vector3.new(46,0,46),3)
-- life in the yard: autumn trees in the corners, market stalls along the
-- east wall, lamps lining the path, benches round the fountain
local gy = cBase.Y + 1.6
for _, c in { Vector3.new(-44,0,44), Vector3.new(44,0,44) } do
	prop("OakTree", Vector3.new(cBase.X + c.X, gy, cBase.Z + c.Z), math.random(0, 359), 1.3)
end
prop("OakTree", Vector3.new(cBase.X - 48, gy, cBase.Z - 22), 140, 1.1)
for i, z in { -20, 0, 20 } do
	prop("MarketStall", Vector3.new(cBase.X + half - 10, gy, cBase.Z + z), -90 + (i - 2) * 4)
end
for _, z in { -46, -26 } do
	for _, sx in { -1, 1 } do
		local base = Vector3.new(cBase.X + sx * 12, gy, cBase.Z + z)
		if prop("LampPost", base, 0, 1.5) then
			local glow = Instance.new("Part")
			glow.Name = "LampGlow"; glow.Anchored = true; glow.CanCollide = false
			glow.Transparency = 1; glow.Size = Vector3.new(1, 1, 1)
			glow.Position = base + Vector3.new(0, 9.3, 0); glow.Parent = model
			local pl = Instance.new("PointLight")
			pl.Color = Color3.fromRGB(255, 190, 110); pl.Brightness = 1.4; pl.Range = 18
			pl.Parent = glow
		end
	end
end
for a = 45, 315, 90 do
	local r = math.rad(a)
	local pos = Vector3.new(cBase.X + math.cos(r) * 19, gy, cBase.Z + math.sin(r) * 19)
	prop("Bench", pos, -a + 90, 1.5)
end
torch(cBase+Vector3.new(-gap/2-2, 12, -half+WALL_T), Vector3.new(0,0,1))
torch(cBase+Vector3.new(gap/2+2, 12, -half+WALL_T), Vector3.new(0,0,1))
end
function Hub.build()
if workspace:FindFirstChild("Hub") then return end
model = Instance.new("Model")
model.Name = "Hub"
buildHall()
greatStair(Hub.points.dungeonEntry)
buildThrone()
heroPedestal(Hub.points.heroSelect)
forgeSmithy(Hub.points.forge)
scatterProps()
buildCourtyard()
local spawn = Instance.new("SpawnLocation")
spawn.Name="HubSpawn"; spawn.Size=Vector3.new(12,1,12)
spawn.Position=Hub.points.spawn + Vector3.new(0,-4,0)
-- a dark marble dais that sits in the hall's palette (was a glowing cyan slab)
spawn.Color=MARBLE_LIGHT; spawn.Material=Enum.Material.Marble
spawn.Transparency=0; spawn.Anchored=true; spawn.Neutral=true; spawn.Parent=model
model.Parent = workspace
end
local services
local RunServiceSvc = game:GetService("RunService")
local Players = game:GetService("Players")
local entryCooldown: { [number]: number } = {}
function Hub:Init(s)
services = s
Hub.build()
RunServiceSvc.Heartbeat:Connect(function()
local trig = Hub.entryTrigger
if not trig then return end
for _, player in Players:GetPlayers() do
if services.RunManager:GetRunState(player) then continue end
local char = player.Character
local root = char and char:FindFirstChild("HumanoidRootPart")
if not root then continue end
local inFootprint = math.abs(root.Position.X - trig.cx) <= trig.hw
and root.Position.Z >= trig.zMin and root.Position.Z <= trig.zMax
if inFootprint and root.Position.Y <= trig.yBelow then
local now = os.clock()
if (entryCooldown[player.UserId] or 0) > now then continue end
entryCooldown[player.UserId] = now + 3
Hub:StartFromEntry(player)
end
end
end)
end
function Hub:StartFromEntry(player: Player)
local classId = services.RunManager:GetSelectedClass(player)
services.RunManager:StartRun(player, classId, nil)
end
function Hub:HandleInteract(player: Player)
local char = player.Character
local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
if not root then return end
local hubModel = workspace:FindFirstChild("Hub")
if not hubModel then return end
local best, bestKind, bestDist = nil, nil, 14
for _, d in hubModel:GetDescendants() do
if d:GetAttribute("HubInteract") then
local dist = (root.Position - d.Position).Magnitude
if dist < bestDist then best=d; bestKind=d:GetAttribute("HubInteract"); bestDist=dist end
end
end
if best then
local Net = require(game:GetService("ReplicatedStorage").Shared.Net)
if bestKind == "forge" and services.SkillService then
services.SkillService:OpenFor(player)
else
Net:Get(Net.Names.OpenHub):FireClient(player, { focus = bestKind })
end
end
end
return Hub