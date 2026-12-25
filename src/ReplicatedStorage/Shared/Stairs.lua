--!strict
-- Stairs
-- Two ways down. On some floors a dark stair stands beside the lit one: it leads
-- to a floor with little light, tougher foes and more elites, and in return
-- better gear, more gold and one more treasure room. Rules and numbers are here;
-- Server/DarkStair builds the archway, RunManager holds the party's vote.
--
-- Everything follows from the run's seed and the floor's number, so a daily (or
-- a shared seed) offers the same stairs to everyone. A run on a dark floor keeps
-- its number in runState.DarkFloor, which is saved with the run.

local GameConfig = require(script.Parent.GameConfig)
local RNG = require(script.Parent.RNG)

local Stairs = {}

-- every number there is to tune
Stairs.TUNE = {
	FromFloor = 3,      -- the first floor with a dark stair (so floor 4 is the first dark one)
	Chance = 0.58,      -- where one may stand. With never two in a row: 2 floors in 5
	Beside = 22,        -- studs between the two stairs
	Reach = 7,          -- how near a hero stands to take the dark one

	-- on a dark floor
	Foes = { Health = 1.25, Damage = 1.15, Elite = 2 }, -- x a lit floor's
	Treasure = 1,       -- treasure rooms on top of what the floor has
	GearLuck = 1.4,     -- a piece's odds, x this for every step of rarity above Common
	Gold = 1.25,        -- x gold from foes and goals

	-- how dark it is. Shares are of what the depth has when lit
	Look = {
		Ambient = 0.45, AmbientLow = 0.6, -- (low graphics draw fewer lamps, so more is left)
		Fog = Color3.fromRGB(10, 7, 16), FogStart = 24, FogEnd = 150,
		Lamps = 0.35, LampReach = 0.7,    -- brightness and reach of the floor's own lamps
		Carry = { Reach = 34, Bright = 1.5 }, -- the light a hero carries there
		-- the Pact "Snuffed": how far every floor is on the way to dark, and its small light
		SnuffedDim = 0.5,
		Small = { Reach = 18, Bright = 1 },
	},
}
local TUNE = Stairs.TUNE

-- the two ways, as they are named everywhere
Stairs.LIT, Stairs.DARK = "lit", "dark"
Stairs.COLOR = Color3.fromRGB(150, 112, 222)

local SALT = 7368787 -- keeps these dice apart from the floors' own

-- ===== where they stand =====================================================

local function isRest(floor: number): boolean -- (as RunManager.isRestFloor)
	return floor % 10 == 0
end

-- bosses, rest floors and the first floors are never dark
function Stairs.canBeDark(floor: number): boolean
	return floor > TUNE.FromFloor and not GameConfig.IsBossFloor(floor) and not isRest(floor)
end

-- may this floor's exit have two ways down?
function Stairs.mayOffer(floor: number): boolean
	return floor >= TUNE.FromFloor and floor ~= GameConfig.FinalFloor and not isRest(floor) and Stairs.canBeDark(floor + 1)
end

-- does it, in the run with this seed? One throw for each floor from the top, so
-- no floor's answer depends on which way the heroes went.
function Stairs.offered(floor: number, seed: number): boolean
	if not Stairs.mayOffer(floor) then return false end
	local rng = RNG.new(seed + SALT)
	local last = false
	for f = 1, floor do
		local roll = rng:Float(0, 1)
		last = not last and Stairs.mayOffer(f) and roll < TUNE.Chance
	end
	return last
end

-- is this run on a dark floor right now?
function Stairs.isDark(runState: any): boolean
	return runState ~= nil and runState.DarkFloor ~= nil and runState.DarkFloor == runState.Floor
end

-- ===== the treasure room ====================================================

export type Cell = { id: number, gx: number, gy: number }
local SIDES = { { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 } }

