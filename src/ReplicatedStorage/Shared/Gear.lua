--!strict
-- Gear
-- Armor and trinkets: five slots (Helm, Chest, Gloves, Boots, Charm). Pieces
-- drop in runs, live in a shared stash, and each hero wears their own loadout.
-- Every piece has a main stat from its base, random bonus stats by rarity,
-- an upgrade level (+0..+5, paid in Echoes at the Smith) and, for some Epic
-- and Legendary pieces, a set with 2- and 4-piece bonuses.
--
-- An item is plain data so it saves in the profile:
--   { id = "g12", base = "IronSallet", rarity = "Rare", plus = 0,
--     set = "Emberforged"?, unique = "EyeOfTheDeep"?, affixes = { { s = "Crit", v = 0.031 }, ... } }
-- A unique is a named Legendary with fixed stats (Gear.UNIQUES); it keeps a
-- base only for its slot and look, and carries no random affixes or set.
-- Affix values are stored after the rarity multiplier; upgrades scale them
-- (and the main stat) when stats are computed.

local GameConfig = require(script.Parent.GameConfig)

local Gear = {}

Gear.SLOTS = { "Helm", "Chest", "Gloves", "Boots", "Charm" }
Gear.SLOT_ICON = { Helm = "⛑", Chest = "🛡", Gloves = "✋", Boots = "👢", Charm = "💎" }
Gear.MAX_PLUS = 5
Gear.STASH_CAP = 60
Gear.PLUS_STEP = 0.12 -- each upgrade level: +12% to every stat on the piece

Gear.RARITIES = { "Common", "Uncommon", "Rare", "Epic", "Legendary" }
local RARITY_MULT = { Common = 1, Uncommon = 1.35, Rare = 1.8, Epic = 2.35, Legendary = 3 }
local AFFIX_COUNT = { Common = 0, Uncommon = 1, Rare = 2, Epic = 3, Legendary = 3 }
local RANK = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 }
Gear.RANK = RANK

-- every stat gear can carry: how it reads, its roll range at Common, and the
-- run modifier it feeds (see Gear.applyToModifiers)
export type StatDef = { name: string, lo: number, hi: number, pct: boolean, cap: number? }
Gear.STATS = {
	Health = { name = "Max Health", lo = 0.03, hi = 0.06, pct = true },
	Guard = { name = "Damage Reduction", lo = 0.01, hi = 0.025, pct = true, cap = 0.5 },
	Power = { name = "Damage", lo = 0.03, hi = 0.06, pct = true },
	Haste = { name = "Attack Speed", lo = 0.02, hi = 0.045, pct = true },
	Swift = { name = "Move Speed", lo = 0.02, hi = 0.04, pct = true },
	Crit = { name = "Crit Chance", lo = 0.01, hi = 0.025, pct = true },
	CritDmg = { name = "Crit Damage", lo = 0.05, hi = 0.12, pct = true },
	Dodge = { name = "Dodge Chance", lo = 0.01, hi = 0.022, pct = true },
	Leech = { name = "Life Steal", lo = 0.005, hi = 0.012, pct = true },
	Focus = { name = "Skill Cooldown", lo = 0.03, hi = 0.06, pct = true, cap = 0.6 },
	Greed = { name = "Gold Find", lo = 0.05, hi = 0.1, pct = true },
	Wisdom = { name = "XP Gain", lo = 0.04, hi = 0.08, pct = true },
	Mana = { name = "Max Mana", lo = 5, hi = 12, pct = false },
	Thorns = { name = "Thorns", lo = 0.05, hi = 0.1, pct = true },
	Arcana = { name = "Skill Damage", lo = 0.04, hi = 0.08, pct = true },
	Vigor = { name = "Heal on Kill", lo = 0.004, hi = 0.008, pct = true },
} :: { [string]: StatDef }
local AFFIX_POOL = { "Health", "Guard", "Power", "Haste", "Swift", "Crit", "CritDmg", "Dodge", "Leech", "Focus", "Greed", "Wisdom", "Mana", "Thorns", "Arcana", "Vigor" }
Gear.STAT_ORDER = { "Health", "Guard", "Power", "Haste", "Swift", "Crit", "CritDmg", "Dodge", "Leech", "Vigor", "Thorns", "Arcana", "Focus", "Mana", "Greed", "Wisdom" }

