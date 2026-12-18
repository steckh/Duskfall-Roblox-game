--!strict
-- EquipmentController
-- Dresses every hero in the server with their gear and animates how they hold
-- and use it. All of it is cosmetic and built on each client; combat is
-- server-authoritative.
--
-- Gear: the weapon (its model follows the character's WeaponFamily attribute)
-- sits in the right fist, and one-handed melee families carry a shield strapped
-- to the left forearm. Generated meshes from ReplicatedStorage/Assets/Gear are
-- used when the place has them, otherwise simple Parts.
--
-- Poses are layered over the default walk and idle every PreSimulation step
-- (after the Animator has written the joints):
--   stance  the weapon held ready and the shield carried up on the off arm
--   swing   a three-hit melee combo: forehand, backhand, overhead chop
--   cast    ranged and magic weapons thrust the weapon toward the target
--   guard   while Blocking, the shield is pulled across the chest
-- Swing length follows the weapon's real attack interval (the server publishes
-- AttackInterval on the character), and the slash arc follows the blade's path.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Cosmetics = require(ReplicatedStorage.Shared.Cosmetics)

local player = Players.LocalPlayer
local EquipmentController = {}
local ctx

local rad = math.rad

local function makePart(name, size, color, material): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.Metal
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.Anchored = false
	return p
end

local function weld(a: BasePart, b: BasePart, c0: CFrame): Motor6D
	local m = Instance.new("Motor6D")
	m.Part0 = a
	m.Part1 = b
	m.C0 = c0
	m.Parent = b
	return m
end

-- a generated gear mesh (Assets/Gear/<name>) scaled so its longest side is
-- `length`, ready to weld; nil when the place has none
local function gearMesh(name: string, length: number): BasePart?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local gear = assets and assets:FindFirstChild("Gear")
	local template = gear and gear:FindFirstChild(name)
	if not template then return nil end
	local model = template:Clone()
	local _, size = model:GetBoundingBox()
	local longest = math.max(size.X, size.Y, size.Z)
	if longest > 0 then model:ScaleTo(model:GetScale() * (length / longest)) end
	local mesh = model:FindFirstChildWhichIsA("BasePart", true)
	if not mesh then return nil end
	mesh.Name = name .. "Mesh"
	mesh.Anchored = false
	mesh.CanCollide = false
	mesh.CanQuery = false
	mesh.CanTouch = false
	mesh.Massless = true
	mesh.Parent = nil
	model:Destroy()
	return mesh
end

-- How each weapon family is held. The generated meshes stand upright with the
-- grip at the bottom, except guns (barrel along -Z). `hold`:
--   blade   - out of the thumb side of the fist (swords, axes, maces, daggers, wands)
--   upright - stood straight up through the fist: polearms, staves, bows
--   gun     - barrel pointing out of the fist, top side up
--   book    - lying on the palm
-- `len` is the longest side in studs, `grip` how far along it the hand sits,
-- `shield` whether the off arm carries a shield, `anim` the attack animation.
type Grip = { len: number, grip: number, hold: string, shield: boolean?, anim: string }
local GRIPS: { [string]: Grip } = {
	Sword = { len = 4.2, grip = 0.12, hold = "blade", shield = true, anim = "slash" },
	Axe = { len = 3.6, grip = 0.1, hold = "blade", shield = true, anim = "heavy" },
	Mace = { len = 3.2, grip = 0.1, hold = "blade", shield = true, anim = "heavy" },
	Dagger = { len = 2.0, grip = 0.16, hold = "blade", shield = true, anim = "slash" },
	Wand = { len = 2.0, grip = 0.14, hold = "blade", anim = "cast" },
	Spear = { len = 7, grip = 0.32, hold = "upright", anim = "slash" },
	Scythe = { len = 6, grip = 0.34, hold = "upright", anim = "heavy" },
	Staff = { len = 6, grip = 0.34, hold = "upright", anim = "cast" },
	Bow = { len = 4.6, grip = 0.4, hold = "upright", anim = "cast" },
	Crossbow = { len = 3, grip = 0.3, hold = "gun", anim = "cast" },
	Gun = { len = 2.2, grip = 0.22, hold = "gun", anim = "cast" },
	Tome = { len = 1.5, grip = 0.5, hold = "book", anim = "cast" },
}

-- a run's weapon wins; in the Hub the selected hero's weapon is shown
local function familyOf(char: Model): string
	local f = char:GetAttribute("WeaponFamily") or char:GetAttribute("HeroFamily")
	return (type(f) == "string" and GRIPS[f]) and f or "Sword"
end

-- ===== gear ================================================================

-- The handle frame: +Y runs along the weapon toward its head. For a blade hold
-- that is out of the thumb side of the fist, leaning a little toward the
-- fingers, so a relaxed arm carries the blade forward and a bent arm holds it
-- up. Other holds keep the hand-aligned frame they were tuned in (-Z up the arm).
local BLADE_GRIP = CFrame.new(0, -0.3, -0.05) * CFrame.Angles(rad(-105), 0, 0)
local HAND_GRIP = CFrame.new(0, -1, 0) * CFrame.Angles(rad(90), 0, 0)

