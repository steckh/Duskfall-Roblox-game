--!strict
-- Arsenal
-- A hundred weapons on top of the ones in Shared/Weapons, eight or nine for
-- each family, every one with an aura of its own. Shared/Weapons takes them in
-- when it loads, so the rest of the game only ever asks Weapons.
--
-- What a row may hold besides the usual weapon fields:
--   Trait  one of Weapons.TRAITS, when the family's effect doesn't suit it
--   Shot   how its projectile is drawn, when it isn't the family's
--   Aura   its aura: name, colours, text, numbers, `kind` (what it does, see
--          Weapons.auraOf and Server/WeaponAuras) and `Fx` (how its particles
--          move, see Shared/WeaponAuraFX)
-- In an aura's text {share%} prints a number as a percentage, {count#} as
-- "4th" and {every} as it stands.
--
-- Auras are worth about 5% of the hero's damage on a Common, 8% on an
-- Uncommon, 12% on a Rare, 17% on an Epic and 28% on a Legendary, or as much
-- again in hits not taken. tools/qa/arsenal.lua measures that.
--
-- Every row counts as Extra (see Weapons.Weapon), so the weapons players
-- already own keep their ids and numbers. Legendary rows are relics.
--
-- The Lamplighter's ten lanterns (Shared/Lanterns) and the Hollow's ten claws
-- (Shared/Claws) come in here too.

local Lanterns = require(script.Parent.Lanterns)
local Claws = require(script.Parent.Claws)

local rgb = Color3.fromRGB

