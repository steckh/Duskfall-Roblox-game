--!strict
-- Hazards
-- Some fight rooms fight back: loose ceilings, powder kegs, a runaway cart,
-- crystals that burst, thin ice, lava vents. This module says which hazard
-- belongs to which depth and holds every number there is to tune.
-- Server/Hazards runs them, Client/HazardEffects draws them.

local Hazards = {}

-- Times are seconds of play (they stand still while a boon is picked), lengths
-- are studs. `Hero` is the share of a hero's max health one hit costs.
Hazards.TUNE = {
	FromFloor = 3,
	Chance = 0.3,      -- for each ordinary fight room without a goal or a shade
	First = 3,         -- quiet after the gates shut
	Between = 1,       -- a hero is hurt by one source at most in this time
	Foe = 3,           -- a foe loses this many times the hero's share, of its own health
	Elite = 1.5,       -- an elite this many; a boss nothing
	Height = 9,        -- how far above or below the mark a body still counts
	-- where nothing may stand: either side of the way in from a door, by the
	-- walls, and around the points foes appear at
	Way = 8, Wall = 8, Spawn = 3,

	ceiling = {
		Hero = 0.12,
		Radius = 6,
		Warn = 1.2,
		Every = 2.6,
		Spread = 6,    -- the shadow falls this near to a hero, at most
	},
	kegs = {
		Hero = 0.14,
		Count = { 3, 5 }, Fewest = 2, Apart = 10, Foot = 2,
		Fuse = 0.9,
		Radius = 9,
		Chain = 14,    -- a blast lights kegs this near, with a full fuse of their own
	},
	cart = {
		Hero = 0.14,
		Warn = 1.5,
		Every = 6,     -- from the end of one run to the next bell
		Speed = 48,
		Half = 3.4,    -- half the width it sweeps
		Length = 6,
		Least = 44, Most = 90, -- how long its track can be
		Grace = 0.1,   -- the cart a hero sees runs this far behind the server's
	},
	crystals = {
		Hero = 0.12,
		Count = { 3, 4 }, Fewest = 2, Apart = 15, Foot = 2.5,
		Hum = 1.1,
		Inner = 5, Outer = 13, -- the ring hurts between these: right beside it is safe
		Chain = 17,
		Grow = 9,      -- until it can sing again
	},
	ice = {
		Hero = 0.1,
		Count = { 4, 5 }, Fewest = 2, Apart = 13, Foot = 5.5,
		Radius = 5.5,
		Crack = 1.1,   -- of standing on it
		Hole = 6,      -- until it has frozen over again
		Chill = 0.45, ChillTime = 1.5,
		Slow = 0.5, SlowTime = 2,
		Heavy = 5.5,   -- a foe this wide breaks it too, as elites do
	},
	vents = {
		Hero = 0.12,
		Count = { 4, 6 }, Fewest = 2, Apart = 12, Foot = 4.5,
		Radius = 4.5,
		Quiet = 2, Glow = 1, Jet = 1,
	},
	flood = {
		Hero = 0.09,
		Count = { 3, 4 }, Fewest = 2, Apart = 16, Foot = 5,
		Half = 4.6,    -- half the side of a raft
		Dry = 6.5,     -- between two floods
		Rise = 2.6, High = 3, Fall = 1.4,
		Deep = 2.1,    -- how high the water comes
		Every = 1.5,   -- in the water, a blow this often
		Chill = 0.3, ChillTime = 1.6,
		Hurry = 1.4,   -- so much faster once the Tide is hurt
	},

	-- only in the halls of bosses: something falls on a mark, and stays
	slime = { Hero = 0.05, Radius = 6.5, Warn = 1.2, Every = 5, Stay = 7, Spread = 7, Chill = 0.3 },
	webs = { Hero = 0.05, Radius = 7.5, Warn = 1.2, Every = 4.2, Stay = 8, Spread = 7, Chill = 0.45 },
	night = { Hero = 0.08, Radius = 7, Warn = 1.2, Every = 4.2, Stay = 6, Spread = 8, Chill = 0.2, Again = 1.4 },

	-- in the hall of a boss (Hazards.HALLS)
	Hall = {
		Hero = 0.7,    -- a hero is hurt so much of the usual share: the boss is enough
		Every = 1.5,   -- rocks fall this much less often
		Kegs = 0.04, Crystals = 0.03, -- what one costs the boss, of its full health
	},
}

-- what stands in the rooms of each depth (six floors each; the last one goes on)
local DEPTHS = {
	{ "ceiling", "kegs" }, -- the Old Workings
	{ "cart", "kegs" },    -- Forsaken Delvings
	{ "crystals" },        -- Amethyst Hollows
	{ "ice" },             -- Frostvein Depths
	{ "vents" },           -- Emberdeep
	{ "flood", "cart" },   -- the Drowned Works
}
function Hazards.kindsFor(floor: number): { string }
	return DEPTHS[math.clamp(math.floor((floor - 1) / 6) + 1, 1, #DEPTHS)]
end

-- At half health a boss's hall changes: what was only ground begins to fight.
-- `Kind` is the hazard, `Say` what the heroes are told.
Hazards.HALLS = {
	Boss_SlimeKing = { Kind = "slime", Say = "The King is coming apart. Keep out of the slime." },
	Boss_BoneLord = { Kind = "ceiling", Say = "The vault is coming down. Keep clear of the shadows." },
	Boss_SpiderQueen = { Kind = "webs", Say = "Her webs are falling. They hold whoever stands in them." },
	Boss_BruteChieftain = { Kind = "kegs", Say = "His powder is in the open. Blow a keg up beside him." },
	Boss_Archmage = { Kind = "crystals", Say = "The crystals wake. Strike one when he stands in its ring." },
	Boss_Lich = { Kind = "ice", Say = "The floor freezes. Don't stop on thin ice." },
	Boss_DuskWyrm = { Kind = "vents", Say = "The ground splits. The vents glow before they blow." },
	Boss_Titan = { Kind = "ceiling", Say = "He shakes the roof loose. Keep clear of the shadows." },
	Boss_Nightmare = { Kind = "night", Say = "The light goes out. Stay off the black pools." },
	Boss_Foreman = { Kind = "cart", Say = "The Foreman sends his cart. When the bell rings, stay off the rails." },
	Boss_Tide = { Kind = "flood", Say = "The water comes faster now." },
} :: { [string]: { Kind: string, Say: string } }

-- said as the gates shut
Hazards.SAY = {
	ceiling = "Loose rock overhead. Keep clear of the shadows.",
	kegs = "Powder kegs. One blow lights the fuse.",
	cart = "A cart still runs here. When the bell rings, stay off the rails.",
	crystals = "Singing crystals. Strike one, then get well back or right beside it.",
	ice = "Thin ice. It holds you for a second.",
	vents = "Lava vents. They glow before they blow.",
	flood = "The water rises here. When the bell rings, get on a raft.",
} :: { [string]: string }

-- what a hero was slain by, for the end screen
Hazards.SLAYER = {
	ceiling = "Falling Rock", kegs = "Powder Keg", cart = "Runaway Cart", crystals = "Singing Crystal",
	slime = "Pool of Slime", webs = "Falling Web", night = "Pool of Night",
	ice = "Sheet of Ice", vents = "Lava Vent", flood = "The Rising Water", ground = "Patch of Fire",
} :: { [string]: string }

return Hazards
