--!strict
-- EquipmentController
-- Dresses every hero in the server with their gear and animates how they hold
-- and use it. All of it is cosmetic and built on each client; combat is
-- server-authoritative.
--
-- Gear: the weapon (its model follows the character's WeaponFamily attribute)
-- sits in the right fist; daggers come in pairs, one in each hand. Generated
-- meshes from ReplicatedStorage/Assets/Gear are used when the place has them,
-- otherwise simple Parts.
--
-- Poses are layered over the default walk and idle every PreSimulation step
-- (after the Animator has written the joints):
--   stance   the weapon held ready, the off hand up in a fighting guard
--   swing    a three-hit melee combo: forehand, backhand, overhead chop
--   cast     ranged and magic weapons thrust the weapon toward the target
--   ability  whole-body moves for class abilities: a two-turn spin
--            (Whirlwind), a two-handed overhead call (Meteor), a low lunge (Dash)
-- Swing length follows the weapon's real attack interval (the server publishes
-- AttackInterval on the character), and the slash arc follows the blade's path.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Cosmetics = require(ReplicatedStorage.Shared.Cosmetics)
local Classes = require(ReplicatedStorage.Shared.Classes)

local player = Players.LocalPlayer
local EquipmentController = {}
local ctx

local rad = math.rad

local ScytheModel = require(ReplicatedStorage.Shared.ScytheModel)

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
-- `dual` whether the off hand carries a second one, `anim` the attack animation.
type Grip = { len: number, grip: number, hold: string, dual: boolean?, anim: string }
local GRIPS: { [string]: Grip } = {
	Sword = { len = 4.2, grip = 0.12, hold = "blade", anim = "slash" },
	Axe = { len = 3.6, grip = 0.1, hold = "blade", anim = "heavy" },
	Mace = { len = 3.2, grip = 0.1, hold = "blade", anim = "heavy" },
	Dagger = { len = 2.0, grip = 0.16, hold = "blade", dual = true, anim = "slash" },
	Wand = { len = 2.0, grip = 0.14, hold = "blade", anim = "cast" },
	Spear = { len = 7, grip = 0.32, hold = "upright", anim = "slash" },
	Scythe = { len = 6, grip = 0.34, hold = "upright", anim = "heavy" },
	Staff = { len = 6, grip = 0.34, hold = "upright", anim = "staff" },
	Bow = { len = 4.6, grip = 0.4, hold = "upright", anim = "draw" },
	Crossbow = { len = 3, grip = 0.3, hold = "gun", anim = "aim" },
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

local function buildWeapon(hand: BasePart, family: string, name: string?): Model
	local model = Instance.new("Model")
	model.Name = name or "EquippedWeapon"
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

	-- the scythe is built from parts (its generated mesh was a pickaxe)
	local built: Model? = nil
	local mesh
	if family == "Scythe" then
		built = ScytheModel.build(g.len)
		mesh = (built :: Model).PrimaryPart
	else
		mesh = gearMesh(family, g.len)
	end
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
		if built then built.Parent = model end
	end

	model.Parent = hand.Parent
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

-- weapon held ready: sword arm bent with the blade up, the off hand raised in
-- a loose fist in front of the chest
local STANCE: Pose = {
	rs = { 18, -8, 0 }, re = { 62, 0, 0 }, rw = { -8, 0, 0 },
	ls = { 30, 22, 0 }, le = { 78, 0, 0 },
}
-- twin daggers: both blades held up and forward, mirrored
local STANCE_DUAL: Pose = {
	rs = { 22, -10, 0 }, re = { 66, 0, 0 }, rw = { -8, 0, 0 },
	ls = { 22, 10, 0 }, le = { 66, 0, 0 }, lw = { -8, 0, 0 },
}
-- ranged/magic stance: weapon hand lower, off hand relaxed
local STANCE_RANGED: Pose = {
	rs = { 12, -6, 0 }, re = { 40, 0, 0 },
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
	-- staff: raised high in both hands, then driven down and forward at the target
	staff = {
		{ t = 0.0, p = {} },
		{ t = 0.3, p = { rs = { 160, -8, 0 }, re = { 20, 0, 0 }, ls = { 150, 12, 0 }, le = { 30, 0, 0 },
			waist = { -10, 0, 0 }, neck = { -12, 0, 0 } } },
		{ t = 0.5, p = { rs = { 70, -6, 0 }, re = { 10, 0, 0 }, ls = { 80, 20, 0 }, le = { 20, 0, 0 },
			waist = { 18, 0, 0 }, neck = { 10, 0, 0 } } },
		{ t = 0.7, p = { rs = { 66, -6, 0 }, re = { 12, 0, 0 }, ls = { 70, 20, 0 }, le = { 24, 0, 0 },
			waist = { 14, 0, 0 }, neck = { 8, 0, 0 } } },
		{ t = 1.0, p = {} },
	},
	-- bow: turned side-on, bow arm out, the string hand drawn back to the chest
	-- and loosed
	draw = {
		{ t = 0.0, p = {} },
		{ t = 0.22, p = { rs = { 88, -6, 0 }, re = { 6, 0, 0 }, ls = { 84, 34, 0 }, le = { 70, 0, 0 },
			waist = { 0, -16, 0 }, neck = { 0, 16, 0 } } },
		{ t = 0.5, p = { rs = { 90, -4, 0 }, re = { 2, 0, 0 }, ls = { 90, 52, 0 }, le = { 128, 0, 0 },
			waist = { 0, -20, 0 }, neck = { 0, 20, 0 } } },
		{ t = 0.58, p = { rs = { 92, -4, 0 }, re = { 4, 0, 0 }, ls = { 74, 72, -10 }, le = { 30, 0, 0 },
			waist = { 0, -18, 0 }, neck = { 0, 18, 0 } } },
		{ t = 1.0, p = {} },
	},
	-- crossbow: braced at the shoulder, both hands on it, a kick on the shot
	aim = {
		{ t = 0.0, p = {} },
		{ t = 0.25, p = { rs = { 88, -12, 0 }, re = { 18, 0, 0 }, ls = { 80, 36, 0 }, le = { 62, 0, 0 },
			waist = { 0, -8, 0 }, neck = { 4, 8, 0 } } },
		{ t = 0.42, p = { rs = { 104, -12, 0 }, re = { 30, 0, 0 }, ls = { 92, 36, 0 }, le = { 70, 0, 0 },
			waist = { -6, -8, 0 }, neck = { -4, 8, 0 } } },
		{ t = 0.6, p = { rs = { 90, -12, 0 }, re = { 20, 0, 0 }, ls = { 82, 36, 0 }, le = { 64, 0, 0 },
			waist = { 0, -8, 0 }, neck = { 2, 8, 0 } } },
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
-- Ability moves: keyframes like the swings, plus `spin` (turns of the whole
-- body over [from, to] of the move) and `dip` (how far the hips drop).
-- `leap` carries the body from where it took off (the server has already moved
-- the hero) up through an arc of `lift` studs, landing at `land` of the move.
type AbilityAnim = { time: number, keys: { Key }, spin: { turns: number, from: number, to: number }?, dip: number?,
	leap: { lift: number, land: number }? }

-- quick repeated motions (thrusts, fanning) as keyframes
local function repeatKeys(count: number, from: number, to: number, a: Pose, b: Pose, finish: { Key }?): { Key }
	local keys: { Key } = { { t = 0, p = {} } }
	local step = (to - from) / (count * 2)
	for i = 0, count * 2 - 1 do
		table.insert(keys, { t = from + step * (i + 1), p = (i % 2 == 0) and a or b })
	end
	for _, k in finish or {} do table.insert(keys, k) end
	table.insert(keys, { t = 1, p = {} })
	return keys
end
local ABILITY_ANIMS: { [string]: AbilityAnim } = {
	-- both arms flung out, weapon flat, two full turns
	Whirlwind = {
		time = 0.68, dip = 0.55,
		spin = { turns = 2, from = 0.1, to = 0.86 },
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.1, p = { rs = { 70, 70, 0 }, re = { 60, 0, 0 }, rw = { -40, 0, 0 },
				ls = { 40, -30, 0 }, le = { 70, 0, 0 }, waist = { 6, 40, 0 }, neck = { 0, -20, 0 } } },
			{ t = 0.2, p = { rs = { 88, -88, 0 }, re = { 4, 0, 0 }, rw = { -80, 0, 0 },
				ls = { 80, 88, 0 }, le = { 8, 0, 0 }, waist = { 10, -10, 0 }, neck = { 0, 0, 0 } } },
			{ t = 0.82, p = { rs = { 88, -88, 0 }, re = { 4, 0, 0 }, rw = { -80, 0, 0 },
				ls = { 80, 88, 0 }, le = { 8, 0, 0 }, waist = { 10, -10, 0 } } },
			{ t = 1.0, p = {} },
		},
	},
	-- both hands raised to the sky, then hurled forward
	Meteor = {
		time = 0.75, dip = 0.25,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.34, p = { rs = { 168, -18, 0 }, re = { 22, 0, 0 }, rw = { 10, 0, 0 },
				ls = { 168, 18, 0 }, le = { 22, 0, 0 }, lw = { 10, 0, 0 }, waist = { -14, 0, 0 }, neck = { -22, 0, 0 } } },
			{ t = 0.46, p = { rs = { 172, -14, 0 }, re = { 16, 0, 0 },
				ls = { 172, 14, 0 }, le = { 16, 0, 0 }, waist = { -16, 0, 0 }, neck = { -24, 0, 0 } } },
			{ t = 0.6, p = { rs = { 96, -6, 0 }, re = { 0, 0, 0 }, rw = { -20, 0, 0 },
				ls = { 96, 6, 0 }, le = { 0, 0, 0 }, lw = { -20, 0, 0 }, waist = { 20, 0, 0 }, neck = { 10, 0, 0 } } },
			{ t = 1.0, p = {} },
		},
	},
	-- a low lunge, weapon driven forward, off arm swept back
	Dash = {
		time = 0.42, dip = 0.7,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.14, p = { rs = { 40, -20, 0 }, re = { 100, 0, 0 }, ls = { -10, 10, -20 }, le = { 30, 0, 0 },
				waist = { 18, 10, 0 } } },
			{ t = 0.34, p = { rs = { 96, 4, 0 }, re = { 0, 0, 0 }, rw = { -70, 0, 0 },
				ls = { -40, 14, -30 }, le = { 20, 0, 0 }, waist = { 32, -6, 0 }, neck = { -20, 0, 0 } } },
			{ t = 0.7, p = { rs = { 90, 4, 0 }, re = { 6, 0, 0 }, rw = { -70, 0, 0 },
				ls = { -36, 14, -30 }, le = { 20, 0, 0 }, waist = { 26, -6, 0 }, neck = { -16, 0, 0 } } },
			{ t = 1.0, p = {} },
		},
	},
	-- out of the shadow, low, blade driven into the back
	Shadowstep = {
		time = 0.5, dip = 0.9,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.14, p = { rs = { 60, -30, 0 }, re = { 115, 0, 0 }, ls = { 20, 20, 0 }, le = { 80, 0, 0 },
				waist = { 22, 18, 0 }, neck = { -10, -10, 0 } } },
			{ t = 0.32, p = { rs = { 75, 10, 0 }, re = { 0, 0, 0 }, rw = { -85, 0, 0 }, ls = { 60, 12, 0 }, le = { 10, 0, 0 }, lw = { -80, 0, 0 },
				waist = { 36, -12, 0 }, neck = { -25, 0, 0 } } },
			{ t = 0.62, p = { rs = { 70, 10, 0 }, re = { 6, 0, 0 }, rw = { -85, 0, 0 }, ls = { 55, 12, 0 }, le = { 14, 0, 0 }, lw = { -80, 0, 0 },
				waist = { 32, -12, 0 }, neck = { -22, 0, 0 } } },
			{ t = 1.0, p = {} },
		},
	},
	-- both hands raised, then slammed down on the ground
	FrostNova = {
		time = 0.65, dip = 0.9,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.3, p = { rs = { 160, -25, 0 }, re = { 30, 0, 0 }, ls = { 160, 25, 0 }, le = { 30, 0, 0 },
				waist = { -14, 0, 0 }, neck = { -18, 0, 0 } } },
			{ t = 0.45, p = { rs = { 38, -32, 0 }, re = { 0, 0, 0 }, rw = { 30, 0, 0 }, ls = { 38, 32, 0 }, le = { 0, 0, 0 }, lw = { 30, 0, 0 },
				waist = { 38, 0, 0 }, neck = { 14, 0, 0 } } },
			{ t = 0.72, p = { rs = { 36, -32, 0 }, re = { 4, 0, 0 }, ls = { 36, 32, 0 }, le = { 4, 0, 0 },
				waist = { 34, 0, 0 }, neck = { 12, 0, 0 } } },
			{ t = 1.0, p = {} },
		},
	},
	-- a crouch, a leap with the axe overhead, a crushing landing
	Leap = {
		time = 0.72, dip = 0.4, leap = { lift = 7, land = 0.6 },
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.1, p = { rs = { -25, -10, 0 }, re = { 30, 0, 0 }, ls = { -25, 10, 0 }, le = { 30, 0, 0 }, waist = { 26, 0, 0 } } },
			{ t = 0.34, p = { rs = { 172, -8, 0 }, re = { 45, 0, 0 }, rw = { -20, 0, 0 }, ls = { 165, 12, 0 }, le = { 45, 0, 0 },
				waist = { -18, 0, 0 }, neck = { -12, 0, 0 } } },
			{ t = 0.6, p = { rs = { 50, 0, 0 }, re = { 0, 0, 0 }, rw = { -60, 0, 0 }, ls = { 40, 12, 0 }, le = { 20, 0, 0 },
				waist = { 42, 0, 0 }, neck = { 20, 0, 0 } } },
			{ t = 0.82, p = { rs = { 46, 0, 0 }, re = { 4, 0, 0 }, rw = { -60, 0, 0 }, ls = { 36, 12, 0 }, le = { 20, 0, 0 },
				waist = { 38, 0, 0 }, neck = { 16, 0, 0 } } },
			{ t = 1.0, p = {} },
		},
	},
	-- five fast spear thrusts, then a full lunge
	Flurry = {
		time = 0.68, dip = 0.5,
		keys = repeatKeys(5, 0.02, 0.62,
			{ rs = { 50, -8, 0 }, re = { 105, 0, 0 }, ls = { 40, 20, 0 }, le = { 70, 0, 0 }, waist = { 10, 14, 0 } },
			{ rs = { 92, 2, 0 }, re = { 0, 0, 0 }, rw = { -75, 0, 0 }, ls = { 30, 18, 0 }, le = { 60, 0, 0 }, waist = { 16, -10, 0 } },
			{ { t = 0.78, p = { rs = { 95, 2, 0 }, re = { 0, 0, 0 }, rw = { -75, 0, 0 }, ls = { -40, 14, -30 }, le = { 20, 0, 0 },
				waist = { 32, -10, 0 }, neck = { -18, 0, 0 } } } }),
	},
	-- the gun held out level, the off hand fanning the hammer six times
	Fan = {
		time = 0.5, dip = 0.3,
		keys = repeatKeys(6, 0.05, 0.42,
			{ rs = { 90, 0, 0 }, re = { 0, 0, 0 }, rw = { 0, 0, 0 }, ls = { 82, -22, 0 }, le = { 55, 0, 0 }, waist = { 0, -12, 0 } },
			{ rs = { 96, 0, 0 }, re = { 0, 0, 0 }, rw = { 0, 0, 0 }, ls = { 72, -4, 0 }, le = { 25, 0, 0 }, waist = { 0, -12, 0 } },
			{ { t = 0.6, p = { rs = { 90, 0, 0 }, re = { 0, 0, 0 }, ls = { 70, -10, 0 }, le = { 40, 0, 0 }, waist = { 0, -12, 0 } } } }),
	},
	-- one great low sweep of the scythe, all the way round
	SoulHarvest = {
		time = 0.7, dip = 0.8,
		spin = { turns = 1, from = 0.18, to = 0.72 },
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.16, p = { rs = { 40, 70, 0 }, re = { 30, 0, 0 }, ls = { 40, 40, 0 }, le = { 40, 0, 0 }, waist = { 12, 45, 0 } } },
			{ t = 0.3, p = { rs = { 65, -85, 0 }, re = { 5, 0, 0 }, rw = { -80, 0, 0 }, ls = { 60, 80, 0 }, le = { 20, 0, 0 },
				waist = { 22, -12, 0 } } },
			{ t = 0.76, p = { rs = { 65, -85, 0 }, re = { 5, 0, 0 }, rw = { -80, 0, 0 }, ls = { 60, 80, 0 }, le = { 20, 0, 0 },
				waist = { 22, -12, 0 } } },
			{ t = 1.0, p = {} },
		},
	},
	-- arms flung up to the sky and held while the storm breaks
	Storm = {
		time = 1.3, dip = 0.2,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.15, p = { rs = { 168, -38, 0 }, re = { 10, 0, 0 }, rw = { 20, 0, 0 }, ls = { 168, 38, 0 }, le = { 10, 0, 0 }, lw = { 20, 0, 0 },
				waist = { -16, 0, 0 }, neck = { -32, 0, 0 } } },
			{ t = 0.85, p = { rs = { 172, -34, 0 }, re = { 14, 0, 0 }, ls = { 172, 34, 0 }, le = { 14, 0, 0 },
				waist = { -18, 0, 0 }, neck = { -34, 0, 0 } } },
			{ t = 1.0, p = {} },
		},
	},
}