local function buildWeapon(hand: BasePart, family: string): Model
	local model = Instance.new("Model")
	model.Name = "EquippedWeapon"
	local g = GRIPS[family] or GRIPS.Sword

	local handle = makePart("Handle", Vector3.new(0.3, 1, 0.3), Color3.fromRGB(80, 55, 35), Enum.Material.Wood)
	handle.Parent = model
	weld(hand, handle, g.hold == "blade" and BLADE_GRIP or HAND_GRIP)

	local guard = makePart("Guard", Vector3.new(1.2, 0.25, 0.3), Color3.fromRGB(190, 170, 90))
	guard.Parent = model
	weld(handle, guard, CFrame.new(0, 0.6, 0))
	local blade = makePart("Blade", Vector3.new(0.18, 3.2, 0.5), Color3.fromRGB(210, 215, 225))
	blade.Parent = model
	weld(handle, blade, CFrame.new(0, 2.3, 0))

	local mesh = gearMesh(family, g.len)
	if not mesh and family ~= "Sword" then
		mesh = gearMesh("Sword", GRIPS.Sword.len)
		g = GRIPS.Sword
	end
	if mesh then
		handle.Transparency = 1; guard.Transparency = 1; blade.Transparency = 1
		mesh.Parent = model
		local offset
		if g.hold == "upright" then
			local l = mesh.Size.Y
			offset = CFrame.new(0, 0.15, -(l * (0.5 - g.grip) + 1.1)) * CFrame.Angles(rad(-90), 0, 0)
		elseif g.hold == "gun" then
			-- mesh +Y (top) up and mesh -Z (barrel) forward, along the handle's -Y
			local l = mesh.Size.Z
			offset = CFrame.new(0, -l * (0.5 - g.grip), -0.9) * CFrame.Angles(rad(-90), 0, 0)
		elseif g.hold == "book" then
			offset = CFrame.new(0, 0.2, -mesh.Size.Y * 0.35) * CFrame.Angles(rad(-90), 0, 0)
		else
			-- blade: the grip point of the mesh sits in the fist
			offset = CFrame.new(0, mesh.Size.Y * (0.5 - g.grip), 0)
		end
		weld(handle, mesh, offset)
	end

	model.Parent = hand.Parent
	return model
end

-- a shield strapped to the outside of the left forearm, face outward
local function buildShield(forearm: BasePart): Model
	local model = Instance.new("Model")
	model.Name = "EquippedShield"
	-- the plate's front is +X; turned to face the arm's outside (-X)
	local plate = makePart("Plate", Vector3.new(0.35, 2.7, 2.3), Color3.fromRGB(120, 90, 60))
	plate.Parent = model
	weld(forearm, plate, CFrame.new(-forearm.Size.X / 2 - 0.25, -0.1, 0) * CFrame.Angles(0, math.pi, 0))
	local boss = makePart("Boss", Vector3.new(0.4, 0.9, 0.9), Color3.fromRGB(190, 170, 90))
	boss.Parent = model
	weld(plate, boss, CFrame.new(0.25, 0, 0))

	local mesh = gearMesh("Shield", 2.6)
	if mesh then
		plate.Transparency = 1; boss.Transparency = 1
		mesh.Parent = model
		-- the mesh's face is -Z; the plate's is +X
		weld(plate, mesh, CFrame.new(0.15, 0, 0) * CFrame.Angles(0, rad(-90), 0))
	end
	model.Parent = forearm.Parent
	return model
end

