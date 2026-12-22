--!strict
-- EquipmentController
-- Dresses every hero in the server with their gear and animates how they hold
-- and use it. All of it is cosmetic and built on each client; combat is
-- server-authoritative.
--
-- Gear: the weapon sits in the right fist; daggers come in pairs, one in each
-- hand. Which one follows the character's WeaponId attribute (its look comes
-- from Shared/WeaponModels, its aura from Shared/WeaponAuraFX); how it is held
-- follows WeaponFamily, or HeroFamily in the castle.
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

local player = Players.LocalPlayer
local EquipmentController = {}
local ctx

local rad = math.rad

local Weapons = require(ReplicatedStorage.Shared.Weapons)
local WeaponModels = require(ReplicatedStorage.Shared.WeaponModels)
local WeaponAuraFX = require(ReplicatedStorage.Shared.WeaponAuraFX)
local PerfController = require(script.Parent.PerfController)
local HeroBody = require(script.Parent.HeroBody)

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

-- How each weapon family is held. The models stand upright with the
-- grip at the bottom, except guns (barrel along -Z). `hold`:
--   blade   - out of the thumb side of the fist (swords, axes, maces, daggers, wands)
--   upright - stood straight up through the fist: polearms, staves, bows
--   gun     - barrel pointing out of the fist, top side up
--   belt    - not held at all: hung at the hip (tomes; the hand casts bare)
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
	Tome = { len = 1.35, grip = 0.5, hold = "belt", anim = "raise" },
}

-- a run's weapon wins; in the Hub the selected hero's weapon is shown
local function familyOf(char: Model): string
	local f = char:GetAttribute("WeaponFamily") or char:GetAttribute("HeroFamily")
	return (type(f) == "string" and GRIPS[f]) and f or "Sword"
end
-- the exact weapon, when it is one of that family (it always is, once the
-- server has set both attributes)
local function weaponOf(char: Model, family: string): string?
	local id = char:GetAttribute("WeaponId")
	if type(id) == "string" and Weapons[id] and Weapons.familyOf(id) == family then return id end
	return nil
end

-- ===== gear ================================================================

-- The handle frame: +Y runs along the weapon toward its head. For a blade hold
-- that is out of the thumb side of the fist, leaning a little toward the
-- fingers, so a relaxed arm carries the blade forward and a bent arm holds it
-- up. Other holds keep the hand-aligned frame they were tuned in (-Z up the arm).
local BLADE_GRIP = CFrame.new(0, -0.3, -0.05) * CFrame.Angles(rad(-105), 0, 0)
local HAND_GRIP = CFrame.new(0, -1, 0) * CFrame.Angles(rad(90), 0, 0)

local function buildWeapon(char: Model, hand: BasePart, family: string, weaponId: string?, name: string?): Model
	local model = Instance.new("Model")
	model.Name = name or "EquippedWeapon"
	local g = GRIPS[family] or GRIPS.Sword
	if g.hold == "belt" then
		-- a book in a leather sling at the left hip, spine forward, cover out
		local hips = (HeroBody.part(char, "LowerTorso") or hand) :: BasePart
		local built = WeaponModels.build(weaponId, g.len, family)
		local body = built.PrimaryPart :: BasePart
		local s = body.Size
		local at = CFrame.new(-(hips.Size.X / 2 + 0.12), hips.Size.Y / 2 - s.Y * 0.5 - 0.1, -0.12)
			* CFrame.Angles(rad(6), 0, rad(-7)) * CFrame.Angles(0, rad(-90), 0)
		weld(hips, body, at)
		built.Parent = model
		local hide = Color3.fromRGB(82, 54, 36)
		for _, x in { -0.22, 0.22 } do
			local strap = makePart("Strap", Vector3.new(0.13, s.Y * 1.04 + 0.1, 0.3), hide, Enum.Material.Leather)
			strap.Parent = model
			weld(body, strap, CFrame.new(x * s.X / 0.72, 0.03, 0))
			-- the loop up to the belt
			local loop = makePart("Loop", Vector3.new(0.13, 0.4, 0.09), hide, Enum.Material.Leather)
			loop.Parent = model
			weld(body, loop, CFrame.new(x * s.X / 0.72, s.Y / 2 + 0.2, 0.1))
		end
		model.Parent = char
		return model
	end

	local handle = makePart("Handle", Vector3.new(0.3, 1, 0.3), Color3.fromRGB(80, 55, 35), Enum.Material.Wood)
	handle.Transparency = 1
	handle.Parent = model
	weld(hand, handle, HeroBody.grip(hand) * (g.hold == "blade" and BLADE_GRIP or HAND_GRIP))

	local built = WeaponModels.build(weaponId, g.len, family)
	local body = built.PrimaryPart :: BasePart
	local offset
	if g.hold == "upright" then
		local l = body.Size.Y
		offset = CFrame.new(0, 0.15, -(l * (0.5 - g.grip) + 1.1)) * CFrame.Angles(rad(-90), 0, 0)
	elseif g.hold == "gun" then
		-- body +Y (top) up and body -Z (barrel) forward, along the handle's -Y
		local l = body.Size.Z
		offset = CFrame.new(0, -l * (0.5 - g.grip), -0.9) * CFrame.Angles(rad(-90), 0, 0)
	else
		-- blade: the grip point of the body sits in the fist
		offset = CFrame.new(0, body.Size.Y * (0.5 - g.grip), 0)
	end
	weld(handle, body, offset)
	built.Parent = model

	model.Parent = char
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