-- base pieces: Look picks how the piece is drawn on the hero; Main is the
-- stat every copy of the base carries
export type Base = { Id: string, Slot: string, Name: string, Look: string, Main: string, MainV: number }
Gear.BASES = {
	-- helms
	MinersCap = { Id = "MinersCap", Slot = "Helm", Name = "Miner's Cap", Look = "Leather", Main = "Health", MainV = 0.05 },
	IronSallet = { Id = "IronSallet", Slot = "Helm", Name = "Iron Sallet", Look = "Iron", Main = "Guard", MainV = 0.02 },
	AshHood = { Id = "AshHood", Slot = "Helm", Name = "Ash Hood", Look = "Cloth", Main = "Crit", MainV = 0.02 },
	-- chests
	PaddedJerkin = { Id = "PaddedJerkin", Slot = "Chest", Name = "Padded Jerkin", Look = "Leather", Main = "Health", MainV = 0.08 },
	ScaleHauberk = { Id = "ScaleHauberk", Slot = "Chest", Name = "Scale Hauberk", Look = "Iron", Main = "Guard", MainV = 0.035 },
	DelverCoat = { Id = "DelverCoat", Slot = "Chest", Name = "Delver's Coat", Look = "Cloth", Main = "Dodge", MainV = 0.025 },
	-- gloves
	WorkGloves = { Id = "WorkGloves", Slot = "Gloves", Name = "Work Gloves", Look = "Leather", Main = "Haste", MainV = 0.04 },
	Gauntlets = { Id = "Gauntlets", Slot = "Gloves", Name = "Gauntlets", Look = "Iron", Main = "Power", MainV = 0.05 },
	SilkWraps = { Id = "SilkWraps", Slot = "Gloves", Name = "Silk Wraps", Look = "Cloth", Main = "CritDmg", MainV = 0.1 },
	-- boots
	TrailBoots = { Id = "TrailBoots", Slot = "Boots", Name = "Trail Boots", Look = "Leather", Main = "Swift", MainV = 0.04 },
	Sabatons = { Id = "Sabatons", Slot = "Boots", Name = "Sabatons", Look = "Iron", Main = "Guard", MainV = 0.015 },
	SoftSoles = { Id = "SoftSoles", Slot = "Boots", Name = "Soft Soles", Look = "Cloth", Main = "Dodge", MainV = 0.02 },
	-- charms
	LanternShard = { Id = "LanternShard", Slot = "Charm", Name = "Lantern Shard", Look = "Gem", Main = "Wisdom", MainV = 0.08 },
	BloodGarnet = { Id = "BloodGarnet", Slot = "Charm", Name = "Blood Garnet", Look = "Gem", Main = "Leech", MainV = 0.012 },
	GoldenIdol = { Id = "GoldenIdol", Slot = "Charm", Name = "Golden Idol", Look = "Gem", Main = "Greed", MainV = 0.1 },
	RuneStone = { Id = "RuneStone", Slot = "Charm", Name = "Rune Stone", Look = "Gem", Main = "Focus", MainV = 0.06 },
	-- bone: trophies from the deep, spiked and cruel
	BoneCrown = { Id = "BoneCrown", Slot = "Helm", Name = "Bone Crown", Look = "Bone", Main = "Thorns", MainV = 0.08 },
	BoneCarapace = { Id = "BoneCarapace", Slot = "Chest", Name = "Bone Carapace", Look = "Bone", Main = "Thorns", MainV = 0.12 },
	BoneClaws = { Id = "BoneClaws", Slot = "Gloves", Name = "Bone Claws", Look = "Bone", Main = "Leech", MainV = 0.01 },
	BoneStriders = { Id = "BoneStriders", Slot = "Boots", Name = "Bone Striders", Look = "Bone", Main = "Vigor", MainV = 0.006 },
	-- gilded: the old guild's parade armor
	GildedVisor = { Id = "GildedVisor", Slot = "Helm", Name = "Gilded Visor", Look = "Gilded", Main = "Power", MainV = 0.04 },
	GildedPlate = { Id = "GildedPlate", Slot = "Chest", Name = "Gilded Plate", Look = "Gilded", Main = "Health", MainV = 0.07 },
	GildedGrips = { Id = "GildedGrips", Slot = "Gloves", Name = "Gilded Grips", Look = "Gilded", Main = "Crit", MainV = 0.02 },
	GildedGreaves = { Id = "GildedGreaves", Slot = "Boots", Name = "Gilded Greaves", Look = "Gilded", Main = "Health", MainV = 0.05 },
	-- crystal: grown, not forged, in the Amethyst Hollows
	CrystalCirclet = { Id = "CrystalCirclet", Slot = "Helm", Name = "Crystal Circlet", Look = "Crystal", Main = "Arcana", MainV = 0.06 },
	CrystalMantle = { Id = "CrystalMantle", Slot = "Chest", Name = "Crystal Mantle", Look = "Crystal", Main = "Focus", MainV = 0.05 },
	CrystalKnuckles = { Id = "CrystalKnuckles", Slot = "Gloves", Name = "Crystal Knuckles", Look = "Crystal", Main = "Arcana", MainV = 0.05 },
	CrystalTreads = { Id = "CrystalTreads", Slot = "Boots", Name = "Crystal Treads", Look = "Crystal", Main = "Mana", MainV = 10 },
	-- more charms
	WolfFang = { Id = "WolfFang", Slot = "Charm", Name = "Wolf Fang", Look = "Gem", Main = "Vigor", MainV = 0.007 },
	EmberCoal = { Id = "EmberCoal", Slot = "Charm", Name = "Ember Coal", Look = "Gem", Main = "Power", MainV = 0.05 },
	MoonPearl = { Id = "MoonPearl", Slot = "Charm", Name = "Moon Pearl", Look = "Gem", Main = "Dodge", MainV = 0.02 },
	ThornKnot = { Id = "ThornKnot", Slot = "Charm", Name = "Thorn Knot", Look = "Gem", Main = "Thorns", MainV = 0.1 },
	StarSigil = { Id = "StarSigil", Slot = "Charm", Name = "Star Sigil", Look = "Gem", Main = "Arcana", MainV = 0.07 },
	Hourglass = { Id = "Hourglass", Slot = "Charm", Name = "Sand Hourglass", Look = "Gem", Main = "Haste", MainV = 0.04 },
} :: { [string]: Base }

