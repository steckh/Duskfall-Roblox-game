--!strict
-- HeroMoves
-- How each kind of weapon is held and used: stances, attacks and ability moves,
-- as keyframes. EquipmentController plays them; nothing here touches the game.
--
-- A joint rotation is { pitch, yaw, twist } in degrees: twist about the limb's
-- own axis first, then pitch (raise forward), then yaw (toward the body's
-- left, + , or right, -). On a wrist the yaw turns the hand about the forearm:
-- -90 is the right palm up, +90 palm down, which is what lines a blade's edge up
-- with a level cut. Legs (rh, rk, lh, lk) are added to the walk while the hero
-- stands still, so an attack on the spot has a step in it.
--
-- A fist holds its weapon square to the forearm. With shoulder, elbow and wrist
-- pitches adding up to 90 a weapon stands upright; at 0 it points straight ahead.
--
-- Beside the joints a pose can carry numbers:
--   grip    how firmly the free hand holds the weapon's second grip, 0 to 1. The
--           arm is worked out from where that grip is, so the hand stays on it
--   draw    how far that second grip is pulled back (a bowstring, a crossbow)
--   arrow   whether an arrow is on the string
--   dip     how far the hips drop, in studs
--   turn    the whole body turned to the left, in degrees

export type Rot = { number }
export type Pose = { [string]: any }
export type Key = { t: number, p: Pose, snap: boolean? }
export type Style = {
	hand: string?,       -- "Left" when the weapon is in the left hand
	carry: Pose?,        -- outside a run; nothing means the arms just swing
	stance: Pose,        -- in a run
	aim: Pose?,          -- shooters keep this up between shots
	combo: { string },
	at: Vector3?,        -- where the main hand holds, in lengths from the middle...
	part: string?,       -- ...or the weapon's part of this name
	off: { at: Vector3, axis: Vector3, pull: Vector3? }?, -- the second grip
	flat: boolean?,      -- barrels and bows: the weapon's front already faces out
	tilt: number?,
	open: boolean?,      -- hands stay open (a book at the belt)
}

local HeroMoves = {}

local v3 = Vector3.new

-- the same pose with left and right swapped
local SWAP = { rs = "ls", re = "le", rw = "lw", ls = "rs", le = "re", lw = "rw", rh = "lh", lh = "rh", rk = "lk", lk = "rk" }
local function mirrorPose(p: Pose): Pose
	local out: Pose = {}
	for k, v in p do
		if type(v) == "table" then
			out[SWAP[k] or k] = { v[1] or 0, -(v[2] or 0), -(v[3] or 0) }
		else
			out[k] = k == "turn" and -v or v
		end
	end
	return out
end
local function mirror(keys: { Key }): { Key }
	local out = {}
	for _, k in keys do table.insert(out, { t = k.t, p = mirrorPose(k.p), snap = k.snap }) end
	return out
end
local function with(p: Pose, more: Pose): Pose
	local out = table.clone(p)
	for k, v in more do out[k] = v end
	return out
end

-- feet: a fighter's stand, and a long step with either leg
local STAND: Pose = { lh = { 9, 0, 0 }, lk = { -10, 0, 0 }, rh = { -6, 0, 0 }, rk = { -8, 0, 0 }, dip = 0.03 }
local STEP_L: Pose = { lh = { 38, 0, 0 }, lk = { -44, 0, 0 }, rh = { -26, 0, 0 }, rk = { -16, 0, 0 }, dip = 0.34 }
local STEP_R: Pose = { rh = { 38, 0, 0 }, rk = { -44, 0, 0 }, lh = { -26, 0, 0 }, lk = { -16, 0, 0 }, dip = 0.34 }
local LOW: Pose = { lh = { 52, 0, 0 }, lk = { -72, 0, 0 }, rh = { 8, 0, 0 }, rk = { -62, 0, 0 }, dip = 0.62 }

-- ===== how each kind of weapon is held =====================================