-- a caster with their book at the belt: both hands free and loose
local STANCE_BARE: Pose = {
	rs = { 14, -8, 0 }, re = { 34, 0, 0 }, ls = { 8, 10, 0 }, le = { 22, 0, 0 },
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
	-- raise: the open hand lifted toward the target, held a moment, lowered
	raise = {
		{ t = 0.0, p = {} },
		{ t = 0.26, p = { rs = { 138, -8, 0 }, re = { 24, 0, 0 }, rw = { 34, 0, 0 }, waist = { -4, 8, 0 }, neck = { -3, -4, 0 } } },
		{ t = 0.62, p = { rs = { 132, -6, 0 }, re = { 16, 0, 0 }, rw = { 42, 0, 0 }, waist = { 0, 10, 0 }, neck = { 0, -4, 0 } } },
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
	raise = { "raise" },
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
	equipQueued: boolean?,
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
-- set by the server from the hero's worn gear. The rarity (or set) colours the
-- shimmer of a Legendary or set piece.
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

-- the hero's own modelled body, with the worn gear on top (see HeroBody)
local function dress(char: Model)
	HeroBody.wear(char, char:GetAttribute("HeroOutfit") :: string?)
	HeroBody.gear(char, parseLook(char:GetAttribute("GearLook")), function(w)
		return (w.set and SET_TRIM[w.set]) or RARITY_TRIM[w.rarity] or RARITY_TRIM.Common
	end)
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
	local best = WeaponAuraFX.mainPart(model)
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
	local hand = (HeroBody.part(char, "RightHand") or char:FindFirstChild("Right Arm")) :: BasePart?
	local offHand = (HeroBody.part(char, "LeftHand") or char:FindFirstChild("Left Arm")) :: BasePart?
	if not hand then return end
	rig.family = familyOf(char)
	local id = weaponOf(char, rig.family)
	local g = GRIPS[rig.family] or GRIPS.Sword
	-- an Epic or better weapon shows its aura, a Rare one its glow
	local aura = id and Weapons.auraOf(id) or nil
	local glow = char:GetAttribute("WeaponGlow")
	local low = PerfController.low()
	local function finish(model: Model)
		if aura then WeaponAuraFX.onWeapon(model, aura, low) else addGlow(model, glow) end
	end
	local ok, main = pcall(buildWeapon, char, hand, rig.family, id)
	if ok and main then pcall(finish, main) else warn("[Equipment] " .. tostring(main)) end
	if g.dual and offHand then
		local ok2, off = pcall(buildWeapon, char, offHand, rig.family, id, "EquippedOffhand")
		if ok2 and off then pcall(finish, off) end
	end
	-- the ring on the ground is for a hero in a run, on their feet
	local plr = Players:GetPlayerFromCharacter(char)
	WeaponAuraFX.clearBody(char)
	if aura and plr and char:GetAttribute("WeaponFamily") and not plr:GetAttribute("Downed") then
		pcall(WeaponAuraFX.onBody, char, aura, low)
	end
end

-- a swap changes several attributes at once: rebuild once, after the last
local function queueEquip(rig: Rig)
	if rig.equipQueued then return end
	rig.equipQueued = true
	task.defer(function()
		rig.equipQueued = false
		if rig.char.Parent then equip(rig) end
	end)
end

-- a spark of the spell in the raised palm
local function palmGlow(char: Model, time: number)
	local hand = HeroBody.part(char, "RightHand")
	if not hand then return end
	local id = weaponOf(char, "Tome")
	local aura = id and Weapons.auraOf(id) or nil
	local color = aura and aura.Color or Color3.fromRGB(190, 150, 255)
	local orb = makePart("PalmGlow", Vector3.new(0.3, 0.3, 0.3), color:Lerp(Color3.new(1, 1, 1), 0.4), Enum.Material.Neon)
	orb.Shape = Enum.PartType.Ball
	orb.CastShadow = false
	orb.Transparency = 0.15
	weld(hand, orb, HeroBody.grip(hand) * CFrame.new(0, -0.55, 0))
	if not PerfController.low() then
		local light = Instance.new("PointLight")
		light.Color, light.Range, light.Brightness, light.Parent = color, 9, 2, orb
	end
	orb.Parent = char
	local TweenService = game:GetService("TweenService")
	TweenService:Create(orb, TweenInfo.new(time * 0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = Vector3.new(0.95, 0.95, 0.95) }):Play()
	task.delay(time * 0.55, function()
		if orb.Parent then TweenService:Create(orb, TweenInfo.new(0.16), { Size = Vector3.new(0.1, 0.1, 0.1), Transparency = 1 }):Play() end
	end)
	game:GetService("Debris"):AddItem(orb, time * 0.55 + 0.2)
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
	if g.anim == "raise" then palmGlow(rig.char, rig.swingTime) end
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
	local melee = g.anim ~= "cast" and g.anim ~= "raise" and g.anim ~= "staff" and g.anim ~= "draw" and g.anim ~= "aim"
	local now = os.clock()

	-- armed stance fades in while in a run (Hub heroes walk relaxed)
	local armed = char:GetAttribute("WeaponFamily") ~= nil
	rig.stance += ((armed and 1 or 0) - rig.stance) * math.min(1, dt * 6)
	-- base pose: the stance for this kind of weapon
	local stance = g.dual and STANCE_DUAL or (melee and STANCE or (g.hold == "belt" and STANCE_BARE or STANCE_RANGED))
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
	pcall(dress, char)
	equip(rig)
	for _, name in { "WeaponId", "WeaponFamily", "HeroFamily", "WeaponGlow" } do
		char:GetAttributeChangedSignal(name):Connect(function() queueEquip(rig) end)
	end
	local plr = Players:GetPlayerFromCharacter(char)
	if plr then
		local conn = plr:GetAttributeChangedSignal("Downed"):Connect(function() queueEquip(rig) end)
		char.Destroying:Connect(function() conn:Disconnect() end)
	end
	char:GetAttributeChangedSignal("GearLook"):Connect(function() pcall(dress, char) end)
	for _, name in { "HeroOutfit", "HeroLook" } do
		char:GetAttributeChangedSignal(name):Connect(function()
			local before = HeroBody.of(char)
			pcall(dress, char)
			if HeroBody.of(char) ~= before then queueEquip(rig) end -- a new body has new hands
		end)
	end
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
		for _, name in { "Heroes", "Armor", "Gear", "Pickups" } do
			local folder = assets:FindFirstChild(name)
			if folder then table.insert(list, folder) end
		end
		pcall(function() game:GetService("ContentProvider"):PreloadAsync(list) end)
	end)

	for _, plr in Players:GetPlayers() do watchPlayer(plr) end
	Players.PlayerAdded:Connect(watchPlayer)

	RunService.PreSimulation:Connect(function(dt)
		for _, rig in rigs do
			if rig.char.Parent then
				stepRig(rig, dt)
				HeroBody.follow(rig.char)
			end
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