-- armor sets: worn pieces of one set unlock bonuses at 2 and 4
export type SetDef = { Id: string, Name: string, Color: Color3, Two: { [string]: number }, Four: { [string]: number }, TwoText: string, FourText: string }
Gear.SETS = {
	LanternWarden = {
		Id = "LanternWarden", Name = "Lantern Warden", Color = Color3.fromRGB(246, 196, 98),
		Two = { Guard = 0.08 }, Four = { Health = 0.2, Leech = 0.02 },
		TwoText = "+8% Damage Reduction", FourText = "+20% Max Health, +2% Life Steal",
	},
	Gravecloak = {
		Id = "Gravecloak", Name = "Gravecloak", Color = Color3.fromRGB(150, 140, 200),
		Two = { Dodge = 0.05 }, Four = { Swift = 0.15, Dodge = 0.08 },
		TwoText = "+5% Dodge Chance", FourText = "+15% Move Speed, +8% Dodge Chance",
	},
	Emberforged = {
		Id = "Emberforged", Name = "Emberforged", Color = Color3.fromRGB(255, 120, 60),
		Two = { Power = 0.1 }, Four = { CritDmg = 0.4, Crit = 0.05 },
		TwoText = "+10% Damage", FourText = "+40% Crit Damage, +5% Crit Chance",
	},
	Duskwoven = {
		Id = "Duskwoven", Name = "Duskwoven", Color = Color3.fromRGB(170, 110, 255),
		Two = { Focus = 0.15 }, Four = { Mana = 40, Haste = 0.12 },
		TwoText = "-15% Skill Cooldown", FourText = "+40 Max Mana, +12% Attack Speed",
	},
} :: { [string]: SetDef }
Gear.SETS.Ossuary = {
	Id = "Ossuary", Name = "Ossuary", Color = Color3.fromRGB(226, 216, 190),
	Two = { Thorns = 0.15 }, Four = { Health = 0.15, Thorns = 0.3 },
	TwoText = "+15% Thorns", FourText = "+15% Max Health, +30% Thorns",
}
Gear.SETS.Packrunner = {
	Id = "Packrunner", Name = "Packrunner", Color = Color3.fromRGB(150, 190, 120),
	Two = { Swift = 0.08 }, Four = { Vigor = 0.03, Haste = 0.1 },
	TwoText = "+8% Move Speed", FourText = "+3% Heal on Kill, +10% Attack Speed",
}
Gear.SETS.Thunderborn = {
	Id = "Thunderborn", Name = "Thunderborn", Color = Color3.fromRGB(120, 200, 255),
	Two = { Haste = 0.08 }, Four = { Crit = 0.06, CritDmg = 0.25 },
	TwoText = "+8% Attack Speed", FourText = "+6% Crit Chance, +25% Crit Damage",
}
Gear.SETS.GuildRegalia = {
	Id = "GuildRegalia", Name = "Guild Regalia", Color = Color3.fromRGB(255, 214, 110),
	Two = { Greed = 0.25 }, Four = { Wisdom = 0.2, Power = 0.1 },
	TwoText = "+25% Gold Find", FourText = "+20% XP Gain, +10% Damage",
}
Gear.SETS.Frostbound = {
	Id = "Frostbound", Name = "Frostbound", Color = Color3.fromRGB(160, 230, 255),
	Two = { Guard = 0.05 }, Four = { Health = 0.15, Focus = 0.1 },
	TwoText = "+5% Damage Reduction", FourText = "+15% Max Health, -10% Skill Cooldown",
}
Gear.SETS.Bloodsworn = {
	Id = "Bloodsworn", Name = "Bloodsworn", Color = Color3.fromRGB(210, 50, 70),
	Two = { Leech = 0.02 }, Four = { Vigor = 0.04, Power = 0.12 },
	TwoText = "+2% Life Steal", FourText = "+4% Heal on Kill, +12% Damage",
}
Gear.SETS.Starlit = {
	Id = "Starlit", Name = "Starlit Magus", Color = Color3.fromRGB(200, 180, 255),
	Two = { Arcana = 0.15 }, Four = { Mana = 30, Focus = 0.15 },
	TwoText = "+15% Skill Damage", FourText = "+30 Max Mana, -15% Skill Cooldown",
}
Gear.SETS.Deepdelver = {
	Id = "Deepdelver", Name = "Deepdelver", Color = Color3.fromRGB(200, 150, 90),
	Two = { Wisdom = 0.15 }, Four = { Dodge = 0.06, Swift = 0.1 },
	TwoText = "+15% XP Gain", FourText = "+6% Dodge Chance, +10% Move Speed",
}
Gear.SET_ORDER = { "LanternWarden", "Gravecloak", "Emberforged", "Duskwoven", "Ossuary", "Packrunner",
	"Thunderborn", "GuildRegalia", "Frostbound", "Bloodsworn", "Starlit", "Deepdelver" }