-- ===== poses ===============================================================
-- A joint rotation is { pitch, yaw, twist } in degrees: twist about the limb's
-- own axis first, then pitch (raise forward), then yaw (swing toward the
-- body's left, + , or right, -). Elbows and wrists only bend (pitch).
type Rot = { number }
type Pose = { [string]: Rot }

local function rotOf(v: Rot): CFrame
	return CFrame.Angles(0, rad(v[2] or 0), 0) * CFrame.Angles(rad(v[1] or 0), 0, 0) * CFrame.Angles(0, rad(v[3] or 0), 0)
end

local function lerpRot(a: Rot, b: Rot, t: number): Rot
	return {
		(a[1] or 0) + ((b[1] or 0) - (a[1] or 0)) * t,
		(a[2] or 0) + ((b[2] or 0) - (a[2] or 0)) * t,
		(a[3] or 0) + ((b[3] or 0) - (a[3] or 0)) * t,
	}
end

local ZERO: Rot = { 0, 0, 0 }

-- weapon held ready: sword arm bent with the blade up, shield carried forward
-- on the off arm. (The shield faces wherever the shoulder turns the arm's
-- outside: turning the upper arm inward, negative yaw, swings it to the front.)
local STANCE: Pose = {
	rs = { 18, -8, 0 }, re = { 62, 0, 0 }, rw = { -8, 0, 0 },
	ls = { 22, -68, 0 }, le = { 50, 0, 0 },
}
-- ranged/magic stance: weapon hand lower, off hand relaxed
local STANCE_RANGED: Pose = {
	rs = { 12, -6, 0 }, re = { 40, 0, 0 },
}
-- shield squared up in front of the chest, forearm upright
local GUARD: Pose = {
	ls = { 60, -90, 0 }, le = { 115, 0, 0 },
	rs = { 8, -18, 0 }, re = { 72, 0, 0 },
	waist = { 0, 8, 0 },
}

-- Swing keyframes: { t, pose }, t from 0 to 1 across the attack; the first and
-- last frames blend from and back to the stance. Through a cut the wrist cocks
-- (rw about -80) so the blade runs on from the forearm and sweeps flat.
type Key = { t: number, p: Pose }
local OFF_ARM_BACK = { -14, 10, -30 }
local SWINGS: { [string]: { Key } } = {
	-- forehand: blade raised over the right shoulder, cut down across to the left
	slashR = {
		{ t = 0.0, p = {} },
		{ t = 0.22, p = { rs = { 115, -72, -10 }, re = { 72, 0, 0 }, rw = { -45, 0, 0 },
			ls = { 30, 30, -20 }, le = { 40, 0, 0 }, waist = { 0, -28, 0 }, neck = { 0, 10, 0 } } },
		{ t = 0.48, p = { rs = { 92, 48, 0 }, re = { 12, 0, 0 }, rw = { -80, 0, 0 },
			ls = OFF_ARM_BACK, le = { 25, 0, 0 }, waist = { 0, 26, 0 }, neck = { 0, -10, 0 } } },
		{ t = 0.62, p = { rs = { 80, 75, 0 }, re = { 20, 0, 0 }, rw = { -80, 0, 0 },
			ls = { -16, 10, -30 }, le = { 25, 0, 0 }, waist = { 0, 30, 0 }, neck = { 0, -12, 0 } } },
		{ t = 1.0, p = {} },
	},
	-- backhand: wound up over the left shoulder, cut back out to the right
	slashL = {
		{ t = 0.0, p = {} },
		{ t = 0.22, p = { rs = { 95, 62, 0 }, re = { 75, 0, 0 }, rw = { -45, 0, 0 },
			ls = OFF_ARM_BACK, le = { 25, 0, 0 }, waist = { 0, 30, 0 }, neck = { 0, -10, 0 } } },
		{ t = 0.48, p = { rs = { 90, -58, 0 }, re = { 10, 0, 0 }, rw = { -80, 0, 0 },
			ls = { 26, 20, -20 }, le = { 40, 0, 0 }, waist = { 0, -26, 0 }, neck = { 0, 10, 0 } } },
		{ t = 0.62, p = { rs = { 82, -78, 0 }, re = { 20, 0, 0 }, rw = { -80, 0, 0 },
			ls = { 26, 24, -20 }, le = { 40, 0, 0 }, waist = { 0, -30, 0 }, neck = { 0, 12, 0 } } },
		{ t = 1.0, p = {} },
	},
	-- overhead chop: cocked behind the head, brought straight down in front
	chop = {
		{ t = 0.0, p = {} },
		{ t = 0.26, p = { rs = { 168, -10, 0 }, re = { 70, 0, 0 }, rw = { -35, 0, 0 },
			ls = { 40, 10, -20 }, le = { 50, 0, 0 }, waist = { -10, -6, 0 }, neck = { -8, 0, 0 } } },
		{ t = 0.5, p = { rs = { 62, 4, 0 }, re = { 6, 0, 0 }, rw = { -70, 0, 0 },
			ls = { 18, 0, -24 }, le = { 40, 0, 0 }, waist = { 14, 4, 0 }, neck = { 8, 0, 0 } } },
		{ t = 0.64, p = { rs = { 34, 4, 0 }, re = { 10, 0, 0 }, rw = { -60, 0, 0 },
			ls = { 18, 0, -24 }, le = { 40, 0, 0 }, waist = { 18, 4, 0 }, neck = { 8, 0, 0 } } },
		{ t = 1.0, p = {} },
	},
	-- cast / shoot: the weapon thrust out toward the target, then drawn back
	cast = {
		{ t = 0.0, p = {} },
		{ t = 0.2, p = { rs = { 60, -10, 0 }, re = { 80, 0, 0 }, waist = { 0, -12, 0 } } },
		{ t = 0.42, p = { rs = { 92, 6, 0 }, re = { 4, 0, 0 }, rw = { 0, 0, 0 }, waist = { 0, 10, 0 } } },
		{ t = 0.6, p = { rs = { 90, 6, 0 }, re = { 8, 0, 0 }, waist = { 0, 10, 0 } } },
		{ t = 1.0, p = {} },
	},
}
-- each attack animation's combo order
local COMBOS: { [string]: { string } } = {
	slash = { "slashR", "slashL", "chop" },
	heavy = { "chop", "slashR" },
	cast = { "cast" },
}
-- the slash arc for each swing: start and end angles across the front (+ is
-- the hero's left), tilt of the plane, and the moment in the swing it plays
local ARCS: { [string]: { from: number, to: number, tilt: number, at: number, span: number } } = {
	slashR = { from = -95, to = 95, tilt = 24, at = 0.24, span = 0.3 },
	slashL = { from = 95, to = -95, tilt = -20, at = 0.24, span = 0.3 },
	chop = { from = -80, to = 80, tilt = 90, at = 0.28, span = 0.28 },
}

local JOINTS = {
	rs = { "RightUpperArm", "RightShoulder" }, re = { "RightLowerArm", "RightElbow" }, rw = { "RightHand", "RightWrist" },
	ls = { "LeftUpperArm", "LeftShoulder" }, le = { "LeftLowerArm", "LeftElbow" }, lw = { "LeftHand", "LeftWrist" },
	waist = { "UpperTorso", "Waist" }, neck = { "Head", "Neck" },
}
-- arm joints take the pose over the walk (weight); the torso adds onto it
local ARM = { rs = true, re = true, rw = true, ls = true, le = true, lw = true }

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

-- the swing's pose at time a (0..1), blended from and to `base`
local function sample(keys: { Key }, a: number, base: Pose): Pose
	local out: Pose = {}
	local k0, k1 = keys[1], keys[#keys]
	for i = 1, #keys - 1 do
		if a >= keys[i].t and a <= keys[i + 1].t then
			k0, k1 = keys[i], keys[i + 1]
			break
		end
	end
	local span = k1.t - k0.t
	local w = span > 0 and smooth((a - k0.t) / span) or 1
	for key in JOINTS do
		local r0 = k0.p[key] or base[key] or ZERO
		local r1 = k1.p[key] or base[key] or ZERO
		out[key] = lerpRot(r0, r1, w)
	end
	return out
end

-- ===== slash arc ===========================================================
-- A thin glowing blade sweeps the swing's arc in front of the hero, and two
-- Trails between its pivot and tip paint a crescent that fades out.
local function spawnArc(root: BasePart, arc, duration: number, color: ColorSequence?, coreTint: Color3?)
	local REACH = 6.5
	local blade = Instance.new("Part")
	blade.Name = "SwingBlade"
	blade.Anchored = true; blade.CanCollide = false; blade.CanQuery = false; blade.CanTouch = false
	blade.Material = Enum.Material.Neon
	blade.Color = Color3.fromRGB(255, 240, 214)
	blade.Transparency = 1
	blade.Size = Vector3.new(0.2, 0.2, REACH)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0, REACH * 0.15)
	a0.Parent = blade
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, 0, -REACH / 2)
	a1.Parent = blade

	local glow = Instance.new("Trail")
	glow.Attachment0 = a0; glow.Attachment1 = a1
	glow.Lifetime = 0.28; glow.MinLength = 0
	glow.LightEmission = 1; glow.LightInfluence = 0; glow.FaceCamera = false
	glow.Color = color or ColorSequence.new(Color3.fromRGB(240, 150, 70))
	glow.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
	glow.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0.05) })
	glow.Parent = blade
	local core = Instance.new("Trail")
	core.Attachment0 = a0; core.Attachment1 = a1
	core.Lifetime = 0.18; core.MinLength = 0
	core.LightEmission = 1; core.LightInfluence = 0; core.FaceCamera = false
	core.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), coreTint or Color3.fromRGB(255, 206, 140))
	core.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.7, 0.45), NumberSequenceKeypoint.new(1, 1),
	})
	core.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 0.05) })
	core.Parent = blade

	local PIVOT = CFrame.new(0, 1.1, -0.6)
	local TILT = CFrame.Angles(0, 0, rad(arc.tilt))
	local function at(t: number): CFrame
		local theta = rad(arc.from + (arc.to - arc.from) * t)
		return PIVOT * TILT * CFrame.Angles(0, theta, 0) * CFrame.new(0, 0, -REACH / 2)
	end
	blade.CFrame = root.CFrame * at(0)
	blade.Parent = workspace

	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		if not root.Parent then
			conn:Disconnect()
			blade:Destroy()
			return
		end
		local raw = (os.clock() - t0) / duration
		if raw >= 1 then
			blade.CFrame = root.CFrame * at(1)
			conn:Disconnect()
			glow.Enabled = false
			core.Enabled = false
			task.delay(0.35, function() blade:Destroy() end)
			return
		end
		blade.CFrame = root.CFrame * at(1 - (1 - raw) * (1 - raw))
	end)