local STYLES: { [string]: Style } = {
	-- one hand, the blade up in front, the other hand raised as a guard
	blade = {
		at = v3(0, -0.36, 0), tilt = 14, combo = { "slashR", "slashL", "chop" },
		stance = with(STAND, { rs = { 16, -16, 0 }, re = { 74, 0, 0 }, rw = { -24, 0, 0 },
			ls = { 26, 16, 0 }, le = { 74, 0, 0 }, waist = { 0, -14, 0 }, neck = { 0, 13, 0 } }),
	},
	club = {
		at = v3(0, -0.36, 0), tilt = 10, combo = { "chop", "slashR" },
		stance = with(STAND, { rs = { 14, -20, 0 }, re = { 92, 0, 0 }, rw = { 0, 0, 0 },
			ls = { 26, 16, 0 }, le = { 74, 0, 0 }, waist = { 0, -14, 0 }, neck = { 0, 13, 0 } }),
	},
	-- a lantern on its chain: the handle held forward, so the light hangs clear of the leg
	lantern = {
		at = v3(0, -0.37, 0), tilt = 0, combo = { "lampR", "lampL", "lampOver" },
		carry = { rs = { 14, -12, 0 }, re = { 50, 0, 0 }, rw = { -24, 0, 0 } },
		stance = with(STAND, { rs = { 26, -20, 0 }, re = { 42, 0, 0 }, rw = { -30, 0, 0 },
			ls = { 22, 16, 0 }, le = { 66, 0, 0 }, waist = { 0, -12, 0 }, neck = { 0, 11, 0 } }),
	},
	-- twin daggers, both up
	twin = {
		at = v3(0, -0.34, 0), tilt = 14, combo = { "stabR", "stabL", "cross" },
		stance = with(STAND, { rs = { 14, -14, 0 }, re = { 84, 0, 0 }, rw = { -34, 0, 0 },
			ls = { 36, 8, 0 }, le = { 76, 0, 0 }, lw = { -40, 0, 0 }, waist = { 8, -16, 0 }, neck = { -4, 15, 0 }, dip = 0.14 }),
	},
	-- claws over both fists, elbows out, leaning at the foe
	claw = {
		part = "Grip", at = v3(0, 0, 0.27), flat = true, combo = { "rakeR", "rakeL", "rend" },
		carry = { rs = { 6, -12, 0 }, re = { 24, 0, 0 }, ls = { 6, 12, 0 }, le = { 24, 0, 0 } },
		stance = with(STAND, { rs = { 14, -26, 0 }, re = { 78, 0, 0 }, ls = { 34, 18, 0 }, le = { 66, 0, 0 },
			waist = { 14, -12, 0 }, neck = { -10, 11, 0 }, dip = 0.2 }),
	},
	-- the same, let out: bent low with the arms hanging wide (Client/BeastForm)
	beast = {
		part = "Grip", at = v3(0, 0, 0.27), flat = true, combo = { "rakeR", "rakeL", "rend" },
		stance = { rs = { 18, -40, 0 }, re = { 46, 0, 0 }, ls = { 26, 36, 0 }, le = { 42, 0, 0 },
			lh = { 34, 8, 0 }, lk = { -54, 0, 0 }, rh = { 8, -8, 0 }, rk = { -42, 0, 0 },
			waist = { 36, -8, 0 }, neck = { -34, 8, 0 }, dip = 0.44 },
	},
	-- both hands on the haft, held across the chest
	axe = {
		at = v3(0, -0.1, 0), tilt = 0, combo = { "hewDown", "hewR", "hewL" },
		off = { at = v3(0, -0.4, 0), axis = Vector3.yAxis },
		carry = { rs = { 24, -10, 0 }, re = { 112, 0, 0 }, rw = { 8, 0, 0 } },
		stance = with(STAND, { rs = { 14, -22, 0 }, re = { 88, 0, 0 }, rw = { -6, -34, 0 }, ls = { 10, 6, 0 }, le = { 60, 0, 0 },
			waist = { 4, -16, 0 }, neck = { -2, 15, 0 }, grip = 1 }),
	},
	scythe = {
		at = v3(0, -0.02, 0), tilt = 0, combo = { "hewR", "hewL" },
		off = { at = v3(0, -0.3, 0), axis = Vector3.yAxis },
		carry = { rs = { 6, -10, 0 }, re = { 78, 0, 0 }, rw = { 4, 0, 0 } },
		stance = with(STAND, { rs = { 12, -24, 0 }, re = { 84, 0, 0 }, rw = { -8, -30, 0 }, ls = { 6, 6, 0 }, le = { 56, 0, 0 },
			waist = { 6, -18, 0 }, neck = { -4, 17, 0 }, grip = 1 }),
	},
	-- levelled at the hip, the left hand forward on the shaft
	spear = {
		at = v3(0, -0.2, 0), tilt = 0, combo = { "thrust", "thrustHigh", "hewR" },
		off = { at = v3(0, -0.02, 0), axis = Vector3.yAxis },
		carry = { rs = { 4, -10, 0 }, re = { 82, 0, 0 }, rw = { 0, 0, 0 } },
		stance = with(STAND, { rs = { -26, 22, 0 }, re = { 74, 0, 0 }, rw = { -42, 0, 0 }, ls = { 30, 10, 0 }, le = { 40, 0, 0 },
			waist = { 6, -26, 0 }, neck = { -2, 24, 0 }, grip = 1 }),
	},
	-- upright beside the caster, the free hand open toward the foe
	staff = {
		at = v3(0, -0.1, 0), tilt = 0, combo = { "staffBolt", "staffSweep" },
		off = { at = v3(0, -0.3, 0), axis = Vector3.yAxis },
		carry = { rs = { 4, -14, 0 }, re = { 82, 0, 0 }, rw = { 2, 0, 0 } },
		stance = with(STAND, { rs = { 10, -22, 0 }, re = { 78, 0, 0 }, rw = { -4, 0, 0 },
			ls = { 34, 12, 0 }, le = { 58, 0, 0 }, waist = { 0, -8, 0 }, neck = { 0, 7, 0 }, grip = 0 }),
	},
	wand = {
		at = v3(0, -0.36, 0), tilt = 12, combo = { "flick", "flickBack" },
		stance = with(STAND, { rs = { 22, -12, 0 }, re = { 82, 0, 0 }, rw = { -34, 0, 0 },
			ls = { 4, 14, 0 }, le = { 40, 0, 0 }, waist = { 0, -10, 0 }, neck = { 0, 9, 0 } }),
	},
	-- a book at the belt: both hands free
	tome = {
		combo = { "raise" }, open = true,
		stance = with(STAND, { rs = { 16, -10, 0 }, re = { 46, 0, 0 }, ls = { 6, 12, 0 }, le = { 26, 0, 0 } }),
	},
	-- the bow is in the left hand, the string in the right
	bow = {
		hand = "Left", part = "Grip", at = v3(0, -0.06, 0), flat = true, combo = { "loose" },
		off = { at = v3(0, -0.06, 0.178), axis = Vector3.yAxis, pull = v3(0, 0, 0.32) },
		carry = { ls = { 2, 6, 0 }, le = { 34, 0, 0 } },
		stance = with(STAND, { ls = { 26, 4, 0 }, le = { 44, 0, 0 }, lw = { -6, 0, 0 }, rs = { 18, 10, 0 }, re = { 76, 0, 0 },
			waist = { 0, -16, 0 }, neck = { 0, 15, 0 }, grip = 1, arrow = 1 }),
		aim = with(STAND, { ls = { 86, 40, 0 }, le = { 5, 0, 0 }, lw = { 0, 0, 0 }, rs = { 84, -64, 0 }, re = { 124, 0, 0 },
			waist = { 0, -42, 0 }, neck = { 0, 40, 0 }, grip = 1, draw = 0.92, arrow = 1 }),
	},
	crossbow = {
		part = "Grip", at = v3(0, -0.09, 0.22), flat = true, combo = { "bolt" },
		off = { at = v3(0, -0.03, -0.16), axis = -Vector3.xAxis, pull = v3(0, 0.12, 0.2) },
		stance = with(STAND, { rs = { -4, 20, 0 }, re = { 78, 0, 0 }, rw = { 0, 0, 0 }, ls = { 40, 10, 0 }, le = { 40, 0, 0 },
			waist = { 0, -22, 0 }, neck = { 0, 20, 0 }, grip = 1 }),
		aim = with(STAND, { rs = { 36, 30, 0 }, re = { 54, 0, 0 }, rw = { 0, 0, 0 }, ls = { 60, 20, 0 }, le = { 30, 0, 0 },
			waist = { 0, -30, 0 }, neck = { 8, 28, 0 }, grip = 1 }),
	},
	-- held level at the hip, then at arm's length, side-on
	gun = {
		part = "Grip", at = v3(0, -0.1, 0.31), flat = true, combo = { "shot" },
		stance = with(STAND, { rs = { -8, -10, 0 }, re = { 92, 0, 0 }, rw = { 4, 0, 0 },
			ls = { 0, 16, 0 }, le = { 34, 0, 0 }, waist = { 0, 8, 0 }, neck = { 0, -7, 0 } }),
		aim = with(STAND, { rs = { 84, -20, 0 }, re = { 6, 0, 0 }, rw = { 0, 0, 0 },
			ls = { -16, 14, 0 }, le = { 62, 0, 0 }, waist = { 0, 24, 0 }, neck = { 0, -22, 0 } }),
	},
}
HeroMoves.STYLES = STYLES

-- ===== attacks =============================================================
-- t runs from 0 to 1 across the attack; empty poses are the stance (or the aim).
-- `snap` marks the frame a blow lands on: it is reached fast and settles.

local REST: Pose = {}
local slashR: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.18, p = with(STAND, { rs = { 88, -74, 0 }, re = { 84, 0, 0 }, rw = { -36, -70, 0 },
		ls = { 52, 4, 0 }, le = { 58, 0, 0 }, waist = { -2, -36, 0 }, neck = { 0, 30, 0 }, turn = -8 }) },
	{ t = 0.42, snap = true, p = with(STEP_L, { rs = { 84, 34, 0 }, re = { 12, 0, 0 }, rw = { -78, -90, 0 },
		ls = { -24, 24, 0 }, le = { 44, 0, 0 }, waist = { 8, 28, 0 }, neck = { 0, -20, 0 }, turn = 8 }) },
	{ t = 0.64, p = with(STEP_L, { rs = { 70, 58, 0 }, re = { 30, 0, 0 }, rw = { -66, -90, 0 },
		ls = { -28, 26, 0 }, le = { 48, 0, 0 }, waist = { 8, 36, 0 }, neck = { 0, -26, 0 }, turn = 10 }) },
	{ t = 1, p = REST },
}
local slashL: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.18, p = with(STAND, { rs = { 74, 52, 0 }, re = { 92, 0, 0 }, rw = { -40, 70, 0 },
		ls = { 20, 30, 0 }, le = { 84, 0, 0 }, waist = { 0, 34, 0 }, neck = { 0, -28, 0 }, turn = 8 }) },
	{ t = 0.42, snap = true, p = with(STEP_R, { rs = { 86, -40, 0 }, re = { 10, 0, 0 }, rw = { -78, 90, 0 },
		ls = { 6, 44, 0 }, le = { 50, 0, 0 }, waist = { 6, -26, 0 }, neck = { 0, 20, 0 }, turn = -8 }) },
	{ t = 0.64, p = with(STEP_R, { rs = { 78, -66, 0 }, re = { 18, 0, 0 }, rw = { -70, 90, 0 },
		ls = { 0, 46, 0 }, le = { 52, 0, 0 }, waist = { 6, -34, 0 }, neck = { 0, 26, 0 }, turn = -10 }) },
	{ t = 1, p = REST },
}
local chop: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.24, p = with(STAND, { rs = { 162, -14, 0 }, re = { 78, 0, 0 }, rw = { -14, 0, 0 },
		ls = { 78, 8, 0 }, le = { 40, 0, 0 }, waist = { -14, -10, 0 }, neck = { -2, 8, 0 }, dip = 0 }) },
	{ t = 0.46, snap = true, p = with(STEP_L, { rs = { 62, 8, 0 }, re = { 8, 0, 0 }, rw = { -66, 0, 0 },
		ls = { -26, 16, 0 }, le = { 40, 0, 0 }, waist = { 26, 10, 0 }, neck = { -12, -4, 0 }, dip = 0.44 }) },
	{ t = 0.68, p = with(STEP_L, { rs = { 40, 10, 0 }, re = { 12, 0, 0 }, rw = { -56, 0, 0 },
		ls = { -28, 16, 0 }, le = { 44, 0, 0 }, waist = { 30, 12, 0 }, neck = { -14, -4, 0 }, dip = 0.44 }) },
	{ t = 1, p = REST },
}