local SET_CHANCE = { Epic = 0.3, Legendary = 0.45 }

-- unique Legendaries: fixed stats, a name and a line of lore each
export type UniqueDef = { Id: string, Name: string, Base: string, Stats: { [string]: number }, Lore: string }
Gear.UNIQUES = {
	CrownOfTheLastKing = { Id = "CrownOfTheLastKing", Name = "Crown of the Last King", Base = "GildedVisor",
		Stats = { Power = 0.15, Health = 0.1, Greed = 0.2 }, Lore = "Worn by the guildmaster who sealed the mine." },
	ForemansLamp = { Id = "ForemansLamp", Name = "Foreman's Lamp", Base = "MinersCap",
		Stats = { Wisdom = 0.25, Swift = 0.06, Dodge = 0.03 }, Lore = "Its wick has burned for a hundred years." },
	HeartOfTheMountain = { Id = "HeartOfTheMountain", Name = "Heart of the Mountain", Base = "ScaleHauberk",
		Stats = { Guard = 0.12, Health = 0.2, Thorns = 0.2 }, Lore = "Quarried from the Stone Titan's chest." },
	ShroudOfWhispers = { Id = "ShroudOfWhispers", Name = "Shroud of Whispers", Base = "DelverCoat",
		Stats = { Dodge = 0.08, Crit = 0.06, Swift = 0.08 }, Lore = "Stitched from a Banshee's veil." },
	ButchersHands = { Id = "ButchersHands", Name = "Butcher's Hands", Base = "BoneClaws",
		Stats = { Power = 0.18, Leech = 0.02, CritDmg = 0.3 }, Lore = "The Ghouls learned their trade from these." },
	QuickfingerWraps = { Id = "QuickfingerWraps", Name = "Quickfinger Wraps", Base = "SilkWraps",
		Stats = { Haste = 0.15, Crit = 0.04, Swift = 0.05 }, Lore = "A thief's last gift to the dark." },
	SevenLeagueBoots = { Id = "SevenLeagueBoots", Name = "Seven-League Boots", Base = "TrailBoots",
		Stats = { Swift = 0.18, Dodge = 0.04 }, Lore = "Every step covers three." },
	Anchorstones = { Id = "Anchorstones", Name = "Anchorstones", Base = "Sabatons",
		Stats = { Guard = 0.08, Health = 0.12, Thorns = 0.15 }, Lore = "Nothing moves the one who wears them." },
	EyeOfTheDeep = { Id = "EyeOfTheDeep", Name = "Eye of the Deep", Base = "StarSigil",
		Stats = { Arcana = 0.3, Focus = 0.15 }, Lore = "It blinks when no one is looking." },
	GamblersCoin = { Id = "GamblersCoin", Name = "Gambler's Coin", Base = "GoldenIdol",
		Stats = { Greed = 0.5, Crit = 0.05 }, Lore = "Heads, you win. Tails, you win more." },
	EmberHeart = { Id = "EmberHeart", Name = "Ember Heart", Base = "EmberCoal",
		Stats = { Power = 0.12, Vigor = 0.03 }, Lore = "Still warm from the Dusk Wyrm." },
	Phylactery = { Id = "Phylactery", Name = "The Lich's Phylactery", Base = "RuneStone",
		Stats = { Mana = 40, Arcana = 0.2, Leech = 0.015 }, Lore = "He wants it back." },
} :: { [string]: UniqueDef }
local UNIQUE_IDS = {}
for id in Gear.UNIQUES do table.insert(UNIQUE_IDS, id) end
table.sort(UNIQUE_IDS)
Gear.UNIQUE_ORDER = UNIQUE_IDS
local UNIQUE_CHANCE = 0.35 -- of Legendary drops