-- each attack animation's combo order
local COMBOS: { [string]: { string } } = {
	slash = { "slashR", "slashL", "chop" },
	heavy = { "chop", "slashR" },
	cast = { "cast" },
	staff = { "staff" },
	draw = { "draw" },
	aim = { "aim" },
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
	stance: number,
	abilityKind: string?,
	abilityAt: number,
	abilityDist: number,
	arcDone: boolean,
	rollAt: number,
	freezeUntil: number,
	hurtAt: number,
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
	Iron = { color = Color3.fromRGB(112, 118, 130), mat = Enum.Material.Metal },
	Cloth = { color = Color3.fromRGB(64, 56, 82), mat = Enum.Material.Fabric },
	Gem = { color = Color3.fromRGB(200, 200, 210), mat = Enum.Material.Neon },
	Bone = { color = Color3.fromRGB(222, 212, 186), mat = Enum.Material.Limestone },
	Gilded = { color = Color3.fromRGB(190, 146, 58), mat = Enum.Material.Metal },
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
	local heroClass = Classes[char:GetAttribute("HeroOutfit") or ""]
	local classCol = heroClass and heroClass.Color or RARITY_TRIM.Common
	local function style(w)
		local l = LOOKS[w.look] or LOOKS.Leather
		if w.rarity == "Class" then
			-- the hero's own outfit: cloth takes the class colour, trims match it
			if w.look == "Cloth" then
				l = { color = classCol:Lerp(Color3.new(0, 0, 0), 0.45), mat = Enum.Material.Fabric }
			end
			return l, classCol:Lerp(Color3.fromRGB(200, 190, 170), 0.35), Enum.Material.Metal
		end
		local trim = (w.set and SET_TRIM[w.set]) or RARITY_TRIM[w.rarity] or RARITY_TRIM.Common
		-- trims are polished metal; only small accents (eyes, gems) glow
		local trimMat = Enum.Material.Metal
		return l, trim, trimMat
	end

	local BALL, CYL = Enum.PartType.Ball, Enum.PartType.Cylinder
	local dark = function(c: Color3, k: number) return c:Lerp(Color3.new(0, 0, 0), k) end

	-- ===== helm =====
	local head = part("Head")
	local helm = worn.Helm
	if helm and head then
		local l, trim, trimMat = style(helm)
		local hs = head.Size
		local d = math.max(hs.X, hs.Z) * 1.18
		if helm.look == "Crystal" then
			-- a circlet of shards instead of a dome
			piece(model, head, "Circlet", Vector3.new(hs.Y * 0.12, d * 0.98, d * 0.98), trim, trimMat, CFrame.new(0, hs.Y * 0.32, 0) * CFrame.Angles(0, 0, math.rad(90)), CYL)
			for i = 0, 4 do
				local a = math.rad(-60 + i * 30)
				piece(model, head, "Shard", Vector3.new(hs.X * 0.12, hs.Y * (i == 2 and 0.6 or 0.38), hs.X * 0.12), l.color, Enum.Material.Neon,
					CFrame.Angles(0, a, 0) * CFrame.new(0, hs.Y * 0.55, -d * 0.48) * CFrame.Angles(math.rad(-12), 0, math.rad(45)))
			end
			piece(model, head, "BrowGem", Vector3.new(hs.X * 0.16, hs.X * 0.16, hs.X * 0.16), Color3.new(1, 1, 1), Enum.Material.Neon,
				CFrame.new(0, hs.Y * 0.32, -d * 0.5) * CFrame.Angles(0, 0, math.rad(45)))
		elseif helm.look == "Cloth" then
			-- a deep hood with a shadowed face opening and a trim band
			piece(model, head, "Hood", Vector3.new(d * 1.1, hs.Y * 1.18, d * 1.12), l.color, l.mat, CFrame.new(0, hs.Y * 0.12, hs.Z * 0.12), BALL)
			piece(model, head, "HoodPeak", Vector3.new(d * 0.5, hs.Y * 0.5, d * 0.5), l.color, l.mat, CFrame.new(0, hs.Y * 0.5, hs.Z * 0.3) * CFrame.Angles(math.rad(35), 0, 0), BALL)
			piece(model, head, "HoodRim", Vector3.new(hs.Y * 0.1, d * 0.92, d * 0.92), trim, trimMat,
				CFrame.new(0, 0, -hs.Z * 0.28) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, 0), CYL)
			piece(model, head, "HoodDrape", Vector3.new(d * 0.9, hs.Y * 0.5, 0.12), l.color, l.mat, CFrame.new(0, -hs.Y * 0.55, hs.Z * 0.45))
		else
			piece(model, head, "HelmDome", Vector3.new(d, hs.Y * 0.95, d), l.color, l.mat, CFrame.new(0, hs.Y * 0.28, 0), BALL)
			piece(model, head, "HelmBand", Vector3.new(d * 0.98, hs.Y * 0.16, d * 0.98), trim, trimMat, CFrame.new(0, hs.Y * 0.1, 0) * CFrame.Angles(0, 0, math.rad(90)), CYL)
			-- a ridge over the crown
			piece(model, head, "Ridge", Vector3.new(hs.X * 0.1, hs.Y * 0.2, d * 0.95), dark(l.color, 0.15), l.mat, CFrame.new(0, hs.Y * 0.72, 0))
			if helm.look ~= "Leather" then
				-- cheek guards
				for side = -1, 1, 2 do
					piece(model, head, "Cheek", Vector3.new(hs.X * 0.1, hs.Y * 0.55, hs.Z * 0.5), l.color, l.mat,
						CFrame.new(side * d * 0.46, -hs.Y * 0.18, -hs.Z * 0.12) * CFrame.Angles(0, 0, math.rad(side * 6)))
				end
			else
				-- ear flaps
				for side = -1, 1, 2 do
					piece(model, head, "Flap", Vector3.new(hs.X * 0.08, hs.Y * 0.45, hs.Z * 0.35), dark(l.color, 0.1), l.mat,
						CFrame.new(side * d * 0.47, -hs.Y * 0.15, hs.Z * 0.05))
				end
			end
			if helm.look == "Iron" then
				piece(model, head, "Nasal", Vector3.new(hs.X * 0.1, hs.Y * 0.5, hs.Z * 0.08), l.color, l.mat, CFrame.new(0, -hs.Y * 0.05, -d * 0.5))
				for k = -1, 1, 2 do
					piece(model, head, "Rivet", Vector3.new(0.14, 0.14, 0.14), trim, trimMat, CFrame.new(k * d * 0.3, hs.Y * 0.1, -d * 0.44), BALL)
				end
			elseif helm.look == "Bone" then
				-- curling horns and a jaw
				for side = -1, 1, 2 do
					piece(model, head, "Horn", Vector3.new(hs.X * 0.18, hs.Y * 0.62, hs.X * 0.18), l.color, l.mat,
						CFrame.new(side * d * 0.42, hs.Y * 0.62, 0) * CFrame.Angles(0, 0, math.rad(-side * 35)))
					piece(model, head, "HornMid", Vector3.new(hs.X * 0.14, hs.Y * 0.4, hs.X * 0.14), l.color, l.mat,
						CFrame.new(side * d * 0.64, hs.Y * 0.95, hs.Z * 0.05) * CFrame.Angles(0, 0, math.rad(-side * 60)))
					piece(model, head, "HornTip", Vector3.new(hs.X * 0.1, hs.Y * 0.3, hs.X * 0.1), trim, trimMat,
						CFrame.new(side * d * 0.8, hs.Y * 1.15, hs.Z * 0.1) * CFrame.Angles(0, 0, math.rad(-side * 85)))
				end
				-- glowing eye slits
				for side = -1, 1, 2 do
					piece(model, head, "Eye", Vector3.new(hs.X * 0.16, hs.Y * 0.06, 0.05), trim, Enum.Material.Neon, CFrame.new(side * hs.X * 0.2, hs.Y * 0.1, -d * 0.51))
				end
			elseif helm.look == "Gilded" then
				-- a crest, a visor slit and a plume
				piece(model, head, "Crest", Vector3.new(hs.X * 0.12, hs.Y * 0.4, d * 0.9), trim, trimMat, CFrame.new(0, hs.Y * 0.82, 0))
				piece(model, head, "Visor", Vector3.new(d * 0.8, hs.Y * 0.08, hs.Z * 0.1), Color3.fromRGB(20, 16, 12), Enum.Material.SmoothPlastic, CFrame.new(0, hs.Y * 0.08, -d * 0.5))
				for k = 0, 4 do
					piece(model, head, "Plume", Vector3.new(hs.X * 0.14, hs.Y * 0.5, hs.X * 0.28), Color3.fromRGB(150, 28, 36), Enum.Material.Fabric,
						CFrame.new(0, hs.Y * (0.95 + math.sin(k / 4 * math.pi) * 0.18), d * (-0.3 + k * 0.17)) * CFrame.Angles(math.rad(-30 + k * 18), 0, 0))
				end
			end
		end
		-- hair and hats would poke through the helm
		for _, acc in char:GetChildren() do
			if acc:IsA("Accessory") then
				local at = acc.AccessoryType
				if at == Enum.AccessoryType.Hair or at == Enum.AccessoryType.Hat then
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

	-- ===== chest: cuirass, plates down the belly, tassets, layered pauldrons =====
	local torso = part("UpperTorso") or part("Torso")
	local lower = part("LowerTorso")
	local chest = worn.Chest
	if chest and torso then
		local l, trim, trimMat = style(chest)
		local ts = torso.Size
		local hard = chest.look == "Iron" or chest.look == "Gilded" or chest.look == "Bone" or chest.look == "Crystal"
		piece(model, torso, "Cuirass", Vector3.new(ts.X * 1.08, ts.Y * 0.92, ts.Z * 1.18), l.color, l.mat, CFrame.new(0, ts.Y * 0.02, 0))
		-- the gorget around the neck
		piece(model, torso, "Gorget", Vector3.new(ts.Z * 0.9, ts.X * 0.62, ts.X * 0.62), trim, trimMat,
			CFrame.new(0, ts.Y * 0.46, 0) * CFrame.Angles(0, 0, math.rad(90)), CYL)
		if hard then
			-- a raised breastplate with a centre ridge
			piece(model, torso, "Breast", Vector3.new(ts.X * 0.86, ts.Y * 0.5, ts.Z * 0.3), dark(l.color, -0.05), l.mat, CFrame.new(0, ts.Y * 0.16, -ts.Z * 0.5))
			piece(model, torso, "Keel", Vector3.new(ts.X * 0.08, ts.Y * 0.5, ts.Z * 0.12), trim, trimMat, CFrame.new(0, ts.Y * 0.16, -ts.Z * 0.66))
			-- overlapping plates down the belly
			for k = 0, 2 do
				piece(model, torso, "Lame", Vector3.new(ts.X * (1.02 - k * 0.06), ts.Y * 0.1, ts.Z * 1.24), dark(l.color, 0.08 + k * 0.05), l.mat,
					CFrame.new(0, -ts.Y * (0.12 + k * 0.11), 0))
			end
		else
			-- leather: a strap across the chest with a buckle
			piece(model, torso, "Strap", Vector3.new(ts.X * 0.16, ts.Y * 1.25, ts.Z * 1.26), dark(l.color, 0.3), Enum.Material.Leather,
				CFrame.new(0, 0, 0) * CFrame.Angles(0, 0, math.rad(38)))
			piece(model, torso, "Buckle", Vector3.new(0.3, 0.3, 0.1), trim, trimMat, CFrame.new(-ts.X * 0.06, ts.Y * 0.05, -ts.Z * 0.64))
		end
		piece(model, torso, "Belt", Vector3.new(ts.X * 1.12, ts.Y * 0.14, ts.Z * 1.26), dark(trim, 0.25), trimMat, CFrame.new(0, -ts.Y * 0.42, 0))
		piece(model, torso, "BeltPlate", Vector3.new(ts.X * 0.2, ts.Y * 0.16, 0.1), trim, trimMat, CFrame.new(0, -ts.Y * 0.42, -ts.Z * 0.64))
		-- tassets hanging over the hips
		local hip = lower or torso
		local hy = lower and 0 or -ts.Y * 0.5
		local hsz = hip.Size
		for _, f in { { 0, -1 }, { -1, 0 }, { 1, 0 }, { 0, 1 } } do
			local wide = f[1] == 0
			piece(model, hip, "Tasset", Vector3.new(wide and hsz.X * 0.7 or 0.12, hsz.Y * 2.1, wide and 0.12 or hsz.Z * 0.75),
				(f[2] == 1 and chest.look == "Gilded") and Color3.fromRGB(130, 26, 34) or dark(l.color, 0.12), l.mat,
				CFrame.new(f[1] * hsz.X * 0.56, hy - hsz.Y * 0.75, f[2] * hsz.Z * 0.6) * CFrame.Angles(math.rad(f[2] * 8), 0, math.rad(-f[1] * 8)))
		end
		if chest.look == "Gilded" or chest.look == "Cloth" then
			-- a cape down the back, longer than before
			local capeCol = chest.look == "Gilded" and Color3.fromRGB(130, 26, 34) or l.color
			piece(model, torso, "Cape", Vector3.new(ts.X * 1.05, ts.Y * 2.6, 0.08), capeCol, Enum.Material.Fabric, CFrame.new(0, -ts.Y * 0.75, ts.Z * 0.66) * CFrame.Angles(math.rad(-8), 0, 0))
			piece(model, torso, "CapeTrim", Vector3.new(ts.X * 1.07, ts.Y * 0.1, 0.1), trim, trimMat, CFrame.new(0, -ts.Y * 2.02, ts.Z * 0.85) * CFrame.Angles(math.rad(-8), 0, 0))
		elseif chest.look == "Bone" then
			for k = 0, 2 do
				piece(model, torso, "Rib", Vector3.new(ts.X * 1.14, ts.Y * 0.07, 0.12), l.color, l.mat, CFrame.new(0, ts.Y * (0.22 - k * 0.18), -ts.Z * 0.68))
			end
			piece(model, torso, "Spine", Vector3.new(ts.X * 0.14, ts.Y * 1.0, 0.16), l.color, l.mat, CFrame.new(0, 0, ts.Z * 0.66))
		elseif chest.look == "Crystal" then
			piece(model, torso, "Core", Vector3.new(0.5, 0.5, 0.5), Color3.new(1, 1, 1), Enum.Material.Neon, CFrame.new(0, ts.Y * 0.16, -ts.Z * 0.7) * CFrame.Angles(0, 0, math.rad(45)))
		end
		for side = -1, 1, 2 do
			local arm = part(side < 0 and "LeftUpperArm" or "RightUpperArm") or part(side < 0 and "Left Arm" or "Right Arm")
			if arm then
				local as = arm.Size
				local up = arm.Name:find("Upper") and as.Y * 0.32 or as.Y * 0.38
				-- layered pauldron: a dome and two lames stepping down the arm
				piece(model, arm, "Pauldron", Vector3.new(as.X * 1.75, as.X * 1.2, as.Z * 1.75), l.color, l.mat, CFrame.new(side * as.X * 0.12, up, 0), BALL)
				for k = 1, (hard and 2 or 1) do
					piece(model, arm, "Lame", Vector3.new(as.X * (1.5 - k * 0.12), as.X * 0.22, as.Z * (1.5 - k * 0.12)), dark(l.color, 0.08 * k), l.mat,
						CFrame.new(side * as.X * 0.14, up - as.X * (0.28 + k * 0.24), 0) * CFrame.Angles(0, 0, math.rad(side * 12)))
				end
				piece(model, arm, "PauldronTrim", Vector3.new(as.X * 1.55, as.X * 0.16, as.Z * 1.55), trim, trimMat, CFrame.new(side * as.X * 0.12, up - as.X * 0.25, 0))
				if chest.look == "Bone" then
					for k = -1, 1 do
						piece(model, arm, "Spike", Vector3.new(as.X * 0.18, as.X * 0.75, as.X * 0.18), l.color, l.mat,
							CFrame.new(side * as.X * 0.3, up + as.X * 0.55, k * as.Z * 0.35) * CFrame.Angles(0, 0, math.rad(-side * 25)))
					end
				elseif chest.look == "Crystal" then
					piece(model, arm, "Shard", Vector3.new(as.X * 0.3, as.X * 0.95, as.X * 0.3), l.color, Enum.Material.Neon,
						CFrame.new(side * as.X * 0.35, up + as.X * 0.6, 0) * CFrame.Angles(0, 0, math.rad(-side * 20)))
				elseif chest.look == "Gilded" then
					piece(model, arm, "Fin", Vector3.new(as.X * 0.1, as.X * 0.45, as.Z * 1.0), trim, trimMat, CFrame.new(side * as.X * 0.25, up + as.X * 0.55, 0))
				end
			end
		end
	end

	-- ===== gloves: bracer, flared cuff, knuckle plate =====
	local gloves = worn.Gloves
	if gloves then
		local l, trim, trimMat = style(gloves)
		for _, n in { "LeftLowerArm", "RightLowerArm", "Left Arm", "Right Arm" } do
			local arm = part(n)
			if arm and (n:find("Lower") or not part("LeftLowerArm")) then
				local as = arm.Size
				local r15 = n:find("Lower") ~= nil
				local y = r15 and -as.Y * 0.1 or -as.Y * 0.28
				piece(model, arm, "Bracer", Vector3.new(as.X * 1.18, as.Y * (r15 and 0.7 or 0.36), as.Z * 1.18), l.color, l.mat, CFrame.new(0, y, 0))
				piece(model, arm, "Cuff", Vector3.new(as.X * 1.4, as.Y * 0.14, as.Z * 1.4), dark(l.color, 0.12), l.mat, CFrame.new(0, y + as.Y * (r15 and 0.36 or 0.18), 0))
				piece(model, arm, "BracerTrim", Vector3.new(as.X * 1.24, as.Y * 0.08, as.Z * 1.24), trim, trimMat, CFrame.new(0, y - as.Y * (r15 and 0.2 or 0.1), 0))
				local hand = part(n:find("Left") and "LeftHand" or "RightHand")
				if hand then
					local hz = hand.Size
					piece(model, hand, "Knuckle", Vector3.new(hz.X * 1.12, hz.Y * 0.5, hz.Z * 1.15), dark(l.color, 0.05), l.mat, CFrame.new(0, hz.Y * 0.05, 0))
				end
			end
		end
	end

	-- ===== boots: greave, knee cop, toe cap =====
	local boots = worn.Boots
	if boots then
		local l, trim, trimMat = style(boots)
		for _, n in { "LeftLowerLeg", "RightLowerLeg", "Left Leg", "Right Leg" } do
			local leg = part(n)
			if leg and (n:find("Lower") or not part("LeftLowerLeg")) then
				local ls = leg.Size
				local r15 = n:find("Lower") ~= nil
				local y = r15 and -ls.Y * 0.05 or -ls.Y * 0.28
				piece(model, leg, "Greave", Vector3.new(ls.X * 1.16, ls.Y * (r15 and 0.85 or 0.42), ls.Z * 1.16), l.color, l.mat, CFrame.new(0, y, 0))
				piece(model, leg, "GreaveTrim", Vector3.new(ls.X * 1.22, ls.Y * 0.08, ls.Z * 1.22), trim, trimMat, CFrame.new(0, y + ls.Y * (r15 and 0.4 or 0.2), 0))
				if boots.look ~= "Cloth" and boots.look ~= "Leather" then
					piece(model, leg, "KneeCop", Vector3.new(ls.X * 0.7, ls.X * 0.7, ls.X * 0.5), dark(l.color, -0.05), l.mat,
						CFrame.new(0, r15 and ls.Y * 0.48 or ls.Y * 0.05, -ls.Z * 0.5), BALL)
				end
				local foot = part(n:find("Left") and "LeftFoot" or "RightFoot")
				if foot then
					local fz = foot.Size
					piece(model, foot, "Sabaton", Vector3.new(fz.X * 1.15, fz.Y * 1.15, fz.Z * 1.12), dark(l.color, 0.1), l.mat, CFrame.new(0, 0, -fz.Z * 0.04))
				end
			end
		end
	end

	-- legendary or set pieces shimmer
	for _, w in worn do
		if w.rarity == "Legendary" or w.set then
			local _, trim = style(w)
			if torso and not model:FindFirstChild("ArmorGlow") then
				local pe = Instance.new("ParticleEmitter")
				pe.Name = "ArmorGlow"
				pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
				pe.Color = ColorSequence.new(trim)
				pe.LightEmission = 1; pe.LightInfluence = 0
				pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.18), NumberSequenceKeypoint.new(1, 0) })
				pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
				pe.Lifetime = NumberRange.new(0.8, 1.4); pe.Rate = 4; pe.Speed = NumberRange.new(0.2, 0.6)
				pe.Shape = Enum.ParticleEmitterShape.Box
				pe.Parent = torso
				pe.Name = "ArmorGlow"
				model:SetAttribute("Glow", true)
				-- removed with the armor model
				model.Destroying:Connect(function() pe:Destroy() end)
			end
			break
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

	-- ===== class extras: what makes each hero read at a glance =====
	local cls = heroClass and heroClass.Id
	local hip = part("LowerTorso") or torso
	local function hideHeadwear()
		for _, acc in char:GetChildren() do
			if acc:IsA("Accessory") then
				local at = acc.AccessoryType
				if at == Enum.AccessoryType.Hair or at == Enum.AccessoryType.Hat then
					local h = acc:FindFirstChild("Handle") :: BasePart?
					if h and h:GetAttribute("HelmHid") == nil then
						h:SetAttribute("HelmHid", h.Transparency)
						h.Transparency = 1
					end
				end
			end
		end
	end
	-- a long robe from the waist to the ankles (casters)
	local function robe(col: Color3, trimCol: Color3)
		if not hip then return end
		local hs = hip.Size
		local legs = part("LeftUpperLeg") or part("Left Leg")
		local len = legs and (legs.Size.Y * (part("LeftLowerLeg") and 2.1 or 1.0)) or 2
		local top = (part("LowerTorso") and 0) or -hs.Y * 0.5
		for k = 0, 3 do
			local w = 1.15 + k * 0.1
			piece(model, hip, "Robe", Vector3.new(hs.X * w, len / 4 + 0.05, hs.Z * (w + 0.15)), dark(col, k * 0.04), Enum.Material.Fabric,
				CFrame.new(0, top - len * (k + 0.5) / 4, 0))
		end
		piece(model, hip, "RobeHem", Vector3.new(hs.X * 1.6, 0.14, hs.Z * 1.75), trimCol, Enum.Material.Metal, CFrame.new(0, top - len + 0.04, 0))
		piece(model, hip, "Sash", Vector3.new(hs.X * 1.2, 0.22, hs.Z * 1.35), trimCol, Enum.Material.Fabric, CFrame.new(0, top + 0.05, 0))
	end
	-- a tall pointed hat (wizards)
	local function wizardHat(col: Color3, band: Color3, glow: Color3?)
		if not head or worn.Helm then return end
		local hs = head.Size
		local d = math.max(hs.X, hs.Z)
		piece(model, head, "HatBrim", Vector3.new(0.12, d * 2.1, d * 2.1), col, Enum.Material.Fabric, CFrame.new(0, hs.Y * 0.42, 0) * CFrame.Angles(0, 0, math.rad(90)), CYL)
		piece(model, head, "HatBand", Vector3.new(hs.Y * 0.16, d * 1.12, d * 1.12), band, Enum.Material.Fabric, CFrame.new(0, hs.Y * 0.55, 0) * CFrame.Angles(0, 0, math.rad(90)), CYL)
		local y = hs.Y * 0.55
		for k = 0, 4 do
			local w = d * (1.05 - k * 0.2)
			local h = hs.Y * 0.32
			-- each tier leans a little further back: a crooked tip
			piece(model, head, "HatCone", Vector3.new(h, w, w), dark(col, k * 0.03), Enum.Material.Fabric,
				CFrame.new(0, y + h * (k + 0.5), hs.Z * 0.08 * k * k * 0.25) * CFrame.Angles(0, 0, math.rad(90)), CYL)
		end
		if glow then
			local star = piece(model, head, "HatStar", Vector3.new(0.3, 0.3, 0.3), glow, Enum.Material.Neon,
				CFrame.new(0, hs.Y * 0.62, -d * 0.56) * CFrame.Angles(0, 0, math.rad(45)))
			local pl = Instance.new("PointLight"); pl.Color = glow; pl.Range = 6; pl.Brightness = 0.7; pl.Parent = star
		end
		hideHeadwear()
	end

	if cls and torso then
		local ts = torso.Size
		local trimCol = classCol:Lerp(Color3.fromRGB(230, 210, 160), 0.4)
		if cls == "Warrior" then
			-- a tabard in the class colour over the mail
			piece(model, torso, "Tabard", Vector3.new(ts.X * 0.62, ts.Y * 0.95, 0.08), classCol, Enum.Material.Fabric, CFrame.new(0, ts.Y * 0.02, -ts.Z * 0.72))
			if hip then
				piece(model, hip, "TabardTail", Vector3.new(ts.X * 0.58, ts.Y * 0.9, 0.08), dark(classCol, 0.1), Enum.Material.Fabric,
					CFrame.new(0, -hip.Size.Y * 0.5 - ts.Y * 0.4, -hip.Size.Z * 0.66))
			end
			piece(model, torso, "TabardBadge", Vector3.new(0.4, 0.4, 0.1), trimCol, Enum.Material.Metal, CFrame.new(0, ts.Y * 0.18, -ts.Z * 0.78) * CFrame.Angles(0, 0, math.rad(45)))
		elseif cls == "Mage" then
			robe(classCol:Lerp(Color3.new(0, 0, 0), 0.45), trimCol)
			wizardHat(classCol:Lerp(Color3.new(0, 0, 0), 0.4), trimCol, Color3.fromRGB(190, 170, 255))
		elseif cls == "Frostweaver" then
			robe(Color3.fromRGB(70, 120, 160), Color3.fromRGB(210, 240, 255))
			wizardHat(Color3.fromRGB(60, 105, 145), Color3.fromRGB(220, 245, 255), Color3.fromRGB(160, 230, 255))
		elseif cls == "Tempest" then
			robe(Color3.fromRGB(60, 56, 90), Color3.fromRGB(255, 220, 110))
			wizardHat(Color3.fromRGB(52, 48, 80), Color3.fromRGB(255, 220, 110), Color3.fromRGB(255, 236, 140))
		elseif cls == "Reaper" then
			robe(Color3.fromRGB(26, 24, 32), Color3.fromRGB(120, 110, 140))
		elseif cls == "Ranger" or cls == "Gunslinger" then
			-- a strap across the chest
			piece(model, torso, "QuiverStrap", Vector3.new(ts.X * 0.14, ts.Y * 1.3, ts.Z * 1.28), Color3.fromRGB(80, 54, 34), Enum.Material.Leather,
				CFrame.Angles(0, 0, math.rad(-38)))
			if cls == "Ranger" then
				-- a quiver on the back, arrows poking out over the shoulder
				local qcf = CFrame.new(ts.X * 0.18, ts.Y * 0.08, ts.Z * 0.72) * CFrame.Angles(0, 0, math.rad(-22))
				piece(model, torso, "Quiver", Vector3.new(ts.Y * 1.25, 0.55, 0.55), Color3.fromRGB(96, 62, 36), Enum.Material.Leather, qcf * CFrame.Angles(0, 0, math.rad(90)), CYL)
				piece(model, torso, "QuiverRim", Vector3.new(0.1, 0.62, 0.62), trimCol, Enum.Material.Metal, qcf * CFrame.new(0, ts.Y * 0.62, 0) * CFrame.Angles(0, 0, math.rad(90)), CYL)
				for k = -1, 1 do
					local acf = qcf * CFrame.new(k * 0.12, ts.Y * 0.75, (k % 2) * 0.08)
					piece(model, torso, "ArrowShaft", Vector3.new(0.06, 0.7, 0.06), Color3.fromRGB(150, 110, 70), Enum.Material.Wood, acf)
					piece(model, torso, "Fletch", Vector3.new(0.04, 0.3, 0.2), Color3.fromRGB(235, 235, 225), Enum.Material.Fabric, acf * CFrame.new(0, 0.3, 0))
				end
			else
				-- a bandolier of shells and a wide-brimmed hat
				for k = -2, 2 do
					piece(model, torso, "Shell", Vector3.new(0.12, 0.26, 0.12), Color3.fromRGB(200, 160, 80), Enum.Material.Metal,
						CFrame.Angles(0, 0, math.rad(-38)) * CFrame.new(0, k * 0.28, -ts.Z * 0.66))
				end
				if head and not worn.Helm then
					local hs = head.Size
					local d = math.max(hs.X, hs.Z)
					piece(model, head, "HatBrim", Vector3.new(0.12, d * 2.3, d * 2.0), Color3.fromRGB(92, 64, 40), Enum.Material.Leather, CFrame.new(0, hs.Y * 0.4, 0) * CFrame.Angles(0, 0, math.rad(90)), CYL)
					piece(model, head, "HatCrown", Vector3.new(hs.Y * 0.55, d * 1.05, d * 1.05), Color3.fromRGB(80, 54, 34), Enum.Material.Leather, CFrame.new(0, hs.Y * 0.7, 0) * CFrame.Angles(0, 0, math.rad(90)), CYL)
					piece(model, head, "HatBand", Vector3.new(hs.Y * 0.12, d * 1.08, d * 1.08), Color3.fromRGB(160, 40, 40), Enum.Material.Fabric, CFrame.new(0, hs.Y * 0.5, 0) * CFrame.Angles(0, 0, math.rad(90)), CYL)
					hideHeadwear()
				end
			end
		elseif cls == "Assassin" then
			-- a mask over the lower face and a short scarf tail
			if head then
				local hs = head.Size
				piece(model, head, "Mask", Vector3.new(hs.X * 1.06, hs.Y * 0.42, hs.Z * 1.08), Color3.fromRGB(34, 28, 40), Enum.Material.Fabric, CFrame.new(0, -hs.Y * 0.24, -hs.Z * 0.02))
				piece(model, head, "ScarfTail", Vector3.new(hs.X * 0.3, hs.Y * 0.9, 0.08), classCol, Enum.Material.Fabric, CFrame.new(hs.X * 0.2, -hs.Y * 0.6, hs.Z * 0.6) * CFrame.Angles(math.rad(-15), 0, math.rad(10)))
			end
		elseif cls == "Berserker" then
			-- a shaggy fur mantle over the shoulders and a war belt
			for k = -2, 2 do
				piece(model, torso, "Fur", Vector3.new(ts.X * 0.42, ts.Y * 0.36, ts.Z * 0.9), Color3.fromRGB(110, 82, 58), Enum.Material.Fabric,
					CFrame.new(k * ts.X * 0.24, ts.Y * 0.46, ts.Z * 0.15), BALL)
			end
			piece(model, torso, "WarBelt", Vector3.new(ts.X * 1.14, ts.Y * 0.16, ts.Z * 1.28), Color3.fromRGB(70, 44, 30), Enum.Material.Leather, CFrame.new(0, -ts.Y * 0.42, 0))
			piece(model, torso, "BeltSkull", Vector3.new(0.34, 0.34, 0.2), Color3.fromRGB(226, 216, 190), Enum.Material.Limestone, CFrame.new(0, -ts.Y * 0.42, -ts.Z * 0.66))
		elseif cls == "Duelist" then
			-- a feathered cap
			if head and not worn.Helm then
				local hs = head.Size
				local d = math.max(hs.X, hs.Z)
				piece(model, head, "Cap", Vector3.new(d * 1.12, hs.Y * 0.45, d * 1.12), Color3.fromRGB(120, 30, 40), Enum.Material.Fabric, CFrame.new(0, hs.Y * 0.5, 0), BALL)
				piece(model, head, "Feather", Vector3.new(0.08, hs.Y * 0.9, hs.Z * 0.3), Color3.fromRGB(240, 236, 226), Enum.Material.Fabric,
					CFrame.new(d * 0.45, hs.Y * 0.85, hs.Z * 0.2) * CFrame.Angles(math.rad(35), 0, math.rad(-20)))
				hideHeadwear()
			end
		end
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