-- a lantern: the arm goes right round and the light follows it, out at the end of
-- its chain; the third time it is whirled overhead first
local lampR: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.2, p = with(STAND, { rs = { 88, -88, 0 }, re = { 46, 0, 0 }, rw = { -40, -70, 0 },
		ls = { 56, 0, 0 }, le = { 50, 0, 0 }, waist = { -4, -48, 0 }, neck = { 0, 40, 0 }, turn = -16 }) },
	{ t = 0.46, snap = true, p = with(STEP_L, { rs = { 86, 24, 0 }, re = { 8, 0, 0 }, rw = { -80, -90, 0 },
		ls = { -28, 28, 0 }, le = { 40, 0, 0 }, waist = { 8, 32, 0 }, neck = { 0, -24, 0 }, turn = 14 }) },
	{ t = 0.72, p = with(STEP_L, { rs = { 76, 62, 0 }, re = { 24, 0, 0 }, rw = { -74, -90, 0 },
		ls = { -34, 30, 0 }, le = { 46, 0, 0 }, waist = { 8, 48, 0 }, neck = { 0, -36, 0 }, turn = 22 }) },
	{ t = 1, p = REST },
}
local lampL: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.2, p = with(STAND, { rs = { 78, 60, 0 }, re = { 72, 0, 0 }, rw = { -44, 70, 0 },
		ls = { 16, 32, 0 }, le = { 80, 0, 0 }, waist = { 0, 44, 0 }, neck = { 0, -36, 0 }, turn = 16 }) },
	{ t = 0.46, snap = true, p = with(STEP_R, { rs = { 88, -44, 0 }, re = { 8, 0, 0 }, rw = { -80, 90, 0 },
		ls = { 10, 44, 0 }, le = { 48, 0, 0 }, waist = { 6, -30, 0 }, neck = { 0, 24, 0 }, turn = -14 }) },
	{ t = 0.72, p = with(STEP_R, { rs = { 82, -78, 0 }, re = { 16, 0, 0 }, rw = { -74, 90, 0 },
		ls = { 4, 46, 0 }, le = { 52, 0, 0 }, waist = { 6, -46, 0 }, neck = { 0, 36, 0 }, turn = -22 }) },
	{ t = 1, p = REST },
}
local lampOver: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.14, p = with(STAND, { rs = { 146, -50, 0 }, re = { 34, 0, 0 }, rw = { -40, -40, 0 },
		ls = { 60, 10, 0 }, le = { 50, 0, 0 }, waist = { -8, -26, 0 }, neck = { -4, 20, 0 }, dip = 0, turn = -10 }) },
	{ t = 0.28, p = with(STAND, { rs = { 170, 24, 0 }, re = { 30, 0, 0 }, rw = { 10, 40, 0 },
		ls = { 70, 6, 0 }, le = { 40, 0, 0 }, waist = { -12, 14, 0 }, neck = { -4, -8, 0 }, dip = -0.05, turn = 6 }) },
	{ t = 0.5, snap = true, p = with(STEP_L, { rs = { 70, 10, 0 }, re = { 6, 0, 0 }, rw = { -74, -20, 0 },
		ls = { -30, 20, 0 }, le = { 40, 0, 0 }, waist = { 26, 12, 0 }, neck = { -12, -6, 0 }, dip = 0.46 }) },
	{ t = 0.74, p = with(STEP_L, { rs = { 46, 14, 0 }, re = { 12, 0, 0 }, rw = { -66, -20, 0 },
		ls = { -30, 20, 0 }, le = { 44, 0, 0 }, waist = { 30, 14, 0 }, neck = { -14, -6, 0 }, dip = 0.46 }) },
	{ t = 1, p = REST },
}

-- claws: down across the body with each hand, then both torn apart
local rakeR: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.18, p = with(STAND, { rs = { 134, -62, 0 }, re = { 74, 0, 0 },
		ls = { 44, 10, 0 }, le = { 84, 0, 0 }, waist = { -2, -36, 0 }, neck = { 0, 30, 0 }, dip = 0.1 }) },
	{ t = 0.42, snap = true, p = with(STEP_R, { rs = { 62, 34, 0 }, re = { 12, 0, 0 },
		ls = { 4, 30, 0 }, le = { 88, 0, 0 }, waist = { 24, 30, 0 }, neck = { -14, -22, 0 }, turn = 12, dip = 0.42 }) },
	{ t = 0.62, p = with(STEP_R, { rs = { 38, 48, 0 }, re = { 26, 0, 0 },
		ls = { 0, 30, 0 }, le = { 88, 0, 0 }, waist = { 26, 38, 0 }, neck = { -14, -28, 0 }, turn = 14, dip = 0.42 }) },
	{ t = 1, p = REST },
}
local rend: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.22, p = with(STAND, { rs = { 84, 40, 0 }, re = { 96, 0, 0 }, ls = { 90, -40, 0 }, le = { 96, 0, 0 },
		waist = { 20, 0, 0 }, neck = { -12, 0, 0 }, dip = 0.34 }) },
	{ t = 0.46, snap = true, p = with(STEP_L, { rs = { 84, -72, 0 }, re = { 12, 0, 0 }, ls = { 84, 72, 0 }, le = { 12, 0, 0 },
		waist = { -6, 0, 0 }, neck = { -4, 0, 0 }, dip = 0.3 }) },
	{ t = 0.68, p = with(STEP_L, { rs = { 66, -86, 0 }, re = { 20, 0, 0 }, ls = { 66, 86, 0 }, le = { 20, 0, 0 },
		waist = { -10, 0, 0 }, neck = { -2, 0, 0 }, dip = 0.3 }) },
	{ t = 1, p = REST },
}

-- daggers: a quick cut with each hand, then both crossed down together
local stabR: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.16, p = with(STAND, { rs = { 58, -58, 0 }, re = { 112, 0, 0 }, rw = { -30, -50, 0 },
		ls = { 50, 4, 0 }, le = { 82, 0, 0 }, waist = { 6, -32, 0 }, neck = { 0, 28, 0 }, dip = 0.2 }) },
	{ t = 0.4, snap = true, p = with(STEP_R, { rs = { 88, 22, 0 }, re = { 8, 0, 0 }, rw = { -80, -80, 0 },
		ls = { 24, 18, 0 }, le = { 100, 0, 0 }, waist = { 14, 28, 0 }, neck = { -8, -22, 0 }, turn = 10 }) },
	{ t = 0.6, p = with(STEP_R, { rs = { 74, 48, 0 }, re = { 26, 0, 0 }, rw = { -70, -80, 0 },
		ls = { 24, 18, 0 }, le = { 100, 0, 0 }, waist = { 14, 34, 0 }, neck = { -8, -26, 0 }, turn = 10 }) },
	{ t = 1, p = REST },
}
local cross: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.22, p = with(STAND, { rs = { 142, -30, 0 }, re = { 76, 0, 0 }, rw = { -20, -30, 0 },
		ls = { 142, 30, 0 }, le = { 76, 0, 0 }, lw = { -20, 30, 0 }, waist = { -14, 0, 0 }, neck = { 4, 0, 0 }, dip = 0 }) },
	{ t = 0.44, snap = true, p = with(STEP_L, { rs = { 62, 26, 0 }, re = { 14, 0, 0 }, rw = { -72, -50, 0 },
		ls = { 66, -26, 0 }, le = { 14, 0, 0 }, lw = { -72, 50, 0 }, waist = { 26, 0, 0 }, neck = { -16, 0, 0 }, dip = 0.46 }) },
	{ t = 0.66, p = with(STEP_L, { rs = { 40, 34, 0 }, re = { 26, 0, 0 }, rw = { -60, -50, 0 },
		ls = { 44, -34, 0 }, le = { 26, 0, 0 }, lw = { -60, 50, 0 }, waist = { 28, 0, 0 }, neck = { -16, 0, 0 }, dip = 0.46 }) },
	{ t = 1, p = REST },
}