end

-- ===== per-character rig ===================================================

type Rig = {
	char: Model,
	family: string,
	swingAt: number,
	swingKind: string?,
	swingTime: number,
	combo: number,
	lastSwing: number,
	guard: number,
	stance: number,
	arcDone: boolean,
	rollAt: number,
	freezeUntil: number,
}
local rigs: { [Model]: Rig } = {}
local stepRoll: (Rig, number) -> boolean

local function joint(char: Model, key: string): any
	local spec = JOINTS[key]
	local p = char:FindFirstChild(spec[1])
	local m = p and p:FindFirstChild(spec[2])
	if m and (m:IsA("Motor6D") or m:IsA("AnimationConstraint")) then return m end
	return nil
end

-- ===== armor ===============================================================
-- The character's GearLook attribute ("Helm=Iron:Rare:SetId;Chest=...") is
-- set by the server from the hero's worn gear. Each piece is a few simple
-- parts welded over the body: the base's look picks colour and material, and
-- the rarity (or set) colours the trim.
local LOOKS = {
	Leather = { color = Color3.fromRGB(112, 76, 48), mat = Enum.Material.Leather },
	Iron = { color = Color3.fromRGB(150, 156, 168), mat = Enum.Material.Metal },
	Cloth = { color = Color3.fromRGB(64, 56, 82), mat = Enum.Material.Fabric },
	Gem = { color = Color3.fromRGB(200, 200, 210), mat = Enum.Material.Neon },
	Bone = { color = Color3.fromRGB(222, 212, 186), mat = Enum.Material.Limestone },
	Gilded = { color = Color3.fromRGB(214, 170, 72), mat = Enum.Material.Foil },
	Crystal = { color = Color3.fromRGB(170, 120, 240), mat = Enum.Material.Glass },
}
local RARITY_TRIM = {
	Common = Color3.fromRGB(150, 140, 125), Uncommon = Color3.fromRGB(110, 200, 110),
	Rare = Color3.fromRGB(90, 160, 255), Epic = Color3.fromRGB(180, 100, 255), Legendary = Color3.fromRGB(255, 196, 70),
}
local SET_TRIM = {
	LanternWarden = Color3.fromRGB(246, 196, 98), Gravecloak = Color3.fromRGB(150, 140, 200),
	Emberforged = Color3.fromRGB(255, 120, 60), Duskwoven = Color3.fromRGB(170, 110, 255),
	Ossuary = Color3.fromRGB(226, 216, 190), Packrunner = Color3.fromRGB(150, 190, 120),
	Thunderborn = Color3.fromRGB(120, 200, 255), GuildRegalia = Color3.fromRGB(255, 214, 110),
	Frostbound = Color3.fromRGB(160, 230, 255), Bloodsworn = Color3.fromRGB(210, 50, 70),
	Starlit = Color3.fromRGB(200, 180, 255), Deepdelver = Color3.fromRGB(200, 150, 90),
}

local function parseLook(text: any): { [string]: { look: string, rarity: string, set: string? } }
	local out = {}
	if type(text) ~= "string" then return out end
	for slot, look, rarity, set in string.gmatch(text, "(%w+)=(%w+):(%w+):(%w*)") do
		out[slot] = { look = look, rarity = rarity, set = set ~= "" and set or nil }
	end
	return out
end

local function piece(model: Model, attach: BasePart, name: string, size: Vector3, color: Color3, mat: Enum.Material, offset: CFrame, shape: Enum.PartType?)
	local p = makePart(name, size, color, mat)
	if shape then (p :: Part).Shape = shape end
	p.CastShadow = false
	p.Parent = model
	weld(attach, p, offset)
	return p
end

