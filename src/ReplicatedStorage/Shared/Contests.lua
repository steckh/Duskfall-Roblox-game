--!strict
-- Contests
-- The runs everybody takes on the same terms, beside the Daily Descent
-- (Shared/Daily):
--   weekly   the Weekly Descent: one dungeon and one strange rule for a whole
--            week. Go as often as you like, the deepest floor counts.
--   rush     the Boss Rush: every boss in a row, nothing else, against the clock.
-- Both are walked alone. The server owns the seed and the rule; clients show them.

local Contests = {}

Contests.ECHO_MULT = 2      -- the first Weekly Descent of a week pays this much more
Contests.RUSH_FROM = 10     -- the Boss Rush opens at this best floor
Contests.RUSH_ECHOES = 45   -- for every boss beaten in it
Contests.RUSH_ALL = 400     -- and for the last one, once a week

-- ===== the weeks =====

-- weeks since the epoch, changing on Monday at 00:00 UTC (as Shared/Bounties)
function Contests.week(t: number?): number
	return math.floor(((t or os.time()) / 86400 + 3) / 7)
end
function Contests.secondsLeft(t: number?): number
	local now = t or os.time()
	return ((Contests.week(now) + 1) * 7 - 3) * 86400 - now
end
function Contests.seedFor(week: number, kind: string): number
	local x = (week * 2654435761 + (kind == "rush" and 60013 or 31337)) % 2147483647
	return (x * 48271) % 2147483647
end

-- ===== the strange rules =====
-- Foes: Count (how many), Health, Damage, Speed, Cooldown, Size
-- Hero: multiplies the run's modifiers of the same names
-- the rest is read where it happens: Hazard (in every ordinary fight), Pacts,
-- Lend (another weapon on every floor), Drain and Feed (shares of full health:
-- lost each second of a fight, won back with each kill)

export type Rule = {
	Id: string, Name: string, Desc: string, Icon: string,
	Count: number?, Health: number?, Damage: number?, Speed: number?, Cooldown: number?, Size: number?,
	Hero: { [string]: number }?, Hazard: string?, Pacts: { string }?, Lend: boolean?, Drain: number?, Feed: number?,
}

Contests.Rules = {
	{ Id = "Giants", Name = "Land of Giants", Icon = "▲",
		Desc = "Half as many foes. Each is half again as big, and far tougher.",
		Count = 0.55, Health = 1.8, Damage = 1.2, Speed = 0.9, Size = 1.45 },
	{ Id = "Borrowed", Name = "Borrowed Blades", Icon = "⚔",
		Desc = "Every floor puts a different weapon in your hands.",
		Lend = true },
	{ Id = "HighTide", Name = "High Tide", Icon = "≈",
		Desc = "The water has come up from below. Every ordinary fight floods.",
		Hazard = "flood" },
	{ Id = "Glass", Name = "Made of Glass", Icon = "◇",
		Desc = "You hit twice as hard. So does everything else.",
		Damage = 1.9, Hero = { DamageMult = 2, AbilityDamageMult = 2 } },
	{ Id = "Swarm", Name = "The Swarm", Icon = "※",
		Desc = "Nearly twice as many foes, each small and half as tough.",
		Count = 1.8, Health = 0.5, Damage = 0.6, Speed = 1.08, Size = 0.72 },
	{ Id = "Hungry", Name = "The Hungry Dark", Icon = "♥",
		Desc = "Fights drain your health. Every kill gives some of it back.",
		Drain = 0.012, Feed = 0.045 },
	{ Id = "Quicksilver", Name = "Quicksilver", Icon = "»",
		Desc = "Everything is faster: your feet, your blade, and theirs.",
		Speed = 1.3, Cooldown = 0.75, Hero = { MoveSpeedMult = 1.18, AttackSpeedMult = 1.3, RollCooldownMult = 0.8 } },
	{ Id = "Lightless", Name = "Lights Out", Icon = "●",
		Desc = "Every floor is dim and full of elites. Gold is worth double.",
		Pacts = { "Snuffed", "Teeming" }, Hero = { GoldMult = 2 } },
} :: { Rule }

Contests.ById = {} :: { [string]: Rule }
for _, r in Contests.Rules do Contests.ById[r.Id] = r end

function Contests.ruleFor(week: number): Rule
	return Contests.Rules[(week * 3 + 1) % #Contests.Rules + 1]
end

-- ===== the rush =====

Contests.RUSH_HEAL = 0.6 -- of max health, between two bosses
Contests.RUSH_STEP = 5 -- from boss floor to boss floor
-- the rush lends a level, boons and a weapon, never armor or upgrades: its bosses
-- are that much weaker (their health and their blows) the further down it is
function Contests.rushEase(floor: number): (number, number)
	local hall = floor // Contests.RUSH_STEP
	return math.max(0.45, 1 - 0.1 * (hall - 1)), math.max(0.5, 1 - 0.09 * (hall - 1))
end
function Contests.rushBosses(lastFloor: number): number
	return lastFloor // Contests.RUSH_STEP
end

-- One number that sorts: more bosses first, then less time
local SPAN = 100000
function Contests.rushScore(bosses: number, seconds: number): number
	return bosses * SPAN + math.clamp(SPAN - 1 - math.floor(seconds), 0, SPAN - 1)
end
function Contests.readRush(score: number): (number, number)
	return score // SPAN, SPAN - 1 - score % SPAN
end
function Contests.clock(seconds: number): string
	return ("%d:%02d"):format(seconds // 60, math.floor(seconds % 60))
end

return Contests