-- Echo costs
local UPGRADE_BASE = { Common = 20, Uncommon = 35, Rare = 60, Epic = 100, Legendary = 160 }
local SALVAGE = { Common = 8, Uncommon = 15, Rare = 30, Epic = 60, Legendary = 120 }

function Gear.rarityMult(r: string): number return RARITY_MULT[r] or 1 end
function Gear.plusMult(item): number return 1 + Gear.PLUS_STEP * (item.plus or 0) end

function Gear.upgradeCost(item): number?
	if (item.plus or 0) >= Gear.MAX_PLUS then return nil end
	return math.floor((UPGRADE_BASE[item.rarity] or 20) * ((item.plus or 0) + 1))
end

-- salvaging returns the piece's value plus half of what its upgrades cost
function Gear.salvageValue(item): number
	local v = SALVAGE[item.rarity] or 8
	for p = 1, (item.plus or 0) do
		v += math.floor((UPGRADE_BASE[item.rarity] or 20) * p * 0.5)
	end
	return v
end

function Gear.nameOf(item): string
	local base = Gear.BASES[item.base]
	local name = base and base.Name or "Gear"
	local u = item.unique and Gear.UNIQUES[item.unique]
	if u then name = u.Name end
	local set = item.set and Gear.SETS[item.set]
	if set then name = set.Name .. " " .. (base and base.Slot or "") end
	if (item.plus or 0) > 0 then name ..= " +" .. item.plus end
	return name