local ROWS: { [string]: any } = {
	-- ===== swords =====
	GatewardenSword = {
		Name = "Gatewarden's Sword", Type = "Melee", Family = "Sword", Rarity = "Common",
		Damage = 14, Range = 9, Cooldown = 0.46, Knockback = 30, ConeAngle = 56, Color = rgb(156, 162, 150),
		Description = "Issued to the watch at a gate that no longer stands.",
		Aura = { Name = "Single Watch", kind = "duel", Icon = "sword", Fx = "Mote", Color = rgb(150, 170, 140), Color2 = rgb(226, 234, 206),
			radius = 14, bonus = 0.12, Text = "Hits deal {bonus%} more while only one foe stands within {radius} studs of you." },
	},
	TidewrackCutlass = {
		Name = "Tidewrack Cutlass", Type = "Melee", Family = "Sword", Rarity = "Uncommon", Trait = "Cleave",
		Damage = 15, Range = 9, Cooldown = 0.40, Knockback = 20, ConeAngle = 62, Color = rgb(92, 150, 152),
		Description = "Pulled from a wreck. The salt never came off.",
		Aura = { Name = "Breaker", kind = "wave", Icon = "claw", Fx = "Rain", Color = rgb(60, 150, 170), Color2 = rgb(206, 244, 240),
			count = 6, share = 0.4, radius = 20, Text = "Every {count#} swing sends a wave {radius} studs ahead for {share%} of the blow." },
	},
	CandlewickSaber = {
		Name = "Candlewick Saber", Type = "Melee", Family = "Sword", Rarity = "Uncommon", Trait = "Burn",
		Damage = 12, Range = 10, Cooldown = 0.34, Knockback = 14, ConeAngle = 40, Color = rgb(240, 190, 116),
		Description = "Thin as a taper, with a small flame that won't go out.",
		Aura = { Name = "Dripping Wax", kind = "trail", Icon = "dash", Fx = "Tongue", Color = rgb(244, 166, 74), Color2 = rgb(255, 240, 196),
			share = 0.28, time = 4, radius = 5, Text = "Rolling leaves a burning trail for {time}s: {share%} of your DPS to foes on it." },
	},
	AshlarSword = {
		Name = "Ashlar Sword", Type = "Melee", Family = "Sword", Rarity = "Rare",
		Damage = 26, Range = 10, Cooldown = 0.56, Knockback = 36, ConeAngle = 54, Color = rgb(186, 182, 170),
		Description = "Cut from one block of temple stone and ground to an edge.",
		Aura = { Name = "Laid Stone", kind = "bulwark", Icon = "plate", Fx = "Shard", Color = rgb(190, 178, 146), Color2 = rgb(246, 240, 220),
			count = 10, share = 0.02, time = 6, Text = "Every {count#} swing that lands raises a ward worth {share%} of your max health." },
	},
	WeepingFalchion = {
		Name = "Weeping Falchion", Type = "Melee", Family = "Sword", Rarity = "Rare", Trait = "Bleed",
		Damage = 17, Range = 9, Cooldown = 0.36, Knockback = 16, ConeAngle = 66, Color = rgb(122, 164, 116),
		Description = "Something green beads along the edge. Don't touch it.",
		Aura = { Name = "Green Tears", kind = "venom", Icon = "drop", Fx = "Bead", Color = rgb(96, 180, 84), Color2 = rgb(214, 246, 170),
			count = 4, share = 0.045, time = 4, Text = "Hits add venom, up to {count} deep: each deals {share%} of your DPS a second for {time}s." },
	},
	Nightjar = {
		Name = "Nightjar", Type = "Melee", Family = "Sword", Rarity = "Epic",
		Damage = 22, Range = 10, Cooldown = 0.47, Knockback = 20, ConeAngle = 58, Color = rgb(104, 96, 148),
		Description = "It has a shadow of its own, and the shadow is sharp too.",
		Aura = { Name = "Second Shadow", kind = "ghost", Icon = "ghost", Fx = "Ink", Color = rgb(112, 98, 196), Color2 = rgb(196, 190, 246),
			every = 2.5, count = 2, share = 0.28, radius = 12, Text = "Every {every}s the sword's shadow cuts up to {count} foes near you for {share%} of your DPS." },
	},
	PerjurersEdge = {
		Name = "Perjurer's Edge", Type = "Melee", Family = "Sword", Rarity = "Epic",
		Damage = 16, Range = 11, Cooldown = 0.33, Knockback = 14, ConeAngle = 34, Color = rgb(214, 92, 104),
		Description = "Sworn on a hundred times. Every oath was a lie.",
		Aura = { Name = "Broken Word", kind = "sunder", Icon = "scroll", Fx = "Petal", Color = rgb(210, 60, 84), Color2 = rgb(255, 214, 206),
			count = 6, bonus = 0.045, time = 4, Text = "Each hit makes a foe take {bonus%} more from you, up to {count} times. It wears off after {time}s." },
	},
	Evenfall = {
		Name = "Evenfall", Type = "Melee", Family = "Sword", Rarity = "Legendary",
		Damage = 42, Range = 12, Cooldown = 0.50, Knockback = 30, ConeAngle = 70, Color = rgb(255, 146, 120),
		Description = "The last red hour of the last real day, kept in steel.",
		Aura = { Name = "Falling Dark", kind = "wave", Icon = "claw", Fx = "Mist", Color = rgb(236, 84, 92), Color2 = rgb(255, 206, 150),
			count = 4, share = 0.95, radius = 34, Text = "Every {count#} swing throws a crescent {radius} studs through everything for {share%} of the blow." },
	},
	Morrowsong = {
		Name = "Morrowsong", Type = "Melee", Family = "Sword", Rarity = "Legendary",
		Damage = 25, Range = 10, Cooldown = 0.28, Knockback = 12, ConeAngle = 50, Color = rgb(150, 226, 255),
		Description = "It hums a tune nobody taught it. The tune gets faster.",
		Aura = { Name = "Rising Verse", kind = "tempo", Icon = "wing", Fx = "Chime", Color = rgb(70, 190, 250), Color2 = rgb(236, 250, 255),
			count = 10, bonus = 0.055, time = 2, Text = "Each swing in a row deals {bonus%} more, up to {count} times. Getting hurt or pausing {time}s ends it." },
	},

	-- ===== spears =====
	Bargehook = {
		Name = "Bargehook", Type = "Melee", Family = "Spear", Rarity = "Common", Trait = "Hobble",
		Damage = 19, Range = 14, Cooldown = 0.62, Knockback = 24, ConeAngle = 34, Color = rgb(134, 122, 98),
		Description = "Made for pulling boats in. It pulls other things in too.",
		Aura = { Name = "Haul In", kind = "undertow", Icon = "arrow", Fx = "Bead", Color = rgb(116, 132, 128), Color2 = rgb(214, 220, 204),
			radius = 9, every = 3, share = 0.2, Text = "A critical hit drags foes within {radius} studs to the target for {share%} of your DPS, every {every}s at most." },
	},
	Hayfork = {
		Name = "Hayfork", Type = "Melee", Family = "Spear", Rarity = "Common",
		Damage = 16, Range = 12, Cooldown = 0.52, Knockback = 16, ConeAngle = 46, Color = rgb(196, 170, 100),
		Description = "The farm is gone. The fork held up.",
		Aura = { Name = "Pitch In", kind = "swarm", Icon = "twin", Fx = "Petal", Color = rgb(206, 176, 84), Color2 = rgb(250, 238, 186),
			radius = 10, count = 4, bonus = 0.025, Text = "Hits deal {bonus%} more for each foe within {radius} studs of you, up to {count}." },
	},
	VigilSpear = {
		Name = "Vigil Spear", Type = "Melee", Family = "Spear", Rarity = "Uncommon",
		Damage = 26, Range = 14, Cooldown = 0.62, Knockback = 22, ConeAngle = 30, Color = rgb(148, 164, 196),
		Description = "Carried by those who stood still all night.",
		Aura = { Name = "Held Breath", kind = "focus", Icon = "target", Fx = "Halo", Color = rgb(120, 146, 206), Color2 = rgb(226, 234, 252),
			every = 1.5, share = 0.35, Text = "Stand your ground for {every}s and the next thrust gains {share%} of your DPS." },
	},
	Heronbeak = {
		Name = "Heronbeak", Type = "Melee", Family = "Spear", Rarity = "Rare",
		Damage = 20, Range = 14, Cooldown = 0.44, Knockback = 12, ConeAngle = 26, Color = rgb(140, 176, 190),
		Description = "Long, patient and very quick once.",
		Aura = { Name = "First Strike", kind = "opener", Icon = "eye", Fx = "Needle", Color = rgb(104, 176, 196), Color2 = rgb(240, 250, 232),
			share = 0.5, Text = "The first hit on a foe at full health lands for {share%} of your DPS on top." },
	},
	SaltmarshTrident = {
		Name = "Saltmarsh Trident", Type = "Melee", Family = "Spear", Rarity = "Rare", Trait = "Hobble",
		Damage = 30, Range = 13, Cooldown = 0.60, Knockback = 26, ConeAngle = 48, Color = rgb(108, 150, 128),
		Description = "The marsh took its owner and gave this back.",
		Aura = { Name = "Sucking Mud", kind = "patch", Icon = "spikes", Fx = "Bubble", Color = rgb(88, 134, 96), Color2 = rgb(206, 226, 170),
			radius = 9, time = 5, share = 0.2, slow = 0.35, Text = "Foes you kill leave mud for {time}s: {slow%} slower, and {share%} of your DPS a second to those in it." },
	},
	Pyrelance = {
		Name = "Pyrelance", Type = "Melee", Family = "Spear", Rarity = "Epic", Trait = "Burn",
		Damage = 27, Range = 14, Cooldown = 0.50, Knockback = 20, ConeAngle = 32, Color = rgb(255, 112, 52),
		Description = "They lit the funeral fires with it, one after another.",
		Aura = { Name = "Funeral Road", kind = "trail", Icon = "dash", Fx = "Cinders", Color = rgb(240, 82, 34), Color2 = rgb(255, 200, 96),
			share = 0.19, time = 5, radius = 6, Text = "Your roll sets the ground alight for {time}s: {share%} of your DPS a second to foes standing in it." },
	},
	Thistlecrown = {
		Name = "Thistlecrown", Type = "Melee", Family = "Spear", Rarity = "Epic", Trait = "Bleed",
		Damage = 21, Range = 13, Cooldown = 0.40, Knockback = 18, ConeAngle = 50, Color = rgb(184, 110, 196),
		Description = "A crown of barbs around a point nobody has seen blunt.",
		Aura = { Name = "Barbed Crown", kind = "thorns", Icon = "thorns", Fx = "Needle", Color = rgb(176, 84, 190), Color2 = rgb(218, 246, 196),
			radius = 12, share = 0.3, every = 1, Text = "When you are hurt, barbs strike every foe within {radius} studs for {share%} of your DPS." },
	},
	Farewell = {
		Name = "Farewell", Type = "Melee", Family = "Spear", Rarity = "Legendary",
		Damage = 42, Range = 16, Cooldown = 0.50, Knockback = 18, ConeAngle = 28, Color = rgb(255, 244, 214),
		Description = "It always finds the one trying to leave.",
		Aura = { Name = "Parting Light", kind = "lance", Icon = "arrow", Fx = "Flare", Color = rgb(255, 226, 150), Color2 = rgb(255, 255, 250),
			every = 2, share = 0.62, radius = 45, Text = "Every {every}s a beam strikes the farthest foe within {radius} studs for {share%} of your DPS." },
	},

	-- ===== maces =====
	FencepostClub = {
		Name = "Fencepost Club", Type = "Melee", Family = "Mace", Rarity = "Common",
		Damage = 26, Range = 8, Cooldown = 0.84, Knockback = 46, ConeAngle = 60, Color = rgb(138, 116, 92),
		Description = "Still has the nails in it.",
		Aura = { Name = "Bent Nails", kind = "thorns", Icon = "thorns", Fx = "Grit", Color = rgb(150, 124, 100), Color2 = rgb(220, 210, 196),
			radius = 8, share = 0.11, every = 1.5, Text = "Foes within {radius} studs take {share%} of your DPS when something hurts you." },
	},
	MillstoneMaul = {
		Name = "Millstone Maul", Type = "Melee", Family = "Mace", Rarity = "Uncommon",
		Damage = 48, Range = 9, Cooldown = 1.20, Knockback = 70, ConeAngle = 66, Color = rgb(172, 164, 148),
		Description = "Half a millstone on a pole. It still grinds.",
		Aura = { Name = "Coarse Grind", kind = "corpse", Icon = "burst", Fx = "Dust", Color = rgb(176, 160, 128), Color2 = rgb(244, 236, 214),
			radius = 9, share = 0.26, Text = "Foes you kill burst into grit, hitting others within {radius} studs for {share%} of your DPS." },
	},
	BeadlesMace = {
		Name = "Beadle's Mace", Type = "Melee", Family = "Mace", Rarity = "Uncommon",
		Damage = 28, Range = 9, Cooldown = 0.72, Knockback = 40, ConeAngle = 58, Color = rgb(196, 160, 90),
		Description = "Once used to keep people awake during sermons.",
		Aura = { Name = "Call to Order", kind = "bell", Icon = "ward", Fx = "Ripple", Color = rgb(200, 160, 74), Color2 = rgb(252, 236, 186),
			count = 3, radius = 14, share = 0.6, time = 0.5, Text = "Every {count#} kill rings out: {share%} of your DPS within {radius} studs, and foes stagger." },
	},
	Cairnbreaker = {
		Name = "Cairnbreaker", Type = "Melee", Family = "Mace", Rarity = "Rare",
		Damage = 44, Range = 9, Cooldown = 0.90, Knockback = 58, ConeAngle = 62, Color = rgb(126, 134, 142),
		Description = "Graves were piled high to keep things in. This opened them.",
		Aura = { Name = "Cracked Open", kind = "sunder", Icon = "hammer", Fx = "Grit", Color = rgb(118, 132, 150), Color2 = rgb(230, 224, 206),
			count = 3, bonus = 0.075, time = 5, Text = "Blows crack a foe's guard: {bonus%} more damage from you each time, up to {count} cracks, for {time}s." },
	},
	FrostheadMaul = {
		Name = "Frosthead Maul", Type = "Melee", Family = "Mace", Rarity = "Rare", Trait = "Chill",
		Damage = 60, Range = 10, Cooldown = 1.22, Knockback = 72, ConeAngle = 68, Color = rgb(156, 204, 226),
		Description = "The head is a lump of ice that has never melted.",
		Aura = { Name = "Black Ice", kind = "rime", Icon = "gem", Fx = "Shard", Color = rgb(96, 170, 214), Color2 = rgb(226, 246, 255),
			radius = 9, slow = 0.25, bonus = 0.13, Text = "Foes within {radius} studs move {slow%} slower, and you hit slowed foes for {bonus%} more." },
	},
	SanctuaryMaul = {
		Name = "Sanctuary Maul", Type = "Melee", Family = "Mace", Rarity = "Epic",
		Damage = 46, Range = 10, Cooldown = 0.84, Knockback = 54, ConeAngle = 64, Color = rgb(236, 214, 150),
		Description = "It hung over a door that nothing evil ever crossed.",
		Aura = { Name = "Shut Door", kind = "aegis", Icon = "tower", Fx = "Halo", Color = rgb(236, 206, 116), Color2 = rgb(250, 250, 240),
			every = 9, share = 0.5, Text = "Every {every}s the door shuts: {share%} of the next hit you take comes back as health." },
	},
	Groundswell = {
		Name = "Groundswell", Type = "Melee", Family = "Mace", Rarity = "Epic",
		Damage = 68, Range = 10, Cooldown = 1.20, Knockback = 84, ConeAngle = 74, Color = rgb(150, 118, 84),
		Description = "Swing it slowly. The ground needs time to catch up.",
		Aura = { Name = "Rolling Earth", kind = "quake", Icon = "fist", Fx = "Dust", Color = rgb(170, 112, 62), Color2 = rgb(236, 208, 160),
			radius = 10, every = 5, share = 0.5, time = 0.6, Text = "Once every {every}s a hit rolls the earth: {share%} of your DPS within {radius} studs and a stagger." },
	},
	NinthBell = {
		Name = "The Ninth Bell", Type = "Melee", Family = "Mace", Rarity = "Legendary",
		Damage = 84, Range = 11, Cooldown = 1.00, Knockback = 80, ConeAngle = 72, Color = rgb(255, 210, 110),
		Description = "Eight bells hung in the tower. This is the one they buried.",
		Aura = { Name = "Ninth Toll", kind = "bell", Icon = "ward", Fx = "Chime", Color = rgb(255, 190, 70), Color2 = rgb(255, 250, 214),
			count = 3, radius = 22, share = 1.3, time = 0.9, Text = "Every third kill tolls the bell: {share%} of your DPS to all within {radius} studs, and they stagger." },
	},

	-- ===== tomes =====
	FarmersAlmanac = {
		Name = "Farmer's Almanac", Type = "Ranged", Family = "Tome", Rarity = "Common", Trait = "Chain",
		Damage = 8, Range = 52, Cooldown = 0.50, Knockback = 10, ProjectileSpeed = 95, Pierce = 0, Color = rgb(170, 160, 116),
		Description = "Predicts the weather. It was right about the dark.",
		Aura = { Name = "Chance of Storms", kind = "zap", Icon = "bolt", Fx = "Rain", Color = rgb(136, 154, 176), Color2 = rgb(236, 240, 214),
			radius = 24, every = 5, share = 0.24, Text = "Every {every}s a small bolt hits the nearest foe within {radius} studs for {share%} of your DPS." },
	},
	LedgerOfDebts = {
		Name = "Ledger of Debts", Type = "Ranged", Family = "Tome", Rarity = "Uncommon",
		Damage = 17, Range = 60, Cooldown = 0.60, Knockback = 14, ProjectileSpeed = 100, Pierce = 1, Color = rgb(120, 92, 70),
		Description = "Every name in it owes something. Most have paid.",
		Aura = { Name = "Name in Red", kind = "mark", Icon = "scroll", Fx = "Ink", Color = rgb(196, 78, 70), Color2 = rgb(238, 214, 180),
			bonus = 0.1, radius = 20, time = 6, Text = "The first foe you hit is written down and takes {bonus%} more from you. When it dies the next name goes in." },
	},
	NettleHerbal = {
		Name = "Nettle Herbal", Type = "Ranged", Family = "Tome", Rarity = "Uncommon", Trait = "Hobble",
		Damage = 9, Range = 56, Cooldown = 0.40, Knockback = 8, ProjectileSpeed = 90, Pierce = 0, Color = rgb(112, 160, 84),
		Description = "The pressed leaves inside still sting.",
		Aura = { Name = "Nettle Rash", kind = "venom", Icon = "flask", Fx = "Petal", Color = rgb(124, 184, 62), Color2 = rgb(236, 250, 200),
			count = 3, share = 0.035, time = 3, Text = "Hits leave a rash, up to {count} deep: {share%} of your DPS a second from each, for {time}s." },
	},
	ToothedBestiary = {
		Name = "Toothed Bestiary", Type = "Ranged", Family = "Tome", Rarity = "Rare", Trait = "Bleed",
		Damage = 20, Range = 62, Cooldown = 0.54, Knockback = 14, ProjectileSpeed = 95, Pierce = 1, Color = rgb(158, 92, 72),
		Description = "The pictures bite. Feed it before reading.",
		Aura = { Name = "Loose Page", kind = "ghost", Icon = "fang", Fx = "Petal", Color = rgb(178, 82, 58), Color2 = rgb(244, 226, 190),
			every = 3, count = 1, share = 0.4, radius = 22, Text = "Every {every}s a beast leaves its page and bites a foe within {radius} studs for {share%} of your DPS." },
	},
	RainwaterHymnal = {
		Name = "Rainwater Hymnal", Type = "Ranged", Family = "Tome", Rarity = "Rare", Trait = "Chill",
		Damage = 14, Range = 68, Cooldown = 0.38, Knockback = 10, ProjectileSpeed = 110, Pierce = 0, Color = rgb(110, 158, 206),
		Description = "The ink ran long ago. The songs are still in there.",
		Aura = { Name = "Soft Rain", kind = "mana", Icon = "chalice", Fx = "Rain", Color = rgb(84, 144, 224), Color2 = rgb(214, 236, 255),
			mana = 1, Text = "Each shot that lands gives back {mana} mana." },
	},
	SunkenAtlas = {
		Name = "Atlas of Sunken Stars", Type = "Ranged", Family = "Tome", Rarity = "Epic", Trait = "Chain",
		Damage = 24, Range = 76, Cooldown = 0.52, Knockback = 14, ProjectileSpeed = 90, Pierce = 1, Color = rgb(74, 96, 186),
		Description = "Maps of a sky that fell into the sea.",
		Aura = { Name = "Drowned Sky", kind = "comet", Icon = "star", Fx = "Bubble", Color = rgb(82, 110, 226), Color2 = rgb(186, 236, 246),
			every = 3, share = 0.5, radius = 40, Text = "Every {every}s a star drops on a foe within {radius} studs for {share%} of your DPS, and on any beside it." },
	},
	Necrology = {
		Name = "Necrology", Type = "Ranged", Family = "Tome", Rarity = "Epic", Trait = "Hobble",
		Damage = 29, Range = 70, Cooldown = 0.64, Knockback = 18, ProjectileSpeed = 85, Pierce = 2, Color = rgb(126, 196, 150),
		Description = "A list of the dead, in order. Yours is the last blank line.",
		Aura = { Name = "Struck From the List", kind = "siphon", Icon = "skull", Fx = "Mist", Color = rgb(70, 178, 120), Color2 = rgb(226, 244, 210),
			share = 0.016, Text = "Each name you cross out heals you for {share%} of your max health." },
	},
	UnwrittenHour = {
		Name = "The Unwritten Hour", Type = "Ranged", Family = "Tome", Rarity = "Legendary",
		Damage = 36, Range = 78, Cooldown = 0.48, Knockback = 16, ProjectileSpeed = 100, Pierce = 1, Color = rgb(190, 160, 255),
		Description = "One hour was torn out of the world. It's in here.",
		Aura = { Name = "Borrowed Hour", kind = "clock", Icon = "hourglass", Fx = "Halo", Color = rgb(146, 110, 250), Color2 = rgb(255, 236, 190),
			time = 2.5, Text = "Kills take {time}s off every ability you are waiting for." },
	},

	-- ===== wands =====
	ChalkWand = {
		Name = "Chalk Wand", Type = "Ranged", Family = "Wand", Rarity = "Common",
		Damage = 7, Range = 58, Cooldown = 0.40, Knockback = 8, ProjectileSpeed = 130, Pierce = 0, Color = rgb(222, 222, 214),
		Description = "For teaching. The lessons got harder.",
		Aura = { Name = "Scuffed Line", kind = "ricochet", Icon = "arrows", Fx = "Dust", Color = rgb(188, 190, 196), Color2 = rgb(252, 252, 246),
			count = 6, share = 0.4, radius = 18, Text = "Every {count#} hit bounces to another foe within {radius} studs for {share%} of it." },
	},
	TuningFork = {
		Name = "Tuning Fork", Type = "Ranged", Family = "Wand", Rarity = "Uncommon",
		Damage = 7, Range = 60, Cooldown = 0.30, Knockback = 7, ProjectileSpeed = 140, Pierce = 0, Color = rgb(180, 196, 206),
		Description = "Strike it once and wait for the answer.",
		Aura = { Name = "Same Note", kind = "echo", Icon = "twin", Fx = "Ripple", Color = rgb(96, 190, 190), Color2 = rgb(240, 250, 250),
			count = 5, share = 0.5, Text = "Every {count#} hit sounds again for {share%} of it." },
	},
	CandlestubWand = {
		Name = "Candlestub", Type = "Ranged", Family = "Wand", Rarity = "Uncommon", Trait = "Burn",
		Damage = 10, Range = 54, Cooldown = 0.42, Knockback = 9, ProjectileSpeed = 120, Pierce = 0, Color = rgb(250, 214, 140),
		Description = "A finger of wax with a great deal of fire left in it.",
		Aura = { Name = "Guttering Flame", kind = "scorch", Icon = "flask", Fx = "Tongue", Color = rgb(255, 176, 110), Color2 = rgb(255, 250, 220),
			radius = 7, share = 0.11, Text = "A low flame burns under your target: {share%} of your DPS a second within {radius} studs." },
	},
	FishboneWand = {
		Name = "Fishbone Wand", Type = "Ranged", Family = "Wand", Rarity = "Rare", Trait = "Bleed",
		Damage = 12, Range = 64, Cooldown = 0.32, Knockback = 8, ProjectileSpeed = 135, Pierce = 0, Color = rgb(206, 214, 196),
		Description = "The spine of something from very deep water.",
		Aura = { Name = "Deep Current", kind = "arc", Icon = "bolt", Fx = "Bead", Color = rgb(52, 178, 172), Color2 = rgb(238, 246, 214),
			every = 3, share = 0.28, radius = 14, Text = "Every {every}s a current jumps between two foes within {radius} studs of each other: {share%} of your DPS to both." },
	},
	MagpieWand = {
		Name = "Magpie Wand", Type = "Ranged", Family = "Wand", Rarity = "Rare",
		Damage = 14, Range = 66, Cooldown = 0.38, Knockback = 9, ProjectileSpeed = 145, Pierce = 0, Color = rgb(92, 110, 150),
		Description = "It likes shiny things, and it takes them.",
		Aura = { Name = "Light Fingers", kind = "fortune", Icon = "coin", Fx = "Feather", Color = rgb(88, 114, 186), Color2 = rgb(250, 232, 160),
			gold = 2, time = 3, bonus = 0.18, Text = "Kills turn up {gold} gold, and for {time}s after your hits deal {bonus%} more." },
	},
	SerpentsTongue = {
		Name = "Serpent's Tongue", Type = "Ranged", Family = "Wand", Rarity = "Epic", Trait = "Hobble",
		Damage = 13, Range = 66, Cooldown = 0.28, Knockback = 8, ProjectileSpeed = 130, Pierce = 0, Color = rgb(150, 206, 60),
		Description = "Forked, green and still tasting the air.",
		Aura = { Name = "Slow Poison", kind = "venom", Icon = "fang", Fx = "Bubble", Color = rgb(140, 200, 30), Color2 = rgb(250, 240, 130),
			count = 8, share = 0.044, time = 5, Text = "Hits build poison, up to {count} doses: {share%} of your DPS a second from each, for {time}s." },
	},
	Mirrorquill = {
		Name = "Mirrorquill", Type = "Ranged", Family = "Wand", Rarity = "Epic",
		Damage = 19, Range = 72, Cooldown = 0.42, Knockback = 10, ProjectileSpeed = 150, Pierce = 1, Color = rgb(206, 216, 244),
		Description = "Whatever it writes, it writes twice.",
		Aura = { Name = "Backward Hand", kind = "ricochet", Icon = "arrows", Fx = "Shard", Color = rgb(160, 176, 232), Color2 = rgb(255, 240, 252),
			count = 3, share = 0.7, radius = 26, Text = "Every third hit is written twice: its double flies to another foe within {radius} studs for {share%} of it." },
	},
	Wellspring = {
		Name = "Wellspring", Type = "Ranged", Family = "Wand", Rarity = "Legendary", Trait = "Chill",
		Damage = 22, Range = 72, Cooldown = 0.30, Knockback = 10, ProjectileSpeed = 120, Pierce = 1, Color = rgb(90, 220, 240),
		Description = "A river starts somewhere inside it.",
		Aura = { Name = "Endless Spring", kind = "mana", Icon = "chalice", Fx = "Bubble", Color = rgb(30, 206, 236), Color2 = rgb(216, 255, 246),
			mana = 2, Text = "Each shot that lands pours {mana} mana back into you." },
	},

	-- ===== staves =====
	DroversCrook = {
		Name = "Drover's Crook", Type = "AoE", Family = "Staff", Rarity = "Common", Trait = "Hobble",
		Damage = 17, Range = 14, Cooldown = 0.92, Knockback = 26, Color = rgb(150, 132, 100),
		Description = "Walked a thousand miles behind cattle.",
		Aura = { Name = "Long Road", kind = "gale", Icon = "boot", Fx = "Dust", Color = rgb(168, 148, 108), Color2 = rgb(214, 236, 200),
			bonus = 0.08, Text = "Hits deal {bonus%} more while you keep walking." },
	},
	ReedwaterStaff = {
		Name = "Reedwater Staff", Type = "AoE", Family = "Staff", Rarity = "Uncommon", Trait = "Hobble",
		Damage = 25, Range = 15, Cooldown = 1.04, Knockback = 28, Color = rgb(126, 166, 122),
		Description = "Bound reeds, always a little wet at the bottom.",
		Aura = { Name = "Still Pond", kind = "patch", Icon = "drop", Fx = "Ripple", Color = rgb(82, 154, 132), Color2 = rgb(214, 246, 226),
			radius = 8, time = 4, share = 0.18, slow = 0.2, Text = "Kills leave a pool for {time}s: {share%} of your DPS a second to foes in it, and they wade {slow%} slower." },
	},
	LamplightersPole = {
		Name = "Lamplighter's Pole", Type = "Ranged", Family = "Staff", Rarity = "Uncommon", Trait = "Burn",
		Damage = 22, Range = 75, Cooldown = 0.72, Knockback = 18, ProjectileSpeed = 80, Pierce = 0, Color = rgb(255, 208, 130),
		Description = "The streets are gone but the round still has to be done.",
		Aura = { Name = "Lit Street", kind = "trail", Icon = "dash", Fx = "Mote", Color = rgb(222, 190, 70), Color2 = rgb(236, 255, 196),
			share = 0.3, time = 5, radius = 6, Text = "Rolling lights the way behind you for {time}s: foes on it burn for {share%} of your DPS a second." },
	},
	AntlerStaff = {
		Name = "Antler Staff", Type = "AoE", Family = "Staff", Rarity = "Rare", Trait = "Stagger",
		Damage = 30, Range = 16, Cooldown = 1.02, Knockback = 36, Color = rgb(196, 164, 122),
		Description = "The herd still answers to it.",
		Aura = { Name = "Herd Blood", kind = "swarm", Icon = "claw", Fx = "Mote", Color = rgb(172, 104, 54), Color2 = rgb(246, 224, 184),
			radius = 14, count = 5, bonus = 0.05, Text = "The more the better: {bonus%} more damage for each foe within {radius} studs, up to {count}." },
	},
	TidecallersMast = {
		Name = "Tidecaller's Mast", Type = "Ranged", Family = "Staff", Rarity = "Rare",
		Damage = 38, Range = 82, Cooldown = 0.88, Knockback = 30, ProjectileSpeed = 72, Pierce = 1, Color = rgb(70, 130, 170),
		Description = "Cut from the one ship that came home empty.",
		Aura = { Name = "Ebb and Flood", kind = "rift", Icon = "orb", Fx = "Orbit", Color = rgb(50, 126, 186), Color2 = rgb(190, 240, 238),
			radius = 11, every = 4.5, share = 0.3, Text = "Every {every}s your next hit draws the tide: foes within {radius} studs are pulled in for {share%} of your DPS." },
	},
	CenserStaff = {
		Name = "Censer Staff", Type = "AoE", Family = "Staff", Rarity = "Epic", Trait = "Burn",
		Damage = 43, Range = 17, Cooldown = 1.18, Knockback = 28, Color = rgb(216, 130, 96),
		Description = "The incense hides a smell. You know which one.",
		Aura = { Name = "Burnt Offering", kind = "corpse", Icon = "bomb", Fx = "Mist", Color = rgb(206, 104, 70), Color2 = rgb(240, 224, 214),
			radius = 11, share = 0.55, Text = "Those you kill go up in smoke and fire, burning others within {radius} studs for {share%} of your DPS." },
	},
	HoarfrostSpire = {
		Name = "Hoarfrost Spire", Type = "AoE", Family = "Staff", Rarity = "Epic", Trait = "Chill",
		Damage = 48, Range = 19, Cooldown = 1.30, Knockback = 32, Color = rgb(196, 232, 250),
		Description = "Snapped off the roof of a frozen chapel.",
		Aura = { Name = "White Hush", kind = "rime", Icon = "gem", Fx = "Needle", Color = rgb(164, 214, 246), Color2 = rgb(255, 255, 255),
			radius = 13, slow = 0.35, bonus = 0.18, Text = "The cold slows foes within {radius} studs by {slow%}. Slowed foes take {bonus%} more from you." },
	},
	Worldroot = {
		Name = "Worldroot", Type = "AoE", Family = "Staff", Rarity = "Legendary", Trait = "Hobble",
		Damage = 76, Range = 21, Cooldown = 1.25, Knockback = 40, Color = rgb(110, 214, 110),
		Description = "A living root. It remembers the first forest.",
		Aura = { Name = "Old Growth", kind = "patch", Icon = "spikes", Fx = "Petal", Color = rgb(50, 184, 76), Color2 = rgb(240, 255, 190),
			radius = 12, time = 6, share = 0.36, slow = 0.4, Text = "Roots break the ground where foes die, for {time}s: {share%} of your DPS a second, and {slow%} slower." },
	},
	OrreryStaff = {
		Name = "Orrery Staff", Type = "Ranged", Family = "Staff", Rarity = "Legendary", Trait = "Chain",
		Damage = 40, Range = 95, Cooldown = 0.54, Knockback = 22, ProjectileSpeed = 95, Pierce = 1, Color = rgb(255, 208, 150),
		Description = "The little planets on top still turn. One is missing.",
		Aura = { Name = "Missing Planet", kind = "comet", Icon = "orb", Fx = "Orbit", Color = rgb(246, 150, 60), Color2 = rgb(200, 214, 255),
			every = 2, share = 0.56, radius = 50, Text = "Every {every}s a small world falls on a foe within {radius} studs: {share%} of your DPS to it and all beside it." },
	},

	-- ===== bows =====
	PoachersBow = {
		Name = "Poacher's Bow", Type = "Ranged", Family = "Bow", Rarity = "Common",
		Damage = 20, Range = 85, Cooldown = 0.76, Knockback = 14, ProjectileSpeed = 125, Pierce = 0, Color = rgb(118, 108, 78),
		Description = "Quiet, plain and not strictly legal.",
		Aura = { Name = "Unseen", kind = "opener", Icon = "eye", Fx = "Mote", Color = rgb(116, 126, 88), Color2 = rgb(222, 226, 188),
			share = 0.2, Text = "Foes at full health never see it coming: that hit lands for {share%} of your DPS on top." },
	},
	Reedsinger = {
		Name = "Reedsinger", Type = "Ranged", Family = "Bow", Rarity = "Uncommon",
		Damage = 17, Range = 84, Cooldown = 0.54, Knockback = 13, ProjectileSpeed = 130, Pierce = 1, Color = rgb(170, 200, 140),
		Description = "Holes along the limbs whistle when you run.",
		Aura = { Name = "Running Tune", kind = "gale", Icon = "wing", Fx = "Feather", Color = rgb(150, 200, 110), Color2 = rgb(244, 252, 220),
			bonus = 0.12, Text = "While you run the bow sings, and its arrows deal {bonus%} more." },
	},
	KiteBow = {
		Name = "Kite Bow", Type = "Ranged", Family = "Bow", Rarity = "Uncommon",
		Damage = 13, Range = 78, Cooldown = 0.42, Knockback = 10, ProjectileSpeed = 120, Pierce = 0, Color = rgb(206, 120, 90),
		Description = "Paper and split cane. Light enough to forget.",
		Aura = { Name = "Clear Sky", kind = "duel", Icon = "target", Fx = "Feather", Color = rgb(222, 112, 78), Color2 = rgb(206, 236, 255),
			radius = 30, bonus = 0.16, Text = "With no more than one foe within {radius} studs, your arrows deal {bonus%} more." },
	},
	Widowstring = {
		Name = "Widowstring", Type = "Ranged", Family = "Bow", Rarity = "Rare", Trait = "Bleed",
		Damage = 28, Range = 95, Cooldown = 0.72, Knockback = 18, ProjectileSpeed = 140, Pierce = 1, Color = rgb(150, 84, 120),
		Description = "Strung with a braid cut off at a funeral.",
		Aura = { Name = "Black Veil", kind = "mark", Icon = "target", Fx = "Ink", Color = rgb(178, 82, 142), Color2 = rgb(238, 206, 226),
			bonus = 0.16, radius = 30, time = 8, Text = "A veil falls on the first foe you hit: {bonus%} more damage from you. On its death the veil finds another." },
	},
	Hailcaller = {
		Name = "Hailcaller", Type = "Ranged", Family = "Bow", Rarity = "Rare", Trait = "Chill",
		Damage = 21, Range = 88, Cooldown = 0.55, Knockback = 15, ProjectileSpeed = 125, Pierce = 1, Color = rgb(164, 192, 216),
		Description = "Shoot up. Wait. Stand somewhere else.",
		Aura = { Name = "Hard Weather", kind = "comet", Icon = "gem", Fx = "Grit", Color = rgb(130, 166, 206), Color2 = rgb(238, 246, 255),
			every = 4, share = 0.42, radius = 45, Text = "Every {every}s a hailstone lands on a foe within {radius} studs: {share%} of your DPS, splashing its neighbours." },
	},
	DrownedHarp = {
		Name = "Drowned Harp", Type = "Ranged", Family = "Bow", Rarity = "Epic", Trait = "Chain",
		Damage = 20, Range = 90, Cooldown = 0.42, Knockback = 14, ProjectileSpeed = 125, Pierce = 1, Color = rgb(80, 190, 180),
		Description = "Someone restrung a harp to kill with. It kept its voice.",
		Aura = { Name = "Two Strings", kind = "arc", Icon = "bolt", Fx = "Chime", Color = rgb(36, 200, 176), Color2 = rgb(226, 255, 236),
			every = 2.5, share = 0.4, radius = 18, Text = "Every {every}s a chord is struck between two foes {radius} studs apart or less: {share%} of your DPS each." },
	},
	Marrowbow = {
		Name = "Marrowbow", Type = "Ranged", Family = "Bow", Rarity = "Epic", Trait = "Bleed",
		Damage = 37, Range = 100, Cooldown = 0.80, Knockback = 24, ProjectileSpeed = 150, Pierce = 2, Color = rgb(232, 216, 190),
		Description = "Two ribs and a tendon. It smells blood before you do.",
		Aura = { Name = "Smell of Blood", kind = "wounded", Icon = "drop", Fx = "Bead", Color = rgb(214, 64, 60), Color2 = rgb(250, 232, 206),
			below = 0.4, bonus = 0.42, Text = "Arrows into foes under {below%} health deal {bonus%} more." },
	},
	LongGoodnight = {
		Name = "The Long Goodnight", Type = "Ranged", Family = "Bow", Rarity = "Legendary",
		Damage = 52, Range = 115, Cooldown = 0.70, Knockback = 26, ProjectileSpeed = 165, Pierce = 3, Color = rgb(120, 130, 255),
		Description = "Draw. Breathe out. Let the dark do the rest.",
		Aura = { Name = "Deep Sleep", kind = "focus", Icon = "target", Fx = "Orbit", Color = rgb(84, 92, 246), Color2 = rgb(226, 214, 255),
			every = 1, share = 1, Text = "Stand still for {every}s and your next arrow lands for {share%} of your DPS on top." },
	},

	-- ===== crossbows =====
	TrappersCrossbow = {
		Name = "Trapper's Crossbow", Type = "Ranged", Family = "Crossbow", Rarity = "Common", Trait = "Hobble",
		Damage = 28, Range = 74, Cooldown = 1.10, Knockback = 20, ProjectileSpeed = 150, Pierce = 1, Color = rgb(140, 112, 84),
		Description = "For finishing what the trap started.",
		Aura = { Name = "Limping Prey", kind = "wounded", Icon = "claw", Fx = "Bead", Color = rgb(170, 94, 72), Color2 = rgb(230, 206, 178),
			below = 0.35, bonus = 0.15, Text = "Prey under {below%} health takes {bonus%} more from each bolt." },
	},
	CoopersRepeater = {
		Name = "Cooper's Repeater", Type = "Ranged", Family = "Crossbow", Rarity = "Common", Shot = "bolt",
		Damage = 12, Range = 64, Cooldown = 0.55, Knockback = 10, ProjectileSpeed = 140, Pierce = 0, Color = rgb(166, 130, 86),
		Description = "Barrel staves, hoop iron and a lot of patience.",
		Aura = { Name = "Good Rhythm", kind = "tempo", Icon = "cog", Fx = "Grit", Color = rgb(180, 138, 82), Color2 = rgb(238, 220, 180),
			count = 5, bonus = 0.02, time = 2, Text = "Bolts in quick succession deal {bonus%} more each, up to {count} times, until you are hurt or stop." },
	},
	Ratcatcher = {
		Name = "Ratcatcher", Type = "Ranged", Family = "Crossbow", Rarity = "Uncommon",
		Damage = 25, Range = 78, Cooldown = 0.74, Knockback = 18, ProjectileSpeed = 150, Pierce = 1, Color = rgb(130, 126, 116),
		Description = "The town paid by the tail.",
		Aura = { Name = "Paid by the Tail", kind = "fortune", Icon = "coin", Fx = "Dust", Color = rgb(186, 162, 60), Color2 = rgb(226, 224, 214),
			gold = 1, time = 4, bonus = 0.11, Text = "Each kill pays {gold} gold and sharpens your aim: {bonus%} more damage for {time}s." },
	},
	Gatecrasher = {
		Name = "Gatecrasher", Type = "Ranged", Family = "Crossbow", Rarity = "Rare",
		Damage = 48, Range = 98, Cooldown = 1.20, Knockback = 44, ProjectileSpeed = 165, Pierce = 2, Color = rgb(150, 100, 74),
		Description = "The bolt is a door hinge. It used to be on a door.",
		Aura = { Name = "Knock First", kind = "opener", Icon = "fist", Fx = "Cinders", Color = rgb(196, 98, 52), Color2 = rgb(252, 222, 180),
			share = 0.55, Text = "Unhurt foes take the full weight of it: {share%} of your DPS on top of that first bolt." },
	},
	SpindleRepeater = {
		Name = "Spindle Repeater", Type = "Ranged", Family = "Crossbow", Rarity = "Rare", Shot = "bolt",
		Damage = 11, Range = 76, Cooldown = 0.35, Knockback = 9, ProjectileSpeed = 155, Pierce = 0, Color = rgb(196, 176, 210),
		Description = "Wound like a spinning wheel, and it never stops turning.",
		Aura = { Name = "Spun Thread", kind = "tempo", Icon = "cog", Fx = "Orbit", Color = rgb(176, 142, 206), Color2 = rgb(250, 240, 226),
			count = 12, bonus = 0.03, time = 1.5, Text = "The wheel spins up: {bonus%} more damage a bolt, up to {count} bolts. A wound or a {time}s rest stops it." },
	},
	HangmansLatch = {
		Name = "Hangman's Latch", Type = "Ranged", Family = "Crossbow", Rarity = "Epic",
		Damage = 45, Range = 104, Cooldown = 0.92, Knockback = 30, ProjectileSpeed = 165, Pierce = 1, Color = rgb(170, 138, 104),
		Description = "The trigger is the lever from a trapdoor.",
		Aura = { Name = "Next in Line", kind = "mark", Icon = "skull", Fx = "Vortex", Color = rgb(156, 116, 70), Color2 = rgb(240, 236, 200),
			bonus = 0.23, radius = 40, time = 10, Text = "One foe wears the noose and takes {bonus%} more from you. When it drops, the noose passes on." },
	},
	Winterbolt = {
		Name = "Winterbolt", Type = "Ranged", Family = "Crossbow", Rarity = "Epic", Trait = "Chill",
		Damage = 32, Range = 110, Cooldown = 0.72, Knockback = 22, ProjectileSpeed = 180, Pierce = 3, Color = rgb(130, 206, 246),
		Description = "The bolts are icicles. The quiver never runs dry.",
		Aura = { Name = "Far Cold", kind = "lance", Icon = "arrow", Fx = "Shard", Color = rgb(60, 150, 255), Color2 = rgb(214, 232, 255),
			every = 3, share = 0.55, radius = 55, Text = "Every {every}s ice reaches for the farthest foe within {radius} studs: {share%} of your DPS." },
	},
	Blackgate = {
		Name = "Blackgate", Type = "Ranged", Family = "Crossbow", Rarity = "Legendary",
		Damage = 64, Range = 115, Cooldown = 0.82, Knockback = 38, ProjectileSpeed = 165, Pierce = 3, Color = rgb(176, 52, 72),
		Description = "The gate held for nine years. This is what broke it.",
		Aura = { Name = "Siege", kind = "sunder", Icon = "tower", Fx = "Cinders", Color = rgb(226, 52, 70), Color2 = rgb(255, 190, 130),
			count = 5, bonus = 0.1, time = 5, Text = "Every bolt weakens the wall: {bonus%} more damage from you a hit, up to {count} times. Leave off for {time}s and it mends." },
	},

	-- ===== daggers =====
	TannersKnife = {
		Name = "Tanner's Knife", Type = "Melee", Family = "Dagger", Rarity = "Common",
		Damage = 5, Range = 7, Cooldown = 0.30, Knockback = 8, ConeAngle = 44, Color = rgb(160, 130, 104),
		Description = "Good at getting between the hide and the rest.",
		Aura = { Name = "Slip Under", kind = "roll", Icon = "dash", Fx = "Petal", Color = rgb(168, 126, 94), Color2 = rgb(240, 222, 204),
			time = 1.5, bonus = 0.14, Text = "For {time}s after a roll your hits deal {bonus%} more." },
	},
	StolenMinutes = {
		Name = "Stolen Minutes", Type = "Melee", Family = "Dagger", Rarity = "Uncommon",
		Damage = 7, Range = 7, Cooldown = 0.22, Knockback = 8, ConeAngle = 46, Color = rgb(206, 184, 130),
		Description = "Two clock hands, taken off a clock that was still going.",
		Aura = { Name = "Loose Change", kind = "clock", Icon = "hourglass", Fx = "Shard", Color = rgb(196, 170, 96), Color2 = rgb(244, 244, 230),
			time = 0.6, Text = "Each kill steals {time}s back from your ability cooldowns." },
	},
	AddersTooth = {
		Name = "Adder's Tooth", Type = "Melee", Family = "Dagger", Rarity = "Uncommon", Trait = "Hobble",
		Damage = 9, Range = 8, Cooldown = 0.28, Knockback = 9, ConeAngle = 40, Color = rgb(168, 176, 92),
		Description = "Hollow, like the real thing.",
		Aura = { Name = "Two Drops", kind = "venom", Icon = "drop", Fx = "Mote", Color = rgb(176, 180, 48), Color2 = rgb(252, 250, 206),
			count = 2, share = 0.065, time = 2.5, Text = "The tooth leaves venom, {count} drops at most: {share%} of your DPS a second from each, for {time}s." },
	},
	Lullaby = {
		Name = "Lullaby", Type = "Melee", Family = "Dagger", Rarity = "Rare",
		Damage = 9, Range = 8, Cooldown = 0.22, Knockback = 7, ConeAngle = 44, Color = rgb(166, 156, 220),
		Description = "Just the two of you, and then just you.",
		Aura = { Name = "Hush Now", kind = "duel", Icon = "ghost", Fx = "Mist", Color = rgb(136, 120, 214), Color2 = rgb(244, 236, 255),
			radius = 16, bonus = 0.3, Text = "Alone with one foe within {radius} studs, you deal {bonus%} more to it." },
	},
	CrowFeathers = {
		Name = "Crow Feathers", Type = "Ranged", Family = "Dagger", Rarity = "Rare", Shot = "disc",
		Damage = 16, Range = 60, Cooldown = 0.40, Knockback = 9, ProjectileSpeed = 125, Pierce = 0, Color = rgb(104, 108, 132),
		Description = "Throw one. The crow it came from is still angry.",
		Aura = { Name = "Unkindness", kind = "ricochet", Icon = "arrows", Fx = "Feather", Color = rgb(116, 118, 160), Color2 = rgb(178, 190, 220),
			count = 4, share = 0.65, radius = 22, Text = "Every {count#} feather flies on from its target to another within {radius} studs for {share%} of the hit." },
	},
	Sleepwalker = {
		Name = "Sleepwalker", Type = "Melee", Family = "Dagger", Rarity = "Epic",
		Damage = 10, Range = 8, Cooldown = 0.21, Knockback = 8, ConeAngle = 48, Color = rgb(150, 190, 222),
		Description = "You wake up somewhere else, and it's already done.",
		Aura = { Name = "Waking Dream", kind = "roll", Icon = "ghost", Fx = "Vortex", Color = rgb(96, 156, 220), Color2 = rgb(250, 230, 255),
			time = 2, bonus = 0.34, Text = "Come out of a roll dreaming: {bonus%} more damage for {time}s." },
	},
	TwinRegrets = {
		Name = "Twin Regrets", Type = "Melee", Family = "Dagger", Rarity = "Epic",
		Damage = 14, Range = 8, Cooldown = 0.30, Knockback = 10, ConeAngle = 54, Color = rgb(224, 120, 160),
		Description = "The first you meant. The second you'd take back.",
		Aura = { Name = "And Again", kind = "echo", Icon = "twin", Fx = "Flare", Color = rgb(232, 84, 146), Color2 = rgb(255, 230, 222),
			count = 6, share = 1, Text = "Every {count#} hit happens twice, the second time for {share%}." },
	},
	HalfmoonRing = {
		Name = "Halfmoon Ring", Type = "Ranged", Family = "Dagger", Rarity = "Epic", Shot = "disc",
		Damage = 21, Range = 74, Cooldown = 0.40, Knockback = 12, ProjectileSpeed = 120, Pierce = 2, Color = rgb(214, 206, 240),
		Description = "The other half never comes back. You hear it, though.",
		Aura = { Name = "Other Half", kind = "ghost", Icon = "orb", Fx = "Vortex", Color = rgb(180, 160, 246), Color2 = rgb(246, 250, 255),
			every = 1.5, count = 1, share = 0.32, radius = 26, Text = "The missing half circles you and cuts one foe within {radius} studs every {every}s for {share%} of your DPS." },
	},
	QuietWord = {
		Name = "The Quiet Word", Type = "Melee", Family = "Dagger", Rarity = "Legendary",
		Damage = 11, Range = 8, Cooldown = 0.17, Knockback = 9, ConeAngle = 46, Color = rgb(190, 255, 214),
		Description = "It was said once, very softly, and a city fell.",
		Aura = { Name = "Unsaid", kind = "roll", Icon = "dash", Fx = "Ripple", Color = rgb(96, 246, 168), Color2 = rgb(236, 255, 246),
			time = 2.5, bonus = 0.46, Text = "Roll, and for {time}s nobody hears you: every hit deals {bonus%} more." },
	},

	-- ===== axes =====
	WoodcuttersAxe = {
		Name = "Woodcutter's Axe", Type = "Melee", Family = "Axe", Rarity = "Common",
		Damage = 25, Range = 9, Cooldown = 0.92, Knockback = 40, ConeAngle = 70, Color = rgb(150, 134, 104),
		Description = "Same place, again and again. That's all there is to it.",
		Aura = { Name = "Same Notch", kind = "sunder", Icon = "axe", Fx = "Petal", Color = rgb(142, 126, 72), Color2 = rgb(234, 222, 176),
			count = 2, bonus = 0.035, time = 4, Text = "Hitting the same foe again deals {bonus%} more, up to {count} notches. They close after {time}s." },
	},
	ButchersCleaver = {
		Name = "Butcher's Cleaver", Type = "Melee", Family = "Axe", Rarity = "Uncommon", Trait = "Bleed",
		Damage = 23, Range = 8, Cooldown = 0.66, Knockback = 28, ConeAngle = 64, Color = rgb(196, 124, 116),
		Description = "Nothing is wasted in a good kitchen.",
		Aura = { Name = "Good Cuts", kind = "siphon", Icon = "heartdrop", Fx = "Bead", Color = rgb(206, 92, 92), Color2 = rgb(255, 226, 214),
			share = 0.008, Text = "Kills feed you {share%} of your max health." },
	},
	Icebreaker = {
		Name = "Icebreaker", Type = "Melee", Family = "Axe", Rarity = "Uncommon", Trait = "Stagger",
		Damage = 44, Range = 10, Cooldown = 1.08, Knockback = 60, ConeAngle = 66, Color = rgb(150, 176, 192),
		Description = "Kept on deck for when the sea closes over.",
		Aura = { Name = "Split Floe", kind = "quake", Icon = "hammer", Fx = "Shard", Color = rgb(110, 154, 178), Color2 = rgb(222, 240, 244),
			radius = 8, every = 6, share = 0.26, time = 0.4, Text = "Every {every}s your next hit cracks the ground within {radius} studs for {share%} of your DPS and staggers." },
	},
	Kilnsplitter = {
		Name = "Kilnsplitter", Type = "Melee", Family = "Axe", Rarity = "Rare", Trait = "Burn",
		Damage = 44, Range = 10, Cooldown = 0.94, Knockback = 48, ConeAngle = 74, Color = rgb(222, 108, 66),
		Description = "It came out of the kiln like this and never cooled.",
		Aura = { Name = "Kiln Heat", kind = "scorch", Icon = "flask", Fx = "Cinders", Color = rgb(226, 96, 40), Color2 = rgb(255, 226, 150),
			radius = 10, share = 0.1, Text = "You stand in a kiln's heat: foes within {radius} studs burn for {share%} of your DPS a second." },
	},
	Tuskbiter = {
		Name = "Tuskbiter", Type = "Melee", Family = "Axe", Rarity = "Rare",
		Damage = 32, Range = 9, Cooldown = 0.72, Knockback = 38, ConeAngle = 80, Color = rgb(212, 196, 160),
		Description = "A boar's jaw on a stick. The boar took some convincing.",
		Aura = { Name = "Cornered Boar", kind = "swarm", Icon = "fang", Fx = "Dust", Color = rgb(198, 132, 92), Color2 = rgb(248, 244, 222),
			radius = 11, count = 3, bonus = 0.07, Text = "Being surrounded helps: {bonus%} more damage for each foe within {radius} studs, {count} at most." },
	},
	RookeryAxe = {
		Name = "Rookery Axe", Type = "Melee", Family = "Axe", Rarity = "Epic",
		Damage = 41, Range = 10, Cooldown = 0.78, Knockback = 44, ConeAngle = 76, Color = rgb(96, 104, 136),
		Description = "Three rooks nest in the handle. They hunt with you.",
		Aura = { Name = "Three Rooks", kind = "ghost", Icon = "bat", Fx = "Feather", Color = rgb(104, 116, 170), Color2 = rgb(214, 226, 240),
			every = 4, count = 3, share = 0.36, radius = 18, Text = "Every {every}s, {count} rooks fly out, each pecking a foe within {radius} studs for {share%} of your DPS." },
	},
	HeadsmansMercy = {
		Name = "Headsman's Mercy", Type = "Melee", Family = "Axe", Rarity = "Epic",
		Damage = 66, Range = 11, Cooldown = 1.18, Knockback = 70, ConeAngle = 70, Color = rgb(182, 60, 66),
		Description = "He only ever missed once, and it was on purpose.",
		Aura = { Name = "Stay of Execution", kind = "wind", Icon = "heart", Fx = "Tongue", Color = rgb(216, 44, 100), Color2 = rgb(255, 220, 170),
			below = 0.3, every = 40, time = 8, share = 0.2, bonus = 0.35, Text = "Under {below%} health you gain a ward worth {share%} of your max health and hit {bonus%} harder for {time}s. Once every {every}s." },
	},
	Kingfeller = {
		Name = "Kingfeller", Type = "Melee", Family = "Axe", Rarity = "Legendary",
		Damage = 86, Range = 12, Cooldown = 0.96, Knockback = 64, ConeAngle = 84, Color = rgb(255, 170, 70),
		Description = "Seven crowns were melted down for the edge.",
		Aura = { Name = "Fall of Kings", kind = "corpse", Icon = "crown", Fx = "Flare", Color = rgb(255, 150, 30), Color2 = rgb(255, 238, 170),
			radius = 15, share = 0.66, Text = "Foes you fell crash down, breaking everything within {radius} studs for {share%} of your DPS." },
	},

	-- ===== guns =====
	TinkersPistol = {
		Name = "Tinker's Pistol", Type = "Ranged", Family = "Gun", Rarity = "Common", Trait = "Chain",
		Damage = 9, Range = 60, Cooldown = 0.50, Knockback = 12, ProjectileSpeed = 165, Pierce = 0, Color = rgb(186, 142, 96),
		Description = "Built from a kettle. It whistles before it fires.",
		Aura = { Name = "Loose Wire", kind = "zap", Icon = "cog", Fx = "Needle", Color = rgb(204, 146, 80), Color2 = rgb(220, 244, 255),
			radius = 28, every = 3, share = 0.15, Text = "Every {every}s a loose wire sparks at the nearest foe within {radius} studs for {share%} of your DPS." },
	},
	PowderAndPrayer = {
		Name = "Powder and Prayer", Type = "Ranged", Family = "Gun", Rarity = "Uncommon",
		Damage = 26, Range = 74, Cooldown = 0.64, Knockback = 24, ProjectileSpeed = 185, Pierce = 0, Color = rgb(190, 176, 156),
		Description = "The verse on the barrel is worn smooth by a thumb.",
		Aura = { Name = "Answered", kind = "mana", Icon = "rune", Fx = "Halo", Color = rgb(150, 160, 214), Color2 = rgb(250, 240, 214),
			mana = 1, Text = "Say the words, pull the trigger: {mana} mana for each shot that lands." },
	},
	Pepperbox = {
		Name = "Pepperbox", Type = "Ranged", Family = "Gun", Rarity = "Rare",
		Damage = 12, Range = 58, Cooldown = 0.30, Knockback = 12, ProjectileSpeed = 170, Pierce = 0, Color = rgb(176, 104, 84),
		Description = "Six barrels, and an opinion about all of them.",
		Aura = { Name = "Stray Sparks", kind = "arc", Icon = "burst", Fx = "Cinders", Color = rgb(214, 122, 84), Color2 = rgb(255, 246, 190),
			every = 2, share = 0.22, radius = 10, Text = "Every {every}s sparks leap between two foes standing within {radius} studs of each other, {share%} of your DPS to each." },
	},
	LodestonePistol = {
		Name = "Lodestone Pistol", Type = "Ranged", Family = "Gun", Rarity = "Rare", Trait = "Stagger",
		Damage = 27, Range = 72, Cooldown = 0.68, Knockback = 20, ProjectileSpeed = 150, Pierce = 1, Color = rgb(120, 116, 152),
		Description = "Keep it away from your belt buckle.",
		Aura = { Name = "True North", kind = "rift", Icon = "orb", Fx = "Vortex", Color = rgb(120, 106, 186), Color2 = rgb(246, 170, 150),
			radius = 9, every = 6, share = 0.55, Text = "Every {every}s a shot turns magnetic and hauls foes within {radius} studs together for {share%} of your DPS." },
	},
	Longsight = {
		Name = "Longsight", Type = "Ranged", Family = "Gun", Rarity = "Rare", Trait = "Keen",
		Damage = 38, Range = 100, Cooldown = 0.90, Knockback = 28, ProjectileSpeed = 200, Pierce = 2, Color = rgb(130, 170, 170),
		Description = "The lens came from a lighthouse. It still looks for ships.",
		Aura = { Name = "Lighthouse Eye", kind = "lance", Icon = "eye", Fx = "Flare", Color = rgb(116, 190, 186), Color2 = rgb(255, 252, 214),
			every = 4, share = 0.5, radius = 70, Text = "The lens sweeps every {every}s and burns the farthest foe within {radius} studs for {share%} of your DPS." },
	},
	MournersBlunderbuss = {
		Name = "Mourner's Blunderbuss", Type = "Ranged", Family = "Gun", Rarity = "Epic", Trait = "Stagger",
		Damage = 48, Range = 56, Cooldown = 0.98, Knockback = 54, ProjectileSpeed = 150, Pierce = 1, Color = rgb(116, 108, 128),
		Description = "Loaded with grave dirt and coffin nails.",
		Aura = { Name = "Grave Shot", kind = "corpse", Icon = "cannon", Fx = "Grit", Color = rgb(112, 96, 146), Color2 = rgb(222, 214, 200),
			radius = 13, share = 0.44, Text = "The dead go off like powder kegs: {share%} of your DPS to foes within {radius} studs." },
	},
	Foxfire = {
		Name = "Foxfire", Type = "Ranged", Family = "Gun", Rarity = "Epic",
		Damage = 21, Range = 76, Cooldown = 0.43, Knockback = 18, ProjectileSpeed = 180, Pierce = 0, Color = rgb(110, 240, 190),
		Description = "Cold green light, a long way off, and then not far at all.",
		Aura = { Name = "Will o' the Wood", kind = "star", Icon = "star", Fx = "Mote", Color = rgb(40, 226, 160), Color2 = rgb(222, 255, 210),
			every = 3, share = 0.6, Text = "Every {every}s green fire rides your next shot for {share%} of your DPS on top." },
	},
	LongFuse = {
		Name = "The Long Fuse", Type = "Ranged", Family = "Gun", Rarity = "Legendary",
		Damage = 40, Range = 84, Cooldown = 0.48, Knockback = 34, ProjectileSpeed = 165, Pierce = 1, Color = rgb(255, 104, 88),
		Description = "Lit years ago. You can hear it getting shorter.",
		Aura = { Name = "End of the Fuse", kind = "wind", Icon = "bomb", Fx = "Cinders", Color = rgb(255, 66, 56), Color2 = rgb(255, 230, 120),
			below = 0.35, every = 30, time = 8, share = 0.3, bonus = 0.4, Text = "When you fall under {below%} health: a ward worth {share%} of your max health, and {bonus%} more damage for {time}s. Every {every}s at most." },
	},

	-- ===== scythes =====
	ReedCutter = {
		Name = "Reed Cutter", Type = "Melee", Family = "Scythe", Rarity = "Common",
		Damage = 11, Range = 10, Cooldown = 0.70, Knockback = 20, ConeAngle = 100, Color = rgb(150, 156, 110),
		Description = "Long flat strokes. Mind your ankles.",
		Aura = { Name = "Mown Row", kind = "wave", Icon = "wing", Fx = "Feather", Color = rgb(142, 160, 84), Color2 = rgb(236, 240, 196),
			count = 8, share = 0.35, radius = 14, Text = "Every {count#} swing runs on for {radius} studs, cutting for {share%} of the blow." },
	},
	Gleaner = {
		Name = "Gleaner", Type = "Melee", Family = "Scythe", Rarity = "Common",
		Damage = 14, Range = 11, Cooldown = 0.88, Knockback = 28, ConeAngle = 90, Color = rgb(190, 160, 104),
		Description = "Picks up what the harvest missed.",
		Aura = { Name = "Supper Bell", kind = "bell", Icon = "ward", Fx = "Mote", Color = rgb(190, 150, 90), Color2 = rgb(255, 244, 206),
			count = 4, radius = 11, share = 0.7, time = 0.3, Text = "Every {count#} kill rings for supper: {share%} of your DPS within {radius} studs and a short stagger." },
	},
	Fogcutter = {
		Name = "Fogcutter", Type = "Melee", Family = "Scythe", Rarity = "Uncommon", Trait = "Chill",
		Damage = 20, Range = 11, Cooldown = 0.72, Knockback = 26, ConeAngle = 100, Color = rgb(176, 190, 196),
		Description = "The fog closes again behind every swing.",
		Aura = { Name = "Fog Bank", kind = "aegis", Icon = "shield", Fx = "Mist", Color = rgb(154, 176, 186), Color2 = rgb(244, 248, 250),
			every = 12, share = 0.32, Text = "Every {every}s the fog thickens: {share%} of the next hit you take is given back." },
	},
	Briarsweep = {
		Name = "Briarsweep", Type = "Melee", Family = "Scythe", Rarity = "Rare",
		Damage = 23, Range = 11, Cooldown = 0.66, Knockback = 24, ConeAngle = 108, Color = rgb(150, 100, 90),
		Description = "The hedge grew around it. Then it grew into it.",
		Aura = { Name = "Hedge Law", kind = "thorns", Icon = "spikes", Fx = "Petal", Color = rgb(190, 80, 92), Color2 = rgb(190, 222, 140),
			radius = 10, share = 0.24, every = 1, Text = "Whoever hurts you pays for it, and so do their friends: {share%} of your DPS to foes within {radius} studs." },
	},
	Bonemeal = {
		Name = "Bonemeal", Type = "Melee", Family = "Scythe", Rarity = "Rare",
		Damage = 34, Range = 11, Cooldown = 0.90, Knockback = 38, ConeAngle = 92, Color = rgb(222, 210, 180),
		Description = "Good for the garden, bad for the neighbours.",
		Aura = { Name = "Bone Shell", kind = "bulwark", Icon = "helm", Fx = "Dust", Color = rgb(214, 196, 150), Color2 = rgb(255, 252, 240),
			count = 6, share = 0.02, time = 8, Text = "Every {count#} swing that lands grows a shell of bone: a ward of {share%} of your max health." },
	},
	Lanternjaw = {
		Name = "Lanternjaw", Type = "Melee", Family = "Scythe", Rarity = "Epic", Trait = "Hobble",
		Damage = 28, Range = 12, Cooldown = 0.66, Knockback = 20, ConeAngle = 96, Color = rgb(90, 200, 220),
		Description = "The light hangs in front. The teeth are behind it.",
		Aura = { Name = "Lure Light", kind = "undertow", Icon = "eye", Fx = "Bloom", Color = rgb(40, 176, 214), Color2 = rgb(236, 255, 180),
			radius = 13, every = 2, share = 0.5, Text = "Critical hits flash the lure: foes within {radius} studs are drawn to the target for {share%} of your DPS. Every {every}s at most." },
	},
	Nightmower = {
		Name = "Nightmower", Type = "Melee", Family = "Scythe", Rarity = "Epic",
		Damage = 22, Range = 12, Cooldown = 0.53, Knockback = 22, ConeAngle = 90, Color = rgb(120, 92, 180),
		Description = "Made to cut the dark down to a height you can walk through.",
		Aura = { Name = "Cut Night", kind = "wave", Icon = "claw", Fx = "Ink", Color = rgb(134, 90, 220), Color2 = rgb(214, 200, 255),
			count = 5, share = 0.6, radius = 26, Text = "Every {count#} swing sends a slice of night {radius} studs on, for {share%} of the blow." },
	},
	Equinox = {
		Name = "Equinox", Type = "Melee", Family = "Scythe", Rarity = "Legendary",
		Damage = 40, Range = 13, Cooldown = 0.56, Knockback = 28, ConeAngle = 90, Color = rgb(255, 224, 140),
		Description = "One edge for the day, one for the night, and no time between.",
		Aura = { Name = "Day and Night", kind = "star", Icon = "star", Fx = "Bloom", Color = rgb(255, 206, 84), Color2 = rgb(150, 160, 255),
			every = 3, share = 1.1, Text = "Every {every}s day meets night on your blade, and the next hit lands for {share%} of your DPS on top." },
	},
	KindlyReaper = {
		Name = "The Kindly Reaper", Type = "Melee", Family = "Scythe", Rarity = "Legendary",
		Damage = 56, Range = 13, Cooldown = 0.78, Knockback = 40, ConeAngle = 110, Color = rgb(206, 236, 222),
		Description = "It has looked at your name and decided to wait.",
		Aura = { Name = "Not Yet", kind = "bulwark", Icon = "ward", Fx = "Halo", Color = rgb(140, 226, 196), Color2 = rgb(250, 255, 246),
			count = 4, share = 0.03, time = 8, Text = "Every {count#} swing that lands, death holds back: a ward worth {share%} of your max health." },
	},
}

local Arsenal = {
	WEAPONS = {} :: { [string]: any }, -- id -> weapon, ready for Shared/Weapons
	AURAS = {} :: { [string]: any },   -- id -> that weapon's own aura
	TRAITS = {} :: { [string]: string }, -- id -> the effect it has instead of its family's
}

for id, row in Lanterns do ROWS[id] = row end
for id, row in Claws do ROWS[id] = row end
for id, row in ROWS do
	Arsenal.AURAS[id] = row.Aura
	Arsenal.TRAITS[id] = row.Trait
	row.Aura = nil
	row.Trait = nil
	row.Id = id
	row.Extra = (row.Family ~= "Lantern" and row.Family ~= "Claw") or nil
	row.Relic = row.Rarity == "Legendary" or nil
	Arsenal.WEAPONS[id] = row
end

return Arsenal