-- Where a dark floor's extra room goes on the grid. The rooms the lit floor has
-- all stay as they are; this one hangs off the edge: never beside the spawn room
-- (the first room is always a fight), and if it can be, with one door only and
-- not through the exit room.
function Stairs.extraCell(cells: { Cell }, spawnId: number, exitId: number, seed: number, floor: number): (number, number)
	local taken: { [string]: Cell } = {}
	local spawn = cells[1]
	for _, c in cells do
		taken[c.gx .. "," .. c.gy] = c
		if c.id == spawnId then spawn = c end
	end
	local best: { Vector2 }, bestRank = {}, math.huge
	local looked: { [string]: boolean } = {}
	for _, c in cells do
		for _, side in SIDES do
			local gx, gy = c.gx + side[1], c.gy + side[2]
			local key = gx .. "," .. gy
			if taken[key] or looked[key] then continue end
			looked[key] = true
			if math.abs(gx - spawn.gx) + math.abs(gy - spawn.gy) <= 1 then continue end
			local rank = 0
			for _, d in SIDES do
				local near = taken[(gx + d[1]) .. "," .. (gy + d[2])]
				if near then rank += near.id == exitId and 5 or 1 end
			end
			if rank < bestRank then best, bestRank = {}, rank end
			if rank == bestRank then table.insert(best, Vector2.new(gx, gy)) end
		end
	end
	-- (the farthest room always has a free side, so there is one to pick)
	local at = RNG.new(seed + floor * 15013 + SALT + #cells):Pick(best)
	return at.X, at.Y
end

-- ===== light ================================================================

-- what a client needs to know: how far from lit (0) to dark (1), and the light
-- its hero carries
export type Gloom = { dark: boolean, dim: number, reach: number, bright: number }

-- nil where nothing is darker than usual
function Stairs.gloom(dark: boolean, snuffed: boolean): Gloom?
	if not dark and not snuffed then return nil end
	local light = snuffed and TUNE.Look.Small or TUNE.Look.Carry
	return { dark = dark, dim = dark and 1 or TUNE.Look.SnuffedDim, reach = light.Reach, bright = light.Bright }
end

-- a share of something, as dim as this floor is
function Stairs.share(dim: number, whenDark: number): number
	return 1 - dim * (1 - whenDark)
end

-- ===== the party's vote =====================================================
-- One entry for each hero still alive in the run. Whoever left or died is not in
-- the list, so their vote is gone with them; a hero who is down and had not
-- chosen neither counts nor holds the others up.

export type Voter = { pick: string?, downed: boolean? }

-- votes for the lit stair, for the dark one, and how many heroes count
function Stairs.tally(voters: { Voter }): (number, number, number)
	local lit, dark, of = 0, 0, 0
	for _, v in voters do
		if v.pick == Stairs.DARK then dark += 1 elseif v.pick then lit += 1 end
		if v.pick or not v.downed then of += 1 end
	end
	return lit, dark, of
end

-- Which way the party goes; nil while the vote goes on, and when nobody who chose
-- is left (then there is no vote any more: see Stairs.isOff). It ends when everyone on
-- their feet has chosen, or when time is up. The dark stair needs more than half
-- of those who count, so a tie goes to the lit one, and so does a hero who never
-- said a word: nobody is taken into the dark by a minority.
function Stairs.decide(voters: { Voter }, timeUp: boolean): string?
	local lit, dark, of = Stairs.tally(voters)
	if lit + dark == 0 then return nil end
	if not timeUp then
		local standing = 0
		for _, v in voters do
			if not v.downed then
				standing += 1
				if not v.pick then return nil end
			end
		end
		if standing == 0 then return nil end
	end
	return dark * 2 > of and Stairs.DARK or Stairs.LIT
end

-- has everyone who chose left or died? Then those still here are not dragged off
function Stairs.isOff(voters: { Voter }): boolean
	local lit, dark = Stairs.tally(voters)
	return lit + dark == 0
end

return Stairs