end

-- the stats one piece gives: { {s, v}, ... } (main first)
function Gear.statsOf(item): { { s: string, v: number } }
	local base = Gear.BASES[item.base]
	local out = {}
	if not base then return out end
	local pm = Gear.plusMult(item)
	local u = item.unique and Gear.UNIQUES[item.unique]
	if u then
		for _, s in Gear.STAT_ORDER do
			if u.Stats[s] then table.insert(out, { s = s, v = u.Stats[s] * pm }) end
		end
		return out
	end
	table.insert(out, { s = base.Main, v = base.MainV * Gear.rarityMult(item.rarity) * pm })
	for _, a in item.affixes or {} do
		if Gear.STATS[a.s] then table.insert(out, { s = a.s, v = a.v * pm }) end
	end
	return out
end

-- "+5.2% Max Health" / "+8 Max Mana" / "-6% Skill Cooldown"
function Gear.describe(stat: string, v: number): string
	local def = Gear.STATS[stat]
	if not def then return stat end
	local sign = stat == "Focus" and "-" or "+"
	if def.pct then
		local pct = v * 100
		return ("%s%s%% %s"):format(sign, pct >= 10 and tostring(math.floor(pct + 0.5)) or string.format("%.1f", pct), def.name)
	end
	return ("%s%d %s"):format(sign, math.floor(v + 0.5), def.name)
end

-- totals for a worn loadout (list of items), set bonuses included;
-- returns totals and { [setId] = piecesWorn }
function Gear.totals(items: { any }): ({ [string]: number }, { [string]: number })
	local t: { [string]: number } = {}
	local sets: { [string]: number } = {}
	for _, item in items do
		for _, st in Gear.statsOf(item) do t[st.s] = (t[st.s] or 0) + st.v end
		if item.set then sets[item.set] = (sets[item.set] or 0) + 1 end
	end
	for id, n in sets do
		local set = Gear.SETS[id]
		if set and n >= 2 then for s, v in set.Two do t[s] = (t[s] or 0) + v end end
		if set and n >= 4 then for s, v in set.Four do t[s] = (t[s] or 0) + v end end
	end
	for s, v in t do
		local cap = Gear.STATS[s] and Gear.STATS[s].cap
		if cap then t[s] = math.min(v, cap) end
	end
	return t, sets
end

-- fold gear totals into a run's modifiers
function Gear.applyToModifiers(t: { [string]: number }, m)
	m.MaxHealthMult *= 1 + (t.Health or 0)
	m.DamageReductionPct = math.min(GameConfig.DamageReductionCap, (m.DamageReductionPct or 0) + (t.Guard or 0))
	m.DamageMult *= 1 + (t.Power or 0)
	m.AttackSpeedMult *= 1 + (t.Haste or 0)
	m.MoveSpeedMult *= 1 + (t.Swift or 0)
	m.CritChanceAdd += t.Crit or 0
	m.CritMultAdd += t.CritDmg or 0
	m.DodgeChance = math.min(GameConfig.DodgeCap, m.DodgeChance + (t.Dodge or 0))
	m.Lifesteal += t.Leech or 0
	m.AbilityCooldownMult = (m.AbilityCooldownMult or 1) * (1 - (t.Focus or 0))
	m.GoldMult *= 1 + (t.Greed or 0)
	m.XPMult *= 1 + (t.Wisdom or 0)
	m.MaxManaAdd = (m.MaxManaAdd or 0) + (t.Mana or 0)
	m.ThornsPct = (m.ThornsPct or 0) + (t.Thorns or 0)
	m.AbilityDamageMult = (m.AbilityDamageMult or 1) * (1 + (t.Arcana or 0))
	m.KillHealPct = (m.KillHealPct or 0) + (t.Vigor or 0)