local function buildArmor(char: Model)
	local old = char:FindFirstChild("EquippedArmor")
	if old then old:Destroy() end
	local worn = parseLook(char:GetAttribute("GearLook"))
	local model = Instance.new("Model")
	model.Name = "EquippedArmor"
	local function part(n: string): BasePart?
		return char:FindFirstChild(n) :: BasePart?
	end
	local function style(w)
		local l = LOOKS[w.look] or LOOKS.Leather
		local trim = (w.set and SET_TRIM[w.set]) or RARITY_TRIM[w.rarity] or RARITY_TRIM.Common
		local trimMat = (w.rarity == "Legendary" or w.set) and Enum.Material.Neon or Enum.Material.Metal
		return l, trim, trimMat
	end

	local head = part("Head")
	local helm = worn.Helm
	if helm and head then
		local l, trim, trimMat = style(helm)
		local hs = head.Size
		local d = math.max(hs.X, hs.Z) * 1.18
		if helm.look == "Crystal" then
			-- a circlet of shards instead of a dome
			piece(model, head, "Circlet", Vector3.new(hs.Y * 0.12, d * 0.98, d * 0.98), trim, trimMat, CFrame.new(0, hs.Y * 0.32, 0) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)
			for i = 0, 4 do
				local a = math.rad(-60 + i * 30)
				piece(model, head, "Shard", Vector3.new(hs.X * 0.12, hs.Y * (i == 2 and 0.55 or 0.36), hs.X * 0.12), l.color, Enum.Material.Neon,
					CFrame.Angles(0, a, 0) * CFrame.new(0, hs.Y * 0.55, -d * 0.48) * CFrame.Angles(math.rad(-12), 0, math.rad(45)))
			end
		elseif helm.look == "Cloth" then
			-- a hood: drapes over the back of the head
			piece(model, head, "Hood", Vector3.new(d * 1.08, hs.Y * 1.15, d * 1.08), l.color, l.mat, CFrame.new(0, hs.Y * 0.12, hs.Z * 0.12), Enum.PartType.Ball)
		else
			piece(model, head, "HelmDome", Vector3.new(d, hs.Y * 0.95, d), l.color, l.mat, CFrame.new(0, hs.Y * 0.28, 0), Enum.PartType.Ball)
			piece(model, head, "HelmBand", Vector3.new(d * 0.98, hs.Y * 0.16, d * 0.98), trim, trimMat, CFrame.new(0, hs.Y * 0.1, 0) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)
			if helm.look == "Iron" then
				piece(model, head, "Nasal", Vector3.new(hs.X * 0.1, hs.Y * 0.5, hs.Z * 0.08), l.color, l.mat, CFrame.new(0, -hs.Y * 0.05, -d * 0.5))
			elseif helm.look == "Bone" then
				-- curling horns
				for side = -1, 1, 2 do
					piece(model, head, "Horn", Vector3.new(hs.X * 0.16, hs.Y * 0.6, hs.X * 0.16), l.color, l.mat,
						CFrame.new(side * d * 0.42, hs.Y * 0.62, 0) * CFrame.Angles(0, 0, math.rad(-side * 35)))
					piece(model, head, "HornTip", Vector3.new(hs.X * 0.1, hs.Y * 0.32, hs.X * 0.1), trim, trimMat,
						CFrame.new(side * d * 0.62, hs.Y * 0.98, 0) * CFrame.Angles(0, 0, math.rad(-side * 60)))
				end
			elseif helm.look == "Gilded" then
				-- a crest and a visor slit
				piece(model, head, "Crest", Vector3.new(hs.X * 0.12, hs.Y * 0.4, d * 0.9), trim, trimMat, CFrame.new(0, hs.Y * 0.82, 0))
				piece(model, head, "Visor", Vector3.new(d * 0.8, hs.Y * 0.08, hs.Z * 0.1), Color3.fromRGB(20, 16, 12), Enum.Material.SmoothPlastic, CFrame.new(0, hs.Y * 0.08, -d * 0.5))
			end

		end
		-- hair and hats would poke through the helm
		for _, acc in char:GetChildren() do
			if acc:IsA("Accessory") then
				local t = acc.AccessoryType
				if t == Enum.AccessoryType.Hair or t == Enum.AccessoryType.Hat then
					local h = acc:FindFirstChild("Handle") :: BasePart?
					if h and not h:GetAttribute("HelmHid") then
						h:SetAttribute("HelmHid", h.Transparency)
						h.Transparency = 1
					end
				end
			end
		end
	else
		-- no helm: show anything a helm hid
		for _, d in char:GetDescendants() do
			if d:IsA("BasePart") and d:GetAttribute("HelmHid") ~= nil then
				d.Transparency = d:GetAttribute("HelmHid")
				d:SetAttribute("HelmHid", nil)
			end
		end
	end

	local torso = part("UpperTorso") or part("Torso")
	local chest = worn.Chest
	if chest and torso then
		local l, trim, trimMat = style(chest)
		local ts = torso.Size
		piece(model, torso, "Cuirass", Vector3.new(ts.X * 1.08, ts.Y * 0.92, ts.Z * 1.18), l.color, l.mat, CFrame.new(0, ts.Y * 0.02, 0))
		piece(model, torso, "Belt", Vector3.new(ts.X * 1.12, ts.Y * 0.14, ts.Z * 1.24), trim, trimMat, CFrame.new(0, -ts.Y * 0.4, 0))
		if chest.look == "Gilded" or chest.look == "Cloth" then
			-- a short cape down the back
			local capeCol = chest.look == "Gilded" and Color3.fromRGB(130, 26, 34) or l.color
			piece(model, torso, "Cape", Vector3.new(ts.X * 0.95, ts.Y * 1.6, 0.08), capeCol, Enum.Material.Fabric, CFrame.new(0, -ts.Y * 0.32, ts.Z * 0.64) * CFrame.Angles(math.rad(-6), 0, 0))
		elseif chest.look == "Bone" then
			for k = 0, 2 do
				piece(model, torso, "Rib", Vector3.new(ts.X * 1.12, ts.Y * 0.07, 0.12), l.color, l.mat, CFrame.new(0, ts.Y * (0.22 - k * 0.18), -ts.Z * 0.62))
			end
		end
		for side = -1, 1, 2 do
			local arm = part(side < 0 and "LeftUpperArm" or "RightUpperArm") or part(side < 0 and "Left Arm" or "Right Arm")
			if arm then
				local as = arm.Size
				local up = arm.Name:find("Upper") and as.Y * 0.32 or as.Y * 0.38
				piece(model, arm, "Pauldron", Vector3.new(as.X * 1.7, as.X * 1.2, as.Z * 1.7), l.color, l.mat, CFrame.new(side * as.X * 0.12, up, 0), Enum.PartType.Ball)
				piece(model, arm, "PauldronTrim", Vector3.new(as.X * 1.5, as.X * 0.18, as.Z * 1.5), trim, trimMat, CFrame.new(side * as.X * 0.12, up - as.X * 0.25, 0))
				if chest.look == "Bone" then
					for k = -1, 1 do
						piece(model, arm, "Spike", Vector3.new(as.X * 0.18, as.X * 0.7, as.X * 0.18), l.color, l.mat,
							CFrame.new(side * as.X * 0.3, up + as.X * 0.55, k * as.Z * 0.35) * CFrame.Angles(0, 0, math.rad(-side * 25)))
					end
				elseif chest.look == "Crystal" then
					piece(model, arm, "Shard", Vector3.new(as.X * 0.3, as.X * 0.9, as.X * 0.3), l.color, Enum.Material.Neon,
						CFrame.new(side * as.X * 0.35, up + as.X * 0.6, 0) * CFrame.Angles(0, 0, math.rad(-side * 20)))
				end
			end
		end
	end

	local gloves = worn.Gloves
	if gloves then
		local l, trim, trimMat = style(gloves)
		for _, n in { "LeftLowerArm", "RightLowerArm", "Left Arm", "Right Arm" } do
			local arm = part(n)
			if arm and (n:find("Lower") or not part("LeftLowerArm")) then
				local as = arm.Size
				local y = n:find("Lower") and -as.Y * 0.1 or -as.Y * 0.28
				piece(model, arm, "Bracer", Vector3.new(as.X * 1.18, as.Y * (n:find("Lower") and 0.7 or 0.36), as.Z * 1.18), l.color, l.mat, CFrame.new(0, y, 0))
				piece(model, arm, "BracerTrim", Vector3.new(as.X * 1.24, as.Y * 0.1, as.Z * 1.24), trim, trimMat, CFrame.new(0, y + as.Y * (n:find("Lower") and 0.32 or 0.16), 0))
			end
		end
	end

	local boots = worn.Boots
	if boots then
		local l, trim, trimMat = style(boots)
		for _, n in { "LeftLowerLeg", "RightLowerLeg", "Left Leg", "Right Leg" } do
			local leg = part(n)
			if leg and (n:find("Lower") or not part("LeftLowerLeg")) then
				local ls = leg.Size
				local y = n:find("Lower") and -ls.Y * 0.05 or -ls.Y * 0.28
				piece(model, leg, "Greave", Vector3.new(ls.X * 1.16, ls.Y * (n:find("Lower") and 0.85 or 0.42), ls.Z * 1.16), l.color, l.mat, CFrame.new(0, y, 0))
				piece(model, leg, "GreaveTrim", Vector3.new(ls.X * 1.22, ls.Y * 0.1, ls.Z * 1.22), trim, trimMat, CFrame.new(0, y + ls.Y * (n:find("Lower") and 0.4 or 0.2), 0))
			end
		end
	end

	local charm = worn.Charm
	if charm and torso then
		local _, trim = style(charm)
		local ts = torso.Size
		local gem = piece(model, torso, "Charm", Vector3.new(0.34, 0.34, 0.34), trim, Enum.Material.Neon,
			CFrame.new(0, ts.Y * 0.22, -ts.Z * (chest and 0.62 or 0.52)) * CFrame.Angles(0, 0, math.rad(45)))
		local light = Instance.new("PointLight")
		light.Color = trim
		light.Range = 5
		light.Brightness = 0.8
		light.Parent = gem
	end

	model.Parent = char