-- two hands: the whole body behind a level cut, or down from overhead
local hewR: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.24, p = with(STAND, { rs = { 58, -64, 0 }, re = { 76, 0, 0 }, rw = { -28, -76, 0 }, ls = { 58, -20, 0 }, le = { 60, 0, 0 },
		waist = { 0, -46, 0 }, neck = { 0, 38, 0 }, turn = -14, grip = 1 }) },
	{ t = 0.48, snap = true, p = with(STEP_L, { rs = { 74, 16, 0 }, re = { 22, 0, 0 }, rw = { -56, -90, 0 }, ls = { 40, 10, 0 }, le = { 70, 0, 0 },
		waist = { 12, 30, 0 }, neck = { -4, -22, 0 }, turn = 14, grip = 1 }) },
	{ t = 0.7, p = with(STEP_L, { rs = { 66, 44, 0 }, re = { 36, 0, 0 }, rw = { -50, -90, 0 }, ls = { 20, 20, 0 }, le = { 80, 0, 0 },
		waist = { 12, 44, 0 }, neck = { -4, -34, 0 }, turn = 18, grip = 1 }) },
	{ t = 1, p = REST },
}
local hewL: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.24, p = with(STAND, { rs = { 62, 46, 0 }, re = { 70, 0, 0 }, rw = { -34, 78, 0 }, ls = { 30, 30, 0 }, le = { 80, 0, 0 },
		waist = { 0, 44, 0 }, neck = { 0, -36, 0 }, turn = 14, grip = 1 }) },
	{ t = 0.48, snap = true, p = with(STEP_R, { rs = { 76, -22, 0 }, re = { 20, 0, 0 }, rw = { -58, 90, 0 }, ls = { 50, -10, 0 }, le = { 60, 0, 0 },
		waist = { 12, -26, 0 }, neck = { -4, 20, 0 }, turn = -14, grip = 1 }) },
	{ t = 0.7, p = with(STEP_R, { rs = { 70, -50, 0 }, re = { 30, 0, 0 }, rw = { -50, 90, 0 }, ls = { 56, -24, 0 }, le = { 50, 0, 0 },
		waist = { 12, -42, 0 }, neck = { -4, 32, 0 }, turn = -18, grip = 1 }) },
	{ t = 1, p = REST },
}
local hewDown: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.28, p = with(STAND, { rs = { 156, -8, 0 }, re = { 66, 0, 0 }, rw = { 0, 0, 0 }, ls = { 140, 0, 0 }, le = { 70, 0, 0 },
		waist = { -18, -6, 0 }, neck = { 0, 5, 0 }, dip = -0.06, grip = 1 }) },
	{ t = 0.5, snap = true, p = with(STEP_L, { rs = { 60, 4, 0 }, re = { 14, 0, 0 }, rw = { -56, 0, 0 }, ls = { 40, 0, 0 }, le = { 50, 0, 0 },
		waist = { 28, 4, 0 }, neck = { -16, 0, 0 }, dip = 0.56, grip = 1 }) },
	{ t = 0.72, p = with(STEP_L, { rs = { 46, 4, 0 }, re = { 14, 0, 0 }, rw = { -50, 0, 0 }, ls = { 30, 0, 0 }, le = { 50, 0, 0 },
		waist = { 30, 4, 0 }, neck = { -18, 0, 0 }, dip = 0.58, grip = 1 }) },
	{ t = 1, p = REST },
}
local function thrustAt(high: number): { Key }
	return {
		{ t = 0, p = REST },
		{ t = 0.2, p = with(STAND, { rs = { -44, 42, 0 }, re = { 96 + high, 0, 0 }, rw = { -52, 0, 0 }, ls = { 40, 20, 0 }, le = { 40, 0, 0 },
			waist = { 2, -38, 0 }, neck = { 0, 34, 0 }, dip = 0.14, turn = -8, grip = 1 }) },
		{ t = 0.4, snap = true, p = with(STEP_L, { rs = { 60 + high, -30, 0 }, re = { 24, 0, 0 }, rw = { -66 - high, 0, 0 }, ls = { 60, -10, 0 }, le = { 30, 0, 0 },
			waist = { 16, 24, 0 }, neck = { -10, -18, 0 }, dip = 0.44, turn = 10, grip = 1 }) },
		{ t = 0.58, p = with(STEP_L, { rs = { 56 + high, -28, 0 }, re = { 30, 0, 0 }, rw = { -68 - high, 0, 0 }, ls = { 60, -10, 0 }, le = { 30, 0, 0 },
			waist = { 16, 22, 0 }, neck = { -10, -16, 0 }, dip = 0.44, turn = 10, grip = 1 }) },
		{ t = 1, p = REST },
	}
end

-- spells
local staffBolt: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.2, p = with(STAND, { rs = { 46, -30, 0 }, re = { 96, 0, 0 }, rw = { 2, 0, 0 },
		ls = { 60, 6, 0 }, le = { 40, 0, 0 }, waist = { -8, -24, 0 }, neck = { -2, 20, 0 }, dip = 0 }) },
	{ t = 0.4, snap = true, p = with(STEP_L, { rs = { 82, -18, 0 }, re = { 14, 0, 0 }, rw = { -58, 0, 0 },
		ls = { -20, 22, 0 }, le = { 36, 0, 0 }, waist = { 12, 16, 0 }, neck = { -8, -12, 0 }, turn = 6 }) },
	{ t = 0.64, p = with(STEP_L, { rs = { 80, -17, 0 }, re = { 18, 0, 0 }, rw = { -52, 0, 0 },
		ls = { -18, 22, 0 }, le = { 36, 0, 0 }, waist = { 10, 14, 0 }, neck = { -6, -10, 0 }, turn = 6 }) },
	{ t = 1, p = REST },
}
local staffSweep: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.2, p = with(STAND, { rs = { 60, 36, 0 }, re = { 78, 0, 0 }, rw = { -20, 30, 0 },
		ls = { 20, 24, 0 }, le = { 60, 0, 0 }, waist = { 0, 24, 0 }, neck = { 0, -20, 0 } }) },
	{ t = 0.42, snap = true, p = with(STEP_R, { rs = { 88, -16, 0 }, re = { 12, 0, 0 }, rw = { -56, 40, 0 },
		ls = { 70, 20, 0 }, le = { 20, 0, 0 }, waist = { 6, -14, 0 }, neck = { -2, 12, 0 }, turn = -6 }) },
	{ t = 0.66, p = with(STEP_R, { rs = { 84, -24, 0 }, re = { 16, 0, 0 }, rw = { -50, 40, 0 },
		ls = { 66, 22, 0 }, le = { 26, 0, 0 }, waist = { 6, -18, 0 }, neck = { -2, 15, 0 }, turn = -6 }) },
	{ t = 1, p = REST },
}
local flick: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.18, p = with(STAND, { rs = { 78, -44, 0 }, re = { 116, 0, 0 }, rw = { 4, 0, 0 },
		ls = { 48, 6, 0 }, le = { 40, 0, 0 }, waist = { -4, -26, 0 }, neck = { 0, 22, 0 } }) },
	{ t = 0.36, snap = true, p = with(STEP_R, { rs = { 90, -22, 0 }, re = { 6, 0, 0 }, rw = { -84, 0, 0 },
		ls = { -14, 24, 0 }, le = { 50, 0, 0 }, waist = { 6, 20, 0 }, neck = { -4, -16, 0 }, dip = 0.24, turn = 6 }) },
	{ t = 0.6, p = with(STEP_R, { rs = { 86, -18, 0 }, re = { 12, 0, 0 }, rw = { -76, 0, 0 },
		ls = { -14, 24, 0 }, le = { 50, 0, 0 }, waist = { 6, 18, 0 }, neck = { -4, -14, 0 }, dip = 0.24, turn = 6 }) },
	{ t = 1, p = REST },
}
local flickBack: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.18, p = with(STAND, { rs = { 70, 48, 0 }, re = { 96, 0, 0 }, rw = { -30, 50, 0 },
		ls = { 10, 24, 0 }, le = { 60, 0, 0 }, waist = { 0, 24, 0 }, neck = { 0, -20, 0 } }) },
	{ t = 0.36, snap = true, p = with(STEP_L, { rs = { 92, 10, 0 }, re = { 4, 0, 0 }, rw = { -82, 60, 0 },
		ls = { 4, 40, 0 }, le = { 40, 0, 0 }, waist = { 4, -14, 0 }, neck = { -2, 12, 0 }, dip = 0.24 }) },
	{ t = 0.6, p = with(STEP_L, { rs = { 90, 4, 0 }, re = { 8, 0, 0 }, rw = { -78, 60, 0 },
		ls = { 4, 40, 0 }, le = { 40, 0, 0 }, waist = { 4, -16, 0 }, neck = { -2, 13, 0 }, dip = 0.24 }) },
	{ t = 1, p = REST },
}
local raise: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.24, snap = true, p = with(STEP_L, { rs = { 112, -6, 0 }, re = { 38, 0, 0 }, rw = { 38, 0, 0 },
		ls = { -8, 20, 0 }, le = { 34, 0, 0 }, waist = { -4, 12, 0 }, neck = { -3, -8, 0 }, dip = 0.14 }) },
	{ t = 0.62, p = with(STEP_L, { rs = { 106, -4, 0 }, re = { 28, 0, 0 }, rw = { 46, 0, 0 },
		ls = { -8, 20, 0 }, le = { 34, 0, 0 }, waist = { 0, 14, 0 }, neck = { 0, -9, 0 }, dip = 0.14 }) },
	{ t = 1, p = REST },
}