end

-- rarity odds rise with depth; minRank floors it (bosses drop Rare+); `luck`
-- multiplies the odds once for every step above Common (Shared/Stairs)
local function rollRarity(rng: Random, floor: number, minRank: number?, luck: number?): string
	local deep = math.clamp((floor - 1) / 20, 0, 1)
	local weights = {
		Common = 50 * (1 - deep * 0.8),
		Uncommon = 30,
		Rare = 14 + deep * 16,
		Epic = 5 + deep * 12,
		Legendary = 1 + deep * 5,
	}
	if luck then
		for r, w in weights do weights[r] = w * luck ^ (RANK[r] - 1) end
	end
	local total = 0
	for r, w in weights do
		if RANK[r] >= (minRank or 1) then total += w end
	end
	local pick = rng:NextNumber() * total
	for _, r in Gear.RARITIES do
		if RANK[r] >= (minRank or 1) then
			pick -= weights[r]
			if pick <= 0 then return r end
		end
	end
	return "Legendary"
end

local BASE_IDS = {}
for id in Gear.BASES do table.insert(BASE_IDS, id) end
table.sort(BASE_IDS)

-- a fresh random piece (id is filled in by the server's stash)
function Gear.roll(rng: Random, floor: number, minRank: number?, slot: string?, luck: number?)
	local pool = {}
	for _, id in BASE_IDS do
		if not slot or Gear.BASES[id].Slot == slot then table.insert(pool, id) end
	end
	local baseId = pool[rng:NextInteger(1, #pool)]
	local base = Gear.BASES[baseId]
	local rarity = rollRarity(rng, floor, minRank, luck)
	if rarity == "Legendary" and rng:NextNumber() < UNIQUE_CHANCE then
		local options = {}
		for _, id in UNIQUE_IDS do
			local u = Gear.UNIQUES[id]
			if not slot or Gear.BASES[u.Base].Slot == slot then table.insert(options, id) end
		end
		if #options > 0 then
			local uid = options[rng:NextInteger(1, #options)]
			return { base = Gear.UNIQUES[uid].Base, rarity = "Legendary", plus = 0, unique = uid, affixes = {} }
		end
	end
	local mult = Gear.rarityMult(rarity)
	local affixes = {}
	local used = { [base.Main] = true }
	for _ = 1, AFFIX_COUNT[rarity] or 0 do
		local options = {}
		for _, s in AFFIX_POOL do if not used[s] then table.insert(options, s) end end
		if #options == 0 then break end
		local s = options[rng:NextInteger(1, #options)]
		used[s] = true
		local def = Gear.STATS[s]
		table.insert(affixes, { s = s, v = (def.lo + (def.hi - def.lo) * rng:NextNumber()) * mult })
	end
	local set = nil
	if SET_CHANCE[rarity] and rng:NextNumber() < SET_CHANCE[rarity] then
		set = Gear.SET_ORDER[rng:NextInteger(1, #Gear.SET_ORDER)]
	end
	return { base = baseId, rarity = rarity, plus = 0, set = set, affixes = affixes }
end

-- the Smith's reforge: new random bonus stats, same base, rarity and upgrades
function Gear.reforge(rng: Random, item)
	if item.unique then return end
	local base = Gear.BASES[item.base]
	if not base then return end
	local mult = Gear.rarityMult(item.rarity)
	local affixes = {}
	local used = { [base.Main] = true }
	for _ = 1, AFFIX_COUNT[item.rarity] or 0 do
		local options = {}
		for _, s in AFFIX_POOL do if not used[s] then table.insert(options, s) end end
		if #options == 0 then break end
		local s = options[rng:NextInteger(1, #options)]
		used[s] = true
		local def = Gear.STATS[s]
		table.insert(affixes, { s = s, v = (def.lo + (def.hi - def.lo) * rng:NextNumber()) * mult })
	end
	item.affixes = affixes
end
local REFORGE = { Uncommon = 40, Rare = 80, Epic = 150, Legendary = 260 }
function Gear.reforgeCost(item): number?
	if item.unique or (AFFIX_COUNT[item.rarity] or 0) == 0 then return nil end
	return REFORGE[item.rarity]
end

-- the Smith's wares: a daily stock per player, the same all day
Gear.WARES = 6
local PRICE = { Uncommon = 160, Rare = 320, Epic = 650, Legendary = 1300 }
function Gear.price(item): number
	return math.floor((PRICE[item.rarity] or 160) * (item.unique and 1.3 or 1))
end
function Gear.waresFor(day: number, userId: number, bestFloor: number): { any }
	local r = Random.new(day * 1000003 + (userId % 1000000) * 7 + 11)
	local depth = math.max(4, bestFloor)
	local out = {}
	for i = 1, Gear.WARES do
		local slot = Gear.SLOTS[((i - 1) % #Gear.SLOTS) + 1]
		local item = Gear.roll(r, depth, i == Gear.WARES and 4 or 2, slot)
		item.id = ("w%d-%d"):format(day, i) -- (the day too: yesterday's rack may still be on screen)
		table.insert(out, item)
	end
	return out
end

-- each hero's own outfit, worn in any slot without a gear piece
Gear.OUTFITS = {
	Warrior = { Helm = "Iron", Chest = "Iron", Gloves = "Iron", Boots = "Iron" },
	Mage = { Chest = "Cloth", Boots = "Cloth" },
	Ranger = { Helm = "Cloth", Chest = "Leather", Gloves = "Leather", Boots = "Leather" },
	Assassin = { Helm = "Cloth", Chest = "Leather", Gloves = "Leather", Boots = "Leather" },
	Frostweaver = { Chest = "Cloth", Boots = "Cloth" },
	Berserker = { Helm = "Bone", Gloves = "Leather", Boots = "Leather" },
	Gunslinger = { Chest = "Leather", Gloves = "Leather", Boots = "Leather" },
	Reaper = { Helm = "Cloth", Chest = "Cloth", Boots = "Cloth" },
	Tempest = { Chest = "Cloth", Boots = "Cloth" },
	Hollow = { Chest = "Leather", Boots = "Leather" },
	Lamplighter = { Chest = "Cloth", Gloves = "Leather", Boots = "Leather" },
}

-- how good a piece is, for "Wear the best": every stat against a typical roll
-- of that stat, so a big number of a cheap stat doesn't win
function Gear.score(item): number
	local n = 0
	for _, st in Gear.statsOf(item) do
		local def = Gear.STATS[st.s]
		if def then n += st.v / ((def.lo + def.hi) / 2) end
	end
	return n
end

-- safe to melt down in bulk: plain, never upgraded, and not one of `worn` ids
function Gear.isSpare(item, worn: { [string]: any }): boolean
	return (item.rarity == "Common" or item.rarity == "Uncommon") and (item.plus or 0) == 0
		and not item.unique and not item.set and not worn[item.id]
end

-- the GearLook string for a hero in just their own outfit
function Gear.outfitLook(classId: string): string
	local parts = {}
	for slot, look in Gear.OUTFITS[classId] or {} do
		table.insert(parts, ("%s=%s:Class:"):format(slot, look))
	end
	return table.concat(parts, ";")
end

return Gear