end

-- ===== cosmetics: aura and trail ===========================================
-- Looks only, set by the server as CosmeticAura / CosmeticTrail attributes.
local function buildAura(char: Model)
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end
	for _, n in { "CosmeticAura", "CosmeticAuraLight" } do
		local old = root:FindFirstChild(n)
		if old then old:Destroy() end
	end
	local oldShell = char:FindFirstChild("CosmeticAuraShell")
	if oldShell then oldShell:Destroy() end
	local it = Cosmetics.ITEMS[char:GetAttribute("CosmeticAura") or ""]
	if not it or it.Free or not it.Rate then return end
	-- an invisible shell around the body: particles start on its surface, so
	-- they drift around the hero instead of hiding inside the torso
	local shell = Instance.new("Part")
	shell.Name = "CosmeticAuraShell"
	shell.Size = Vector3.new(3.6, 5.4, 3)
	shell.Transparency = 1
	shell.CanCollide = false; shell.CanQuery = false; shell.CanTouch = false
	shell.Massless = true
	shell.CastShadow = false
	shell.CFrame = root.CFrame * CFrame.new(0, -0.4, 0)
	local w = Instance.new("WeldConstraint"); w.Part0 = root; w.Part1 = shell; w.Parent = shell
	shell.Parent = char
	local pe = Instance.new("ParticleEmitter")
	pe.Shape = Enum.ParticleEmitterShape.Box
	pe.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	pe.Name = "CosmeticAura"
	pe.Texture = it.Texture or "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = Cosmetics.sequence(it)
	local smoky = it.Texture ~= nil and it.Texture:find("smoke") ~= nil
	pe.LightEmission = smoky and 0.2 or 1
	pe.Rate = (it.Rate or 6) * 2
	pe.Lifetime = NumberRange.new(1.4, 2.4)
	pe.Speed = NumberRange.new((it.Speed or 1) * 0.6, (it.Speed or 1) * 1.4)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Acceleration = Vector3.new(0, it.Rise or 1, 0)
	pe.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.25, smoky and 1.4 or 0.7), NumberSequenceKeypoint.new(1, 0),
	})
	pe.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(0.25, smoky and 0.45 or 0), NumberSequenceKeypoint.new(1, 1),
	})
	pe.LightInfluence = 0
	pe.Brightness = smoky and 1 or 2
	pe.Rotation = NumberRange.new(0, 360)
	pe.RotSpeed = NumberRange.new(-40, 40)
	pe.Parent = shell
	local light = Instance.new("PointLight")
	light.Name = "CosmeticAuraLight"
	light.Color = it.Colors[1]
	light.Brightness = smoky and 0.3 or 1
	light.Range = 10
	light.Parent = root