-- shots. The shot leaves the moment the button is pressed, so these open with the
-- release or the kick, and spend the rest of the time loading the next one
local AIM_BOW = STYLES.bow.aim :: Pose
local loose: { Key } = {
	{ t = 0, p = with(AIM_BOW, { draw = 0.92, arrow = 1 }) },
	{ t = 0.1, snap = true, p = with(AIM_BOW, { ls = { 90, 44, 0 }, rs = { 78, -86, 0 }, re = { 104, 0, 0 }, grip = 0, draw = 0, arrow = 0,
		waist = { -2, -46, 0 }, neck = { 0, 43, 0 } }) },
	{ t = 0.38, p = with(AIM_BOW, { rs = { 128, -26, 0 }, re = { 138, 0, 0 }, rw = { 20, 0, 0 }, grip = 0, draw = 0, arrow = 0,
		waist = { 2, -30, 0 }, neck = { 0, 29, 0 } }) }, -- to the quiver
	{ t = 0.62, p = with(AIM_BOW, { rs = { 70, -10, 0 }, re = { 70, 0, 0 }, grip = 1, draw = 0, arrow = 1,
		waist = { 0, -34, 0 }, neck = { 0, 32, 0 } }) },
	{ t = 1, p = REST },
}
local AIM_X = STYLES.crossbow.aim :: Pose
local boltShot: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.1, snap = true, p = with(AIM_X, { rs = { 30, 32, 0 }, re = { 70, 0, 0 }, rw = { 4, 0, 0 },
		waist = { -8, -32, 0 }, neck = { 2, 30, 0 } }) },
	{ t = 0.34, p = with(AIM_X, { rs = { 22, 30, 0 }, re = { 52, 0, 0 }, waist = { 6, -30, 0 }, neck = { 8, 28, 0 }, draw = 0 }) },
	{ t = 0.62, p = with(AIM_X, { rs = { 22, 34, 0 }, re = { 52, 0, 0 }, waist = { 4, -34, 0 }, neck = { 8, 30, 0 }, draw = 1 }) },
	{ t = 1, p = REST },
}
local AIM_G = STYLES.gun.aim :: Pose
local shot: { Key } = {
	{ t = 0, p = REST },
	{ t = 0.12, snap = true, p = with(AIM_G, { rs = { 98, -22, 0 }, re = { 28, 0, 0 }, rw = { 12, 0, 0 },
		waist = { -8, 20, 0 }, neck = { 2, -19, 0 } }) },
	{ t = 0.34, p = with(AIM_G, { rs = { 88, -20, 0 }, re = { 14, 0, 0 }, rw = { 2, 0, 0 } }) },
	{ t = 1, p = REST },
}

HeroMoves.SWINGS = {
	slashR = slashR, slashL = slashL, chop = chop,
	stabR = stabR, stabL = mirror(stabR), cross = cross,
	hewR = hewR, hewL = hewL, hewDown = hewDown,
	lampR = lampR, lampL = lampL, lampOver = lampOver,
	rakeR = rakeR, rakeL = mirror(rakeR), rend = rend,
	thrust = thrustAt(0), thrustHigh = thrustAt(22),
	staffBolt = staffBolt, staffSweep = staffSweep, flick = flick, flickBack = flickBack, raise = raise,
	loose = loose, bolt = boltShot, shot = shot,
} :: { [string]: { Key } }