-- Rare and better weapons glow in their rarity colour; Epic and up also shed sparks
local GLOW = {
	Rare = Color3.fromRGB(90, 160, 255), Epic = Color3.fromRGB(180, 100, 255),
	Legendary = Color3.fromRGB(255, 196, 70), Relic = Color3.fromRGB(255, 150, 60),
}
local function addGlow(model: Model, glow: string?)
	local color = glow and GLOW[glow]
	if not color then return end
	-- the biggest visible part is the blade or head
	local best: BasePart? = nil
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") and p.Transparency < 1 then
			if not best or p.Size.Magnitude > best.Size.Magnitude then best = p end
		end
	end
	if not best then return end
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = glow == "Rare" and 6 or 9
	light.Brightness = glow == "Rare" and 0.6 or 1.1
	light.Parent = best
	if glow == "Rare" then return end
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	pe.LightEmission = 1
	pe.LightInfluence = 0
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.22), NumberSequenceKeypoint.new(1, 0) })
	pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	pe.Lifetime = NumberRange.new(0.5, 0.9)
	pe.Rate = glow == "Epic" and 5 or 10
	pe.Speed = NumberRange.new(0.3, 1)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Acceleration = Vector3.new(0, glow == "Relic" and 3 or 1, 0)
	pe.Shape = Enum.ParticleEmitterShape.Box
	pe.Parent = best