end

local function buildTrail(char: Model)
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end
	for _, n in { "CosmeticTrail", "CosmeticTrailA0", "CosmeticTrailA1" } do
		local old = root:FindFirstChild(n)
		if old then old:Destroy() end
	end
	local it = Cosmetics.ITEMS[char:GetAttribute("CosmeticTrail") or ""]
	if not it or it.Free then return end
	local a0 = Instance.new("Attachment"); a0.Name = "CosmeticTrailA0"; a0.Position = Vector3.new(0, 0.9, 0.3); a0.Parent = root
	local a1 = Instance.new("Attachment"); a1.Name = "CosmeticTrailA1"; a1.Position = Vector3.new(0, -2.2, 0.3); a1.Parent = root
	local tr = Instance.new("Trail")
	tr.Name = "CosmeticTrail"
	tr.Attachment0 = a0; tr.Attachment1 = a1
	tr.Color = Cosmetics.sequence(it)
	tr.Lifetime = 0.45
	tr.MinLength = 0.15
	tr.LightEmission = 0.7
	tr.LightInfluence = 0.2
	tr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) })
	tr.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0.2) })
	tr.Parent = root
end

local function equip(rig: Rig)
	local char = rig.char
	for _, name in { "EquippedWeapon", "EquippedShield" } do
		local old = char:FindFirstChild(name)
		if old then old:Destroy() end
	end
	local hand = (char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")) :: BasePart?
	local forearm = (char:FindFirstChild("LeftLowerArm") or char:FindFirstChild("Left Arm")) :: BasePart?
	if not hand then return end
	rig.family = familyOf(char)
	local g = GRIPS[rig.family] or GRIPS.Sword
	pcall(buildWeapon, hand, rig.family)
	if g.shield and forearm then pcall(buildShield, forearm) end
end

local function playSwing(rig: Rig)
	local now = os.clock()
	local g = GRIPS[rig.family] or GRIPS.Sword
	local order = COMBOS[g.anim] or COMBOS.slash
	local interval = (rig.char:GetAttribute("AttackInterval") :: number?) or 0.45
	-- the combo carries on while attacks keep coming, and starts over after a pause
	if now - rig.lastSwing > interval + 0.6 then rig.combo = 0 end
	rig.combo = rig.combo % #order + 1
	rig.lastSwing = now
	rig.swingKind = order[rig.combo]
	rig.swingAt = now
	rig.swingTime = math.clamp(interval * 0.9, 0.24, 0.6)
	rig.arcDone = false
end

-- ===== dodge roll: a forward somersault around the hips =====
local ROLL_TIME = 0.36
local ROLL_JOINTS = {
	root = { "LowerTorso", "Root" },
	rh = { "RightUpperLeg", "RightHip" }, lh = { "LeftUpperLeg", "LeftHip" },
	rk = { "RightLowerLeg", "RightKnee" }, lk = { "LeftLowerLeg", "LeftKnee" },
}
local ROLL_TUCK: { [string]: Rot } = {
	rh = { 85, 0, 0 }, lh = { 85, 0, 0 }, rk = { -115, 0, 0 }, lk = { -115, 0, 0 },
	rs = { 70, -20, 0 }, ls = { 70, 20, 0 }, re = { 95, 0, 0 }, le = { 95, 0, 0 },
	neck = { -30, 0, 0 },
}

-- returns true while the roll owns the pose
stepRoll = function(rig: Rig, now: number): boolean
	local a = (now - rig.rollAt) / ROLL_TIME
	if a < 0 or a >= 1 then return false end
	local char = rig.char
	local e = smooth(a)
	-- tuck in over the first fifth, open out over the last fifth
	local w = math.min(1, a / 0.2, (1 - a) / 0.2)
	for key, r in ROLL_TUCK do
		local spec = ROLL_JOINTS[key] or JOINTS[key]
		local part = char:FindFirstChild(spec[1])
		local j = part and part:FindFirstChild(spec[2])
		if j and (j:IsA("Motor6D") or j:IsA("AnimationConstraint")) then
			(j :: any).Transform = (j :: any).Transform:Lerp(rotOf(r), w)
		end
	end
	local lt = char:FindFirstChild("LowerTorso")
	local root = lt and lt:FindFirstChild("Root")
	if root and (root:IsA("Motor6D") or root:IsA("AnimationConstraint")) then
		(root :: any).Transform = CFrame.new(0, -1.3 * math.sin(math.pi * a), 0)
			* CFrame.Angles(-2 * math.pi * e, 0, 0) * (root :: any).Transform
	end
	return true
end

local function stepRig(rig: Rig, dt: number)
	local char = rig.char
	local g = GRIPS[rig.family] or GRIPS.Sword
	local melee = g.anim ~= "cast"
	local now = os.clock()

	-- armed stance fades in while in a run (Hub heroes walk relaxed)
	local armed = char:GetAttribute("WeaponFamily") ~= nil
	rig.stance += ((armed and 1 or 0) - rig.stance) * math.min(1, dt * 6)
	local want = (char:GetAttribute("Blocking") == true and g.shield) and 1 or 0
	rig.guard += (want - rig.guard) * math.min(1, dt * 16)

	-- base pose: stance, blended toward the guard while blocking
	local stance = melee and STANCE or STANCE_RANGED
	local base: Pose = {}
	for key in JOINTS do
		local s = stance[key] or ZERO
		local gd = GUARD[key]
		base[key] = gd and lerpRot(s, gd, rig.guard) or s
	end

	-- the swing, if one is playing
	local pose = base
	local swingW = 0
	if rig.swingKind then
		local a = (math.max(now, rig.freezeUntil) - rig.swingAt) / rig.swingTime
		if a >= 1 then
			rig.swingKind = nil
		else
			local keys = SWINGS[rig.swingKind]
			pose = sample(keys, a, base)
			swingW = 1
			local arc = ARCS[rig.swingKind]
			if arc and not rig.arcDone and a >= arc.at then
				rig.arcDone = true
				local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root then
					-- the hero's slash colour (a cosmetic)
					local look = Cosmetics.ITEMS[char:GetAttribute("CosmeticSlash") or ""]
					local seq = look and Cosmetics.sequence(look) or nil
					local tint = look and look.Colors[1]:Lerp(Color3.new(1, 1, 1), 0.45) or nil
					task.spawn(spawnArc, root, arc, math.max(0.1, rig.swingTime * arc.span), seq, tint)
				end
			end
		end
	end

	local rolling = stepRoll(rig, now)
	local armW = math.max(rig.stance * 0.85, rig.guard, swingW)
	if armW < 0.01 or rolling then return end
	for key in JOINTS do
		local j = joint(char, key)
		if not j then continue end
		local r = pose[key]
		if not r then continue end
		local cf = rotOf(r)
		if ARM[key] then
			j.Transform = j.Transform:Lerp(cf, armW)
		elseif r[1] ~= 0 or r[2] ~= 0 or r[3] ~= 0 then
			-- torso and head: add the lean and twist on top of the walk
			j.Transform = CFrame.new():Lerp(cf, armW) * j.Transform
		end
	end
end

local function setup(char: Model)
	if rigs[char] then return end
	local t0 = os.clock()
	while not (char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")) do
		if os.clock() - t0 > 6 or not char.Parent then return end
		task.wait(0.1)
	end
	local rig: Rig = {
		char = char, family = "Sword", swingAt = -math.huge, swingKind = nil, swingTime = 0.4,
		combo = 0, lastSwing = -math.huge, guard = 0, stance = 0, arcDone = true,
		rollAt = -math.huge, freezeUntil = -math.huge,
	}
	rigs[char] = rig
	equip(rig)
	char:GetAttributeChangedSignal("WeaponFamily"):Connect(function() equip(rig) end)
	char:GetAttributeChangedSignal("HeroFamily"):Connect(function() equip(rig) end)
	pcall(buildArmor, char)
	char:GetAttributeChangedSignal("GearLook"):Connect(function() pcall(buildArmor, char) end)
	pcall(buildAura, char)
	pcall(buildTrail, char)
	char:GetAttributeChangedSignal("CosmeticAura"):Connect(function() pcall(buildAura, char) end)
	char:GetAttributeChangedSignal("CosmeticTrail"):Connect(function() pcall(buildTrail, char) end)
	-- (not AncestryChanged: the character can be briefly un-parented on teleport)
	char.Destroying:Connect(function() rigs[char] = nil end)
end

local function watchPlayer(plr: Player)
	if plr.Character then task.spawn(setup, plr.Character) end
	plr.CharacterAdded:Connect(function(char) task.spawn(setup, char) end)
end

-- a soft warm light around the player, as strong as the biome is unexplored
-- (LightingController sets Lighting's CarryLight attribute, 0..1)
local Lighting = game:GetService("Lighting")
local function updateCarryLight()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local light = root:FindFirstChild("CarryLight") :: PointLight?
	if not light then
		local l = Instance.new("PointLight")
		l.Name = "CarryLight"
		l.Color = Color3.fromRGB(255, 196, 140)
		l.Shadows = false
		l.Parent = root
		light = l
	end
	local w = (Lighting:GetAttribute("CarryLight") :: number?) or 0
	light.Enabled = w > 0.05
	light.Brightness = 0.6 + 0.9 * w
	light.Range = 16 + 10 * w
end

function EquipmentController:Init(c)
	ctx = c
	-- fetch the generated gear and pickup textures up front, so a weapon is not
	-- drawn untextured the first time it is equipped
	task.spawn(function()
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		if not assets then return end
		local list = {}
		for _, name in { "Gear", "Pickups" } do
			local folder = assets:FindFirstChild(name)
			if folder then table.insert(list, folder) end
		end
		pcall(function() game:GetService("ContentProvider"):PreloadAsync(list) end)
	end)

	for _, plr in Players:GetPlayers() do watchPlayer(plr) end
	Players.PlayerAdded:Connect(watchPlayer)

	RunService.PreSimulation:Connect(function(dt)
		for _, rig in rigs do
			if rig.char.Parent then stepRig(rig, dt) end
		end
	end)

	-- the local hero swings at once (prediction); others when the server says so
	if ctx then
		ctx.triggerSwing = function()
			local rig = player.Character and rigs[player.Character]
			if rig then playSwing(rig) end
		end
		ctx.playSwingFor = function(char: Model)
			local rig = rigs[char]
			if rig then playSwing(rig) end
		end
		ctx.playRollFor = function(char: Model)
			local rig = rigs[char]
			if rig then
				rig.rollAt = os.clock()
				rig.swingKind = nil
			end
		end
		-- hitstop: hold the local hero's swing still for a beat when it connects
		ctx.hitstop = function(dur: number)
			local rig = player.Character and rigs[player.Character]
			if not rig or not rig.swingKind then return end
			local now = os.clock()
			if now < rig.freezeUntil then return end
			rig.freezeUntil = now + dur
			rig.swingAt += dur
		end
	end

	player.CharacterAdded:Connect(function(char)
		char:WaitForChild("HumanoidRootPart", 10)
		updateCarryLight()
	end)
	Lighting:GetAttributeChangedSignal("CarryLight"):Connect(updateCarryLight)
	task.spawn(updateCarryLight)
end


return EquipmentController