-- the slash of light for each swing: start and end angles across the front (+ is
-- the hero's left), tilt of the plane, and the moment in the swing it plays
HeroMoves.ARCS = {
	slashR = { from = -95, to = 95, tilt = 12, at = 0.2, span = 0.26 },
	slashL = { from = 95, to = -95, tilt = -12, at = 0.2, span = 0.26 },
	chop = { from = -80, to = 80, tilt = 90, at = 0.26, span = 0.24 },
	stabR = { from = -70, to = 80, tilt = 16, at = 0.18, span = 0.22 },
	stabL = { from = 70, to = -80, tilt = -16, at = 0.18, span = 0.22 },
	cross = { from = -70, to = 70, tilt = 60, at = 0.24, span = 0.24 },
	hewR = { from = -110, to = 110, tilt = 6, at = 0.26, span = 0.28 },
	hewL = { from = 110, to = -110, tilt = -6, at = 0.26, span = 0.28 },
	hewDown = { from = -85, to = 85, tilt = 90, at = 0.3, span = 0.24 },
	lampR = { from = -125, to = 125, tilt = 5, at = 0.22, span = 0.36 },
	lampL = { from = 125, to = -125, tilt = -5, at = 0.22, span = 0.36 },
	lampOver = { from = -90, to = 90, tilt = 74, at = 0.3, span = 0.28 },
	-- (`lines`: one for each blade of a claw)
	rakeR = { from = -78, to = 78, tilt = 38, at = 0.2, span = 0.22, lines = 3 },
	rakeL = { from = 78, to = -78, tilt = -38, at = 0.2, span = 0.22, lines = 3 },
	rend = { from = -88, to = 88, tilt = 4, at = 0.24, span = 0.2, lines = 3 },
} :: { [string]: { from: number, to: number, tilt: number, at: number, span: number, lines: number? } }

-- ===== ability moves =======================================================
-- Keyframes like the attacks, plus `spin` (turns of the whole body over [from,
-- to] of the move) and `dip` (how far the hips drop throughout). `leap` carries
-- the body from where it took off (the server has already moved the hero) up
-- through an arc of `lift` studs, landing at `land` of the move.
export type AbilityAnim = { time: number, keys: { Key }, spin: { turns: number, from: number, to: number }?, dip: number?,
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

HeroMoves.ABILITIES = {
	-- the weapon held out flat, two full turns
	Whirlwind = {
		time = 0.68, spin = { turns = 2, from = 0.1, to = 0.86 },
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.1, p = with(LOW, { rs = { 70, -60, 0 }, re = { 60, 0, 0 }, rw = { -40, -80, 0 }, ls = { 40, 30, 0 }, le = { 70, 0, 0 },
				waist = { 6, -30, 0 }, neck = { 0, 20, 0 }, grip = 1 }) },
			{ t = 0.2, p = with(LOW, { rs = { 84, -46, 0 }, re = { 6, 0, 0 }, rw = { -72, -90, 0 }, ls = { 74, 70, 0 }, le = { 14, 0, 0 },
				waist = { 12, -8, 0 }, grip = 1 }) },
			{ t = 0.82, p = with(LOW, { rs = { 84, -30, 0 }, re = { 6, 0, 0 }, rw = { -72, -90, 0 }, ls = { 74, 70, 0 }, le = { 14, 0, 0 },
				waist = { 12, 6, 0 }, grip = 1 }) },
			{ t = 1.0, p = {} },
		},
	},
	-- both hands raised to the sky, then hurled forward
	Meteor = {
		time = 0.75,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.34, p = with(STAND, { rs = { 164, -20, 0 }, re = { 20, 0, 0 }, rw = { -8, 0, 0 },
				ls = { 164, 20, 0 }, le = { 20, 0, 0 }, lw = { 10, 0, 0 }, waist = { -14, 0, 0 }, neck = { -22, 0, 0 }, dip = -0.06 }) },
			{ t = 0.46, p = with(STAND, { rs = { 168, -16, 0 }, re = { 14, 0, 0 }, rw = { -8, 0, 0 },
				ls = { 168, 16, 0 }, le = { 14, 0, 0 }, waist = { -16, 0, 0 }, neck = { -24, 0, 0 }, dip = -0.08 }) },
			{ t = 0.6, snap = true, p = with(STEP_L, { rs = { 90, -4, 0 }, re = { 0, 0, 0 }, rw = { -56, 0, 0 },
				ls = { 90, 4, 0 }, le = { 0, 0, 0 }, lw = { 30, 0, 0 }, waist = { 22, 0, 0 }, neck = { -6, 0, 0 }, dip = 0.4 }) },
			{ t = 1.0, p = {} },
		},
	},
	-- a low lunge, weapon driven forward, off arm swept back
	Dash = {
		time = 0.42,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.14, p = with(LOW, { rs = { 10, -30, 0 }, re = { 100, 0, 0 }, rw = { -60, 0, 0 }, ls = { 40, 10, 0 }, le = { 60, 0, 0 },
				waist = { 18, -24, 0 }, neck = { -8, 20, 0 }, grip = 1 }) },
			{ t = 0.34, snap = true, p = with(STEP_L, { rs = { 74, -12, 0 }, re = { 4, 0, 0 }, rw = { -72, 0, 0 },
				ls = { -46, 14, 0 }, le = { 20, 0, 0 }, waist = { 30, 14, 0 }, neck = { -24, -10, 0 }, dip = 0.7, grip = 1 }) },
			{ t = 0.7, p = with(STEP_L, { rs = { 70, -10, 0 }, re = { 8, 0, 0 }, rw = { -72, 0, 0 },
				ls = { -42, 14, 0 }, le = { 20, 0, 0 }, waist = { 26, 12, 0 }, neck = { -20, -8, 0 }, dip = 0.6, grip = 1 }) },
			{ t = 1.0, p = {} },
		},
	},
	-- out of the shadow, low, both blades driven into the back
	Shadowstep = {
		time = 0.5,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.14, p = with(LOW, { rs = { 40, -40, 0 }, re = { 118, 0, 0 }, rw = { -40, 0, 0 }, ls = { 40, 40, 0 }, le = { 118, 0, 0 }, lw = { -40, 0, 0 },
				waist = { 24, 0, 0 }, neck = { -14, 0, 0 }, dip = 0.8 }) },
			{ t = 0.32, snap = true, p = with(STEP_L, { rs = { 66, 6, 0 }, re = { 4, 0, 0 }, rw = { -82, 0, 0 }, ls = { 62, -6, 0 }, le = { 10, 0, 0 }, lw = { -82, 0, 0 },
				waist = { 32, 0, 0 }, neck = { -24, 0, 0 }, dip = 0.6 }) },
			{ t = 0.62, p = with(STEP_L, { rs = { 60, 8, 0 }, re = { 10, 0, 0 }, rw = { -82, 0, 0 }, ls = { 56, -8, 0 }, le = { 14, 0, 0 }, lw = { -82, 0, 0 },
				waist = { 30, 0, 0 }, neck = { -22, 0, 0 }, dip = 0.6 }) },
			{ t = 1.0, p = {} },
		},
	},
	-- raised high, then slammed down on the ground
	FrostNova = {
		time = 0.65,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.3, p = with(STAND, { rs = { 152, -14, 0 }, re = { 40, 0, 0 }, rw = { -30, 0, 0 }, ls = { 150, 20, 0 }, le = { 40, 0, 0 },
				waist = { -14, 0, 0 }, neck = { -14, 0, 0 }, dip = -0.08, grip = 1 }) },
			{ t = 0.45, snap = true, p = with(LOW, { rs = { 44, -14, 0 }, re = { 10, 0, 0 }, rw = { -10, 0, 0 }, ls = { 38, 26, 0 }, le = { 4, 0, 0 }, lw = { 30, 0, 0 },
				waist = { 34, 0, 0 }, neck = { -4, 0, 0 }, dip = 0.9, grip = 1 }) },
			{ t = 0.72, p = with(LOW, { rs = { 42, -14, 0 }, re = { 14, 0, 0 }, rw = { -10, 0, 0 }, ls = { 36, 26, 0 }, le = { 8, 0, 0 }, lw = { 30, 0, 0 },
				waist = { 32, 0, 0 }, neck = { -4, 0, 0 }, dip = 0.86, grip = 1 }) },
			{ t = 1.0, p = {} },
		},
	},
	-- a spring off the back foot, both claws out in front, then torn down
	Pounce = {
		time = 0.46, leap = { lift = 1.6, land = 0.38 },
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.16, p = { rs = { 128, -34, 0 }, re = { 48, 0, 0 }, ls = { 128, 34, 0 }, le = { 48, 0, 0 },
				lh = { 44, 0, 0 }, lk = { -80, 0, 0 }, rh = { -30, 0, 0 }, rk = { -26, 0, 0 }, waist = { 16, 0, 0 }, neck = { -20, 0, 0 }, dip = 0.1 } },
			{ t = 0.44, snap = true, p = with(LOW, { rs = { 56, 22, 0 }, re = { 8, 0, 0 }, ls = { 56, -22, 0 }, le = { 8, 0, 0 },
				waist = { 38, 0, 0 }, neck = { -28, 0, 0 }, dip = 0.66 }) },
			{ t = 0.7, p = with(LOW, { rs = { 34, 30, 0 }, re = { 18, 0, 0 }, ls = { 34, -30, 0 }, le = { 18, 0, 0 },
				waist = { 38, 0, 0 }, neck = { -28, 0, 0 }, dip = 0.66 }) },
			{ t = 1.0, p = {} },
		},
	},
	-- it comes out: folded up small, then thrown open to roar
	Change = {
		time = 0.85,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.24, p = with(LOW, { rs = { 78, 44, 0 }, re = { 120, 0, 0 }, ls = { 78, -44, 0 }, le = { 120, 0, 0 },
				waist = { 52, 0, 0 }, neck = { 30, 0, 0 }, dip = 1 }) },
			{ t = 0.44, snap = true, p = with(STAND, { rs = { 30, -84, 0 }, re = { 40, 0, 0 }, ls = { 30, 84, 0 }, le = { 40, 0, 0 },
				lh = { 22, 14, 0 }, lk = { -30, 0, 0 }, rh = { 10, -14, 0 }, rk = { -30, 0, 0 }, waist = { -20, 0, 0 }, neck = { -34, 0, 0 }, dip = 0.24 }) },
			{ t = 0.78, p = with(STAND, { rs = { 34, -80, 0 }, re = { 46, 0, 0 }, ls = { 34, 80, 0 }, le = { 46, 0, 0 },
				lh = { 22, 14, 0 }, lk = { -30, 0, 0 }, rh = { 10, -14, 0 }, rk = { -30, 0, 0 }, waist = { -16, 0, 0 }, neck = { -30, 0, 0 }, dip = 0.26 }) },
			{ t = 1.0, p = {} },
		},
	},
	-- one claw after the other, as fast as they go
	Maul = {
		time = 0.95,
		keys = repeatKeys(3, 0.04, 0.9,
			with(STEP_R, { rs = { 60, 32, 0 }, re = { 10, 0, 0 }, ls = { 130, 50, 0 }, le = { 72, 0, 0 }, waist = { 26, 28, 0 }, neck = { -16, -20, 0 }, dip = 0.46 }),
			with(STEP_L, { ls = { 60, -32, 0 }, le = { 10, 0, 0 }, rs = { 130, -50, 0 }, re = { 72, 0, 0 }, waist = { 26, -28, 0 }, neck = { -16, 20, 0 }, dip = 0.46 })),
	},
	-- the light held up to look about, then a lamp stood on the ground with the free hand
	PlantLamp = {
		time = 0.62,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.22, p = with(STAND, { rs = { 136, -14, 0 }, re = { 22, 0, 0 }, rw = { -70, 0, 0 }, ls = { 70, 4, 0 }, le = { 70, 0, 0 },
				waist = { -8, 0, 0 }, neck = { -8, 0, 0 }, dip = 0 }) },
			{ t = 0.42, snap = true, p = with(LOW, { rs = { 104, -34, 0 }, re = { 20, 0, 0 }, rw = { -70, 0, 0 }, ls = { 50, -8, 0 }, le = { 6, 0, 0 }, lw = { 24, 0, 0 },
				waist = { 34, -6, 0 }, neck = { -8, 4, 0 }, dip = 0.86 }) },
			{ t = 0.7, p = with(LOW, { rs = { 108, -34, 0 }, re = { 20, 0, 0 }, rw = { -72, 0, 0 }, ls = { 46, -8, 0 }, le = { 10, 0, 0 }, lw = { 24, 0, 0 },
				waist = { 30, -6, 0 }, neck = { -8, 4, 0 }, dip = 0.8 }) },
			{ t = 1.0, p = {} },
		},
	},
	-- a crouch, a leap with the weapon overhead, a crushing landing
	Leap = {
		time = 0.72, leap = { lift = 7, land = 0.6 },
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.1, p = with(LOW, { rs = { 10, -30, 0 }, re = { 90, 0, 0 }, ls = { 10, 10, 0 }, le = { 60, 0, 0 }, waist = { 26, 0, 0 }, neck = { -14, 0, 0 }, grip = 1 }) },
			{ t = 0.34, p = { rs = { 160, -6, 0 }, re = { 64, 0, 0 }, rw = { 6, 0, 0 }, ls = { 150, 6, 0 }, le = { 60, 0, 0 },
				rh = { 40, 0, 0 }, rk = { -90, 0, 0 }, lh = { -6, 0, 0 }, lk = { -70, 0, 0 }, waist = { -18, 0, 0 }, neck = { 4, 0, 0 }, dip = 0, grip = 1 } },
			{ t = 0.6, snap = true, p = with(LOW, { rs = { 56, 2, 0 }, re = { 10, 0, 0 }, rw = { -52, 0, 0 }, ls = { 40, 0, 0 }, le = { 40, 0, 0 },
				waist = { 40, 0, 0 }, neck = { -18, 0, 0 }, dip = 0.8, grip = 1 }) },
			{ t = 0.82, p = with(LOW, { rs = { 50, 2, 0 }, re = { 10, 0, 0 }, rw = { -50, 0, 0 }, ls = { 36, 0, 0 }, le = { 40, 0, 0 },
				waist = { 38, 0, 0 }, neck = { -18, 0, 0 }, dip = 0.8, grip = 1 }) },
			{ t = 1.0, p = {} },
		},
	},
	-- a flurry of thrusts, then a full lunge
	Flurry = {
		time = 0.68,
		keys = repeatKeys(5, 0.02, 0.62,
			with(STEP_L, { rs = { -30, 24, 0 }, re = { 104, 0, 0 }, rw = { -66, 0, 0 }, ls = { 40, 20, 0 }, le = { 60, 0, 0 }, waist = { 8, -26, 0 }, neck = { -4, 24, 0 }, grip = 1 }),
			with(STEP_L, { rs = { 72, -16, 0 }, re = { 16, 0, 0 }, rw = { -66, 0, 0 }, ls = { 40, 10, 0 }, le = { 40, 0, 0 }, waist = { 14, 18, 0 }, neck = { -8, -14, 0 }, grip = 1 }),
			{ { t = 0.78, p = with(STEP_L, { rs = { 88, -20, 0 }, re = { 4, 0, 0 }, rw = { -60, 0, 0 }, ls = { -40, 14, 0 }, le = { 20, 0, 0 },
				waist = { 28, 22, 0 }, neck = { -20, -16, 0 }, dip = 0.7, grip = 1 }) } }),
	},
	-- the weapon held out level, the off hand fanning the hammer six times
	Fan = {
		time = 0.5,
		keys = repeatKeys(6, 0.05, 0.42,
			with(LOW, { rs = { 66, -10, 0 }, re = { 24, 0, 0 }, rw = { 0, 0, 0 }, ls = { 66, -34, 0 }, le = { 48, 0, 0 }, waist = { 0, -8, 0 }, dip = 0.3 }),
			with(LOW, { rs = { 74, -10, 0 }, re = { 26, 0, 0 }, rw = { 4, 0, 0 }, ls = { 58, -12, 0 }, le = { 70, 0, 0 }, waist = { -2, -8, 0 }, dip = 0.3 }),
			{ { t = 0.6, p = with(LOW, { rs = { 68, -10, 0 }, re = { 24, 0, 0 }, ls = { 60, -20, 0 }, le = { 56, 0, 0 }, waist = { 0, -8, 0 }, dip = 0.3 }) } }),
	},
	-- one great low sweep, all the way round
	SoulHarvest = {
		time = 0.7, spin = { turns = 1, from = 0.18, to = 0.72 },
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.16, p = with(LOW, { rs = { 50, -60, 0 }, re = { 60, 0, 0 }, rw = { -30, -80, 0 }, ls = { 40, -10, 0 }, le = { 50, 0, 0 },
				waist = { 12, -42, 0 }, neck = { 0, 30, 0 }, grip = 1 }) },
			{ t = 0.3, p = with(LOW, { rs = { 62, -20, 0 }, re = { 14, 0, 0 }, rw = { -56, -90, 0 }, ls = { 40, 0, 0 }, le = { 40, 0, 0 },
				waist = { 22, 4, 0 }, neck = { -8, 0, 0 }, dip = 0.8, grip = 1 }) },
			{ t = 0.76, p = with(LOW, { rs = { 62, 10, 0 }, re = { 14, 0, 0 }, rw = { -56, -90, 0 }, ls = { 40, 0, 0 }, le = { 40, 0, 0 },
				waist = { 22, 24, 0 }, neck = { -8, -14, 0 }, dip = 0.8, grip = 1 }) },
			{ t = 1.0, p = {} },
		},
	},
	-- arms flung up to the sky and held while the storm breaks
	Storm = {
		time = 1.3,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.15, p = with(STAND, { rs = { 166, -34, 0 }, re = { 10, 0, 0 }, rw = { -10, 0, 0 }, ls = { 166, 34, 0 }, le = { 10, 0, 0 }, lw = { 20, 0, 0 },
				waist = { -14, 0, 0 }, neck = { -28, 0, 0 }, dip = 0.1 }) },
			{ t = 0.85, p = with(STAND, { rs = { 170, -30, 0 }, re = { 14, 0, 0 }, rw = { -10, 0, 0 }, ls = { 170, 30, 0 }, le = { 14, 0, 0 },
				waist = { -16, 0, 0 }, neck = { -30, 0, 0 }, dip = 0.1 }) },
			{ t = 1.0, p = {} },
		},
	},
	-- gestures (Shared/Bonds, SIGNALS). The left hand talks: the right one is full
	EmoteWave = {
		time = 1.9,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.18, p = with(STAND, { ls = { 158, 26, 0 }, le = { 26, 24, 0 }, lw = { 0, 0, 0 }, waist = { -2, 6, 0 }, neck = { -6, 8, 0 } }) },
			{ t = 0.34, p = with(STAND, { ls = { 158, 34, 0 }, le = { 26, -30, 0 }, lw = { 0, 0, 0 }, waist = { -2, 6, 0 }, neck = { -6, 8, 0 } }) },
			{ t = 0.5, p = with(STAND, { ls = { 158, 26, 0 }, le = { 26, 24, 0 }, lw = { 0, 0, 0 }, waist = { -2, 6, 0 }, neck = { -6, 8, 0 } }) },
			{ t = 0.66, p = with(STAND, { ls = { 158, 34, 0 }, le = { 26, -30, 0 }, lw = { 0, 0, 0 }, waist = { -2, 6, 0 }, neck = { -6, 8, 0 } }) },
			{ t = 0.8, p = with(STAND, { ls = { 156, 28, 0 }, le = { 26, 12, 0 }, lw = { 0, 0, 0 }, neck = { -4, 6, 0 } }) },
			{ t = 1.0, p = {} },
		},
	},
	EmoteCheer = {
		time = 1.8,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.14, p = with(LOW, { rs = { 60, -20, 0 }, re = { 90, 0, 0 }, ls = { 60, 20, 0 }, le = { 90, 0, 0 }, waist = { 14, 0, 0 } }) },
			{ t = 0.28, snap = true, p = with(STAND, { rs = { 170, -24, 0 }, re = { 8, 0, 0 }, ls = { 170, 24, 0 }, le = { 8, 0, 0 }, waist = { -12, 0, 0 }, neck = { -20, 0, 0 }, dip = -0.1 }) },
			{ t = 0.46, p = with(STAND, { rs = { 140, -20, 0 }, re = { 60, 0, 0 }, ls = { 140, 20, 0 }, le = { 60, 0, 0 }, waist = { -4, 0, 0 }, neck = { -10, 0, 0 }, dip = 0.16 }) },
			{ t = 0.6, snap = true, p = with(STAND, { rs = { 170, -24, 0 }, re = { 8, 0, 0 }, ls = { 170, 24, 0 }, le = { 8, 0, 0 }, waist = { -12, 0, 0 }, neck = { -20, 0, 0 }, dip = -0.1 }) },
			{ t = 0.8, p = with(STAND, { rs = { 165, -24, 0 }, re = { 12, 0, 0 }, ls = { 165, 24, 0 }, le = { 12, 0, 0 }, waist = { -10, 0, 0 }, neck = { -18, 0, 0 } }) },
			{ t = 1.0, p = {} },
		},
	},
	EmoteBow = {
		time = 2,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.3, p = with(STEP_R, { rs = { -20, -40, 0 }, re = { 20, 0, 0 }, ls = { 40, -34, 0 }, le = { 96, 0, 0 }, waist = { 46, 0, 0 }, neck = { 18, 0, 0 }, dip = 0.16 }) },
			{ t = 0.72, p = with(STEP_R, { rs = { -22, -42, 0 }, re = { 20, 0, 0 }, ls = { 40, -34, 0 }, le = { 98, 0, 0 }, waist = { 50, 0, 0 }, neck = { 20, 0, 0 }, dip = 0.18 }) },
			{ t = 1.0, p = {} },
		},
	},
	-- an open hand held out, the fingers calling twice
	EmoteTaunt = {
		time = 1.7,
		keys = {
			{ t = 0.0, p = {} },
			{ t = 0.2, p = with(STAND, { ls = { 78, 10, 0 }, le = { 20, 0, 0 }, lw = { 30, 90, 0 }, waist = { -4, -10, 0 }, neck = { -6, 8, 0 } }) },
			{ t = 0.38, p = with(STAND, { ls = { 66, 10, 0 }, le = { 70, 0, 0 }, lw = { 50, 90, 0 }, waist = { -4, -8, 0 }, neck = { -8, 8, 0 } }) },
			{ t = 0.54, p = with(STAND, { ls = { 78, 10, 0 }, le = { 20, 0, 0 }, lw = { 30, 90, 0 }, waist = { -4, -10, 0 }, neck = { -6, 8, 0 } }) },
			{ t = 0.72, p = with(STAND, { ls = { 66, 10, 0 }, le = { 70, 0, 0 }, lw = { 50, 90, 0 }, waist = { -4, -8, 0 }, neck = { -8, 8, 0 } }) },
			{ t = 1.0, p = {} },
		},
	},
} :: { [string]: AbilityAnim }