end

local function equip(rig: Rig)
	local char = rig.char
	for _, name in { "EquippedWeapon", "EquippedOffhand", "EquippedShield" } do
		local old = char:FindFirstChild(name)
		if old then old:Destroy() end
	end
	local hand = (char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")) :: BasePart?
	local offHand = (char:FindFirstChild("LeftHand") or char:FindFirstChild("Left Arm")) :: BasePart?
	if not hand then return end
	rig.family = familyOf(char)
	local g = GRIPS[rig.family] or GRIPS.Sword
	local glow = char:GetAttribute("WeaponGlow")
	local ok, main = pcall(buildWeapon, hand, rig.family)
	if ok and main then pcall(addGlow, main, glow) end
	if g.dual and offHand then
		local ok2, off = pcall(buildWeapon, offHand, rig.family, "EquippedOffhand")
		if ok2 and off then pcall(addGlow, off, glow) end
	end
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
	local melee = g.anim ~= "cast" and g.anim ~= "staff" and g.anim ~= "draw" and g.anim ~= "aim"
	local now = os.clock()

	-- armed stance fades in while in a run (Hub heroes walk relaxed)
	local armed = char:GetAttribute("WeaponFamily") ~= nil
	rig.stance += ((armed and 1 or 0) - rig.stance) * math.min(1, dt * 6)
	-- base pose: the stance for this kind of weapon
	local stance = g.dual and STANCE_DUAL or (melee and STANCE or STANCE_RANGED)
	local base: Pose = {}
	for key in JOINTS do
		base[key] = stance[key] or ZERO
	end

	-- a class ability owns the whole body while it plays
	if rig.abilityKind then
		local anim = ABILITY_ANIMS[rig.abilityKind]
		local a = anim and (now - rig.abilityAt) / anim.time or 1
		if a >= 1 then
			rig.abilityKind = nil
		elseif anim then
			local pose = sample(anim.keys, a, base)
			for key in JOINTS do
				local j = joint(char, key)
				local r = pose[key]
				if not j or not r then continue end
				local cf = rotOf(r)
				if ARM[key] then
					j.Transform = cf
				else
					j.Transform = cf * j.Transform
				end
			end
			local lt = char:FindFirstChild("LowerTorso")
			local rootJ = lt and lt:FindFirstChild("Root")
			if rootJ and (rootJ:IsA("Motor6D") or rootJ:IsA("AnimationConstraint")) then
				local w = math.min(1, a / 0.15, (1 - a) / 0.15)
				local turn = 0
				if anim.spin then
					local s = math.clamp((a - anim.spin.from) / (anim.spin.to - anim.spin.from), 0, 1)
					turn = -2 * math.pi * anim.spin.turns * smooth(s)
				end
				-- the leap: from the take-off spot behind (+Z) up and over to here
				local carry = CFrame.new()
				if anim.leap and rig.abilityDist > 0 then
					local s = math.clamp(a / anim.leap.land, 0, 1)
					carry = CFrame.new(0, anim.leap.lift * math.sin(math.pi * s), rig.abilityDist * (1 - smooth(s)))
				end
				(rootJ :: any).Transform = carry * CFrame.new(0, -(anim.dip or 0) * w, 0) * CFrame.Angles(0, turn, 0) * (rootJ :: any).Transform
			end
			return
		end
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
	local armW = math.max(rig.stance * 0.85, swingW)
	if armW < 0.01 or rolling then return end
	-- life on top of the pose: breathing in the stance, a lean into a run,
	-- and a recoil when hit
	do
		local layered: Pose = table.clone(pose)
		local function add(key: string, dx: number, dy: number?, dz: number?)
			local r = layered[key] or ZERO
			layered[key] = { (r[1] or 0) + dx, (r[2] or 0) + (dy or 0), (r[3] or 0) + (dz or 0) }
		end
		local idle = rig.stance * (1 - swingW)
		if idle > 0.01 then
			local b = math.sin(now * 2.2) * idle
			add("rs", 2.5 * b); add("ls", 2 * b); add("neck", -1.2 * b)
		end
		local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			local v = root.AssemblyLinearVelocity
			local speed = Vector3.new(v.X, 0, v.Z).Magnitude
			local lean = math.clamp(speed / 26, 0, 1) * 7 * rig.stance
			if lean > 0.2 then add("waist", lean); add("neck", -lean * 0.5) end
		end
		local h = 1 - (now - rig.hurtAt) / 0.28
		if h > 0 then
			local k = math.sin(h * math.pi * 0.5)
			add("waist", -13 * k, 0, 4 * k); add("neck", -10 * k)
			add("rs", -10 * k); add("ls", -8 * k)
		end
		pose = layered
	end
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
		combo = 0, lastSwing = -math.huge, stance = 0, arcDone = true, abilityKind = nil, abilityAt = -math.huge, abilityDist = 0,
		rollAt = -math.huge, freezeUntil = -math.huge, hurtAt = -math.huge,
	}
	rigs[char] = rig
	-- a flinch whenever the hero is hurt
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		local lastHealth = hum.Health
		hum.HealthChanged:Connect(function(h)
			if h < lastHealth - 0.5 and h > 0 then rig.hurtAt = os.clock() end
			lastHealth = h
		end)
	end
	equip(rig)
	char:GetAttributeChangedSignal("WeaponFamily"):Connect(function() equip(rig) end)
	char:GetAttributeChangedSignal("HeroFamily"):Connect(function() equip(rig) end)
	char:GetAttributeChangedSignal("WeaponGlow"):Connect(function() equip(rig) end)
	pcall(buildArmor, char)
	char:GetAttributeChangedSignal("GearLook"):Connect(function() pcall(buildArmor, char) end)
	char:GetAttributeChangedSignal("HeroOutfit"):Connect(function() pcall(buildArmor, char) end)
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
		-- a class ability's body move, on any hero
		ctx.playAbilityFor = function(char: Model, kind: string, dist: number?)
			local rig = rigs[char]
			if rig and ABILITY_ANIMS[kind] then
				rig.abilityKind = kind
				rig.abilityAt = os.clock()
				rig.abilityDist = dist or 0
				rig.swingKind = nil
			end
		end
		ctx.spawnArc = spawnArc
		-- dress a display model (menus): weapon, armour and pose from its attributes
		ctx.dressDummy = function(model: Model) task.spawn(setup, model) end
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