-- ===== reading a move ======================================================

HeroMoves.ARMS = { "rs", "re", "rw", "ls", "le", "lw" }
HeroMoves.TORSO = { "waist", "neck" }
HeroMoves.LEGS = { "rh", "rk", "lh", "lk" }
HeroMoves.NUMBERS = { "grip", "draw", "arrow", "dip", "turn" }
local TURNS = { "rs", "re", "rw", "ls", "le", "lw", "waist", "neck", "rh", "rk", "lh", "lk" }
local ZERO: Rot = { 0, 0, 0 }

function HeroMoves.rot(v: Rot): CFrame
	return CFrame.Angles(0, math.rad(v[2] or 0), 0) * CFrame.Angles(math.rad(v[1] or 0), 0, 0) * CFrame.Angles(0, math.rad(v[3] or 0), 0)
end

local function between(a: any, b: any, t: number): Rot
	return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

-- a full pose, `t` of the way from a to b; what neither gives comes from `base`
function HeroMoves.blend(a: Pose, b: Pose, t: number, base: Pose?): Pose
	local under = base or {}
	local out: Pose = {}
	for _, k in TURNS do out[k] = between(a[k] or under[k] or ZERO, b[k] or under[k] or ZERO, t) end
	for _, k in HeroMoves.NUMBERS do
		local x, y = a[k] or under[k] or 0, b[k] or under[k] or 0
		out[k] = x + (y - x) * t
	end
	return out
end

-- the move's pose at time a (0 to 1), blended from and to `base`
function HeroMoves.sample(keys: { Key }, a: number, base: Pose): Pose
	local k0, k1 = keys[1], keys[#keys]
	for i = 1, #keys - 1 do
		if a >= keys[i].t and a <= keys[i + 1].t then
			k0, k1 = keys[i], keys[i + 1]
			break
		end
	end
	local span = k1.t - k0.t
	local x = span > 0 and math.clamp((a - k0.t) / span, 0, 1) or 1
	local w = k1.snap and 1 - (1 - x) ^ 2.6 or x * x * (3 - 2 * x)
	return HeroMoves.blend(k0.p, k1.p, w, base)
end

-- ===== the hand that follows ===============================================

local function towards(a: Vector3, b: Vector3): CFrame
	local axis = a:Cross(b)
	if axis.Magnitude < 1e-5 then return CFrame.new() end
	return CFrame.fromAxisAngle(axis.Unit, math.acos(math.clamp(a.Unit:Dot(b.Unit), -1, 1)))
end

-- Turn an arm so that its fist closes round `target`, with the thumb pointing
-- along `axis`. Everything is in the torso's frame. s: the shoulder joint; u:
-- shoulder to elbow; l: elbow to wrist; g: wrist to the middle of the fist (+Y
-- out of the thumb side). `hint` keeps the elbow where the pose had it.
function HeroMoves.reach(s: CFrame, u: CFrame, l: CFrame, g: CFrame, target: Vector3, axis: Vector3, hint: CFrame): (CFrame, CFrame, CFrame)
	local lu, ll = u.Position.Magnitude, l.Position.Magnitude
	local ts, te, tw = hint, CFrame.new(), CFrame.new()
	local palm = (target - s.Position).Unit * g.Position.Magnitude
	for _ = 1, 4 do
		local p = s:PointToObjectSpace(target - palm)
		local d = math.clamp(p.Magnitude, math.abs(lu - ll) + 0.05, lu + ll - 0.01)
		local bend = math.acos(math.clamp((d * d - lu * lu - ll * ll) / (2 * lu * ll), -1, 1))
		te = CFrame.Angles(math.min(bend, 2.6), 0, 0)
		local v = (u * te * l).Position
		ts = towards(hint:VectorToWorldSpace(v), p) * hint
		local wrist = (s * ts * u * te * l).Rotation
		local thumb = wrist:VectorToWorldSpace(g.UpVector)
		tw = wrist:Inverse() * towards(thumb, axis) * wrist
		palm = (wrist * tw):VectorToWorldSpace(g.Position)
	end
	return ts, te, tw
end

return HeroMoves
