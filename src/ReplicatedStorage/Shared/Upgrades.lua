--!strict
-- Upgrades (a.k.a. Boons)
-- The roguelike progression pool. On every level-up the player is offered a few
-- random upgrades (weighted by rarity) and picks one. Each Apply mutates the
-- RunState's Modifiers table, which CombatService reads when resolving hits.
--
-- RunState.Modifiers shape (all start at the neutral value):
--   DamageMult, MaxHealthMult, MoveSpeedMult, AttackSpeedMult  -> 1
--   CritChanceAdd, CritMultAdd, ArmorAdd, Lifesteal            -> 0
--   ProjectilesAdd, PierceAdd, ExplodeOnKillChance             -> 0
--   ThornsPct, DodgeChance, XPMult, GoldMult                   -> see defaults

export type RunState = any

export type Upgrade = {
	Id: string,
	Name: string,
	Description: string,
	Rarity: string,        -- weights below
	MaxStacks: number?,    -- nil = unlimited
	Apply: (run: RunState) -> (),
}

local RARITY_WEIGHT = {
	Common = 60,
	Uncommon = 30,
	Rare = 14,
	Epic = 6,
	Legendary = 2,
}

-- Every boon can be taken a limited number of times (its "level"), like a
-- spell's level in a survivor game: commons go to 5, legendaries are one-offs.
-- Balance budget per pick, in "+10% damage" units: Common 1, Uncommon 1.4,
-- Rare 2, Epic 2.8, Legendary 4 (or a unique effect).
local MAX_BY_RARITY = { Common = 5, Uncommon = 4, Rare = 3, Epic = 2, Legendary = 1 }

-- hard caps so no stack of boons breaks the game
local DODGE_CAP = 0.5
local DR_CAP = 0.6
local function addDodge(r, v) r.Modifiers.DodgeChance = math.min(DODGE_CAP, r.Modifiers.DodgeChance + v) end

-- heal the hero now by a share of max health (applied before stats re-derive,
-- which keeps the health ratio, so the heal carries over)
local function healNow(r, frac: number)
	local char = r.Player and r.Player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * frac) end
end

-- Stats: what one level gives, for the card's "now -> next" line.
--   { label, value, kind }  kind: "x" = compounding percent (1.15), "%" = added
--   percent (0.07), "+" = flat amount, "-%" = percent off (cooldown)
local Upgrades: { [string]: any } = {
	-- ===== Might: raw damage =====
	Sharpened = { Name = "Sharpened", Rarity = "Common", Icon = "sword",
		Description = "+15% damage.", Stats = { { "Damage", 1.15, "x" } },
		Apply = function(r) r.Modifiers.DamageMult *= 1.15 end },
	Brutality = { Name = "Brutality", Rarity = "Uncommon", Icon = "fist",
		Description = "+24% damage, but -5% move speed.", Stats = { { "Damage", 1.24, "x" }, { "Move speed", 0.95, "x" } },
		Apply = function(r) r.Modifiers.DamageMult *= 1.24; r.Modifiers.MoveSpeedMult *= 0.95 end },
	Overpower = { Name = "Overpower", Rarity = "Epic", Icon = "burst",
		Description = "+45% damage, but -10% max health.", Stats = { { "Damage", 1.45, "x" }, { "Max health", 0.9, "x" } },
		Apply = function(r) r.Modifiers.DamageMult *= 1.45; r.Modifiers.MaxHealthMult *= 0.9 end },
	GlassCannon = { Name = "Glass Cannon", Rarity = "Legendary", Icon = "cannon",
		Description = "+80% damage, but -40% max health.", Stats = { { "Damage", 1.8, "x" }, { "Max health", 0.6, "x" } },
		Apply = function(r) r.Modifiers.DamageMult *= 1.8; r.Modifiers.MaxHealthMult *= 0.6 end },
	Berserker = { Name = "Berserker", Rarity = "Legendary", Icon = "skull",
		Description = "Deal more damage the lower your health: up to +100% when nearly dead.",
		Apply = function(r) r.Modifiers.BerserkerActive = true end },
	Unstoppable = { Name = "Unstoppable", Rarity = "Legendary", Icon = "crown",
		Description = "+30% damage, +20% attack speed and +12% move speed.",
		Stats = { { "Damage", 1.3, "x" }, { "Attack speed", 1.2, "x" }, { "Move speed", 1.12, "x" } },
		Apply = function(r) r.Modifiers.DamageMult *= 1.3; r.Modifiers.AttackSpeedMult *= 1.2; r.Modifiers.MoveSpeedMult *= 1.12 end },

	-- ===== Guard: health and armour =====
	Vitality = { Name = "Vitality", Rarity = "Common", Icon = "heart",
		Description = "+20% max health.", Stats = { { "Max health", 1.2, "x" } },
		Apply = function(r) r.Modifiers.MaxHealthMult *= 1.2 end },
	Hardy = { Name = "Second Wind", Rarity = "Common", Icon = "heartplus",
		Description = "+10% max health, and heal 40% of it right now.", Stats = { { "Max health", 1.1, "x" } },
		Apply = function(r) r.Modifiers.MaxHealthMult *= 1.1; healNow(r, 0.4) end },
	Toughened = { Name = "Toughened", Rarity = "Common", Icon = "plate",
		Description = "+2 armor (each hit you take is 2 lower).", Stats = { { "Armor", 2, "+" } },
		Apply = function(r) r.Modifiers.ArmorAdd += 2 end },
	IronSkin = { Name = "Iron Skin", Rarity = "Uncommon", Icon = "shield",
		Description = "+3 armor and +6% max health.", Stats = { { "Armor", 3, "+" }, { "Max health", 1.06, "x" } },
		Apply = function(r) r.Modifiers.ArmorAdd += 3; r.Modifiers.MaxHealthMult *= 1.06 end },
	Spikes = { Name = "Spiked Hide", Rarity = "Uncommon", Icon = "spikes",
		Description = "Reflect 15% of damage taken, and +1 armor.", Stats = { { "Thorns", 0.15, "%" }, { "Armor", 1, "+" } },
		Apply = function(r) r.Modifiers.ThornsPct += 0.15; r.Modifiers.ArmorAdd += 1 end },
	Thorns = { Name = "Thorns", Rarity = "Rare", Icon = "thorns",
		Description = "Reflect 30% of damage taken back at the attacker.", Stats = { { "Thorns", 0.3, "%" } },
		Apply = function(r) r.Modifiers.ThornsPct += 0.30 end },
	Juggernaut = { Name = "Juggernaut", Rarity = "Rare", Icon = "helm",
		Description = "+35% max health and +2 armor.", Stats = { { "Max health", 1.35, "x" }, { "Armor", 2, "+" } },
		Apply = function(r) r.Modifiers.MaxHealthMult *= 1.35; r.Modifiers.ArmorAdd += 2 end },
	Warding = { Name = "Warding", Rarity = "Rare", Icon = "ward",
		Description = "Take 10% less damage from everything.", Stats = { { "Damage taken", 0.10, "-%" } },
		Apply = function(r) r.Modifiers.DamageReductionPct = math.min(DR_CAP, (r.Modifiers.DamageReductionPct or 0) + 0.10) end },
	Bulwark = { Name = "Bulwark", Rarity = "Legendary", Icon = "tower",
		Description = "+60% max health, +4 armor and reflect 20% of damage taken.",
		Stats = { { "Max health", 1.6, "x" }, { "Armor", 4, "+" }, { "Thorns", 0.2, "%" } },
		Apply = function(r) r.Modifiers.MaxHealthMult *= 1.6; r.Modifiers.ArmorAdd += 4; r.Modifiers.ThornsPct += 0.20 end },

	-- ===== Swift: speed and dodging =====
	Swift = { Name = "Swift Feet", Rarity = "Common", Icon = "boot",
		Description = "+10% move speed and +3% dodge chance.", Stats = { { "Move speed", 1.1, "x" }, { "Dodge", 0.03, "%" } },
		Apply = function(r) r.Modifiers.MoveSpeedMult *= 1.1; addDodge(r, 0.03) end },
	Frenzy = { Name = "Frenzy", Rarity = "Common", Icon = "twin",
		Description = "+12% attack speed.", Stats = { { "Attack speed", 1.12, "x" } },
		Apply = function(r) r.Modifiers.AttackSpeedMult *= 1.12 end },
	Adrenaline = { Name = "Adrenaline", Rarity = "Uncommon", Icon = "bolt",
		Description = "+16% attack speed and +6% move speed.", Stats = { { "Attack speed", 1.16, "x" }, { "Move speed", 1.06, "x" } },
		Apply = function(r) r.Modifiers.AttackSpeedMult *= 1.16; r.Modifiers.MoveSpeedMult *= 1.06 end },
	Evasion = { Name = "Evasion", Rarity = "Rare", Icon = "wing",
		Description = "+10% chance to dodge an attack entirely (max 50%).", Stats = { { "Dodge", 0.10, "%" } },
		Apply = function(r) addDodge(r, 0.10) end },
	Momentum = { Name = "Momentum", Rarity = "Rare", Icon = "dash",
		Description = "+15% move speed and +15% attack speed.", Stats = { { "Move speed", 1.15, "x" }, { "Attack speed", 1.15, "x" } },
		Apply = function(r) r.Modifiers.MoveSpeedMult *= 1.15; r.Modifiers.AttackSpeedMult *= 1.15 end },
	Phantom = { Name = "Phantom", Rarity = "Epic", Icon = "ghost",
		Description = "+14% dodge chance and +10% move speed.", Stats = { { "Dodge", 0.14, "%" }, { "Move speed", 1.1, "x" } },
		Apply = function(r) addDodge(r, 0.14); r.Modifiers.MoveSpeedMult *= 1.1 end },

	-- ===== Precision: critical hits =====
	KeenEye = { Name = "Keen Eye", Rarity = "Common", Icon = "eye",
		Description = "+7% critical hit chance.", Stats = { { "Crit chance", 0.07, "%" } },
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.07 end },
	DeadlyAim = { Name = "Deadly Aim", Rarity = "Uncommon", Icon = "target",
		Description = "+10% critical hit chance.", Stats = { { "Crit chance", 0.10, "%" } },
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.10 end },
	HeavyHits = { Name = "Heavy Hits", Rarity = "Uncommon", Icon = "hammer",
		Description = "Critical hits deal +50% more damage.", Stats = { { "Crit damage", 0.5, "%" } },
		Apply = function(r) r.Modifiers.CritMultAdd += 0.5 end },
	Executioner = { Name = "Executioner", Rarity = "Uncommon", Icon = "axe",
		Description = "+40% damage to enemies below 35% health.", Stats = { { "Finisher damage", 0.4, "%" } },
		Apply = function(r) r.Modifiers.ExecuteBonus = (r.Modifiers.ExecuteBonus or 0) + 0.4 end },
	Assassin = { Name = "Assassin", Rarity = "Epic", Icon = "dagger",
		Description = "+12% crit chance and crits deal +60% more damage.", Stats = { { "Crit chance", 0.12, "%" }, { "Crit damage", 0.6, "%" } },
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.12; r.Modifiers.CritMultAdd += 0.6 end },
	ApexPredator = { Name = "Apex Predator", Rarity = "Legendary", Icon = "claw",
		Description = "+15% crit chance, crits deal +75% more damage, and 5% lifesteal.",
		Stats = { { "Crit chance", 0.15, "%" }, { "Crit damage", 0.75, "%" }, { "Lifesteal", 0.05, "%" } },
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.15; r.Modifiers.CritMultAdd += 0.75; r.Modifiers.Lifesteal += 0.05 end },

	-- ===== Blood: healing from damage and kills =====
	Bloodthirst = { Name = "Bloodthirst", Rarity = "Common", Icon = "drop",
		Description = "Heal for 3% of the damage you deal.", Stats = { { "Lifesteal", 0.03, "%" } },
		Apply = function(r) r.Modifiers.Lifesteal += 0.03 end },
	Feast = { Name = "Feast", Rarity = "Common", Icon = "fang",
		Description = "Every kill heals 1.5% of your max health.", Stats = { { "Heal per kill", 0.015, "%" } },
		Apply = function(r) r.Modifiers.KillHealPct = (r.Modifiers.KillHealPct or 0) + 0.015 end },
	Vampiric = { Name = "Vampiric", Rarity = "Uncommon", Icon = "bat",
		Description = "Heal for 5% of the damage you deal.", Stats = { { "Lifesteal", 0.05, "%" } },
		Apply = function(r) r.Modifiers.Lifesteal += 0.05 end },
	Lifeblood = { Name = "Lifeblood", Rarity = "Uncommon", Icon = "chalice",
		Description = "4% lifesteal and +10% max health.", Stats = { { "Lifesteal", 0.04, "%" }, { "Max health", 1.1, "x" } },
		Apply = function(r) r.Modifiers.Lifesteal += 0.04; r.Modifiers.MaxHealthMult *= 1.1 end },
	Bloodlust = { Name = "Bloodlust", Rarity = "Epic", Icon = "heartdrop",
		Description = "7% lifesteal and +20% attack speed.", Stats = { { "Lifesteal", 0.07, "%" }, { "Attack speed", 1.2, "x" } },
		Apply = function(r) r.Modifiers.Lifesteal += 0.07; r.Modifiers.AttackSpeedMult *= 1.2 end },

	-- ===== Arcane: your class ability =====
	Insight = { Name = "Insight", Rarity = "Common", Icon = "rune",
		Description = "+15% ability damage.", Stats = { { "Ability damage", 1.15, "x" } },
		Apply = function(r) r.Modifiers.AbilityDamageMult *= 1.15 end },
	ManaFont = { Name = "Mana Font", Rarity = "Common", Icon = "orb",
		Description = "+30 maximum mana.", Stats = { { "Max mana", 30, "+" } },
		Apply = function(r) r.Modifiers.MaxManaAdd += 30 end },
	Spellpower = { Name = "Spellpower", Rarity = "Uncommon", Icon = "star",
		Description = "+25% ability damage.", Stats = { { "Ability damage", 1.25, "x" } },
		Apply = function(r) r.Modifiers.AbilityDamageMult *= 1.25 end },
	Quickcast = { Name = "Quickcast", Rarity = "Uncommon", Icon = "hourglass",
		Description = "Ability cooldown -12%.", Stats = { { "Cooldown", 0.12, "-x" } },
		Apply = function(r) r.Modifiers.AbilityCooldownMult = (r.Modifiers.AbilityCooldownMult or 1) * 0.88 end },
	Archmage = { Name = "Archmage", Rarity = "Rare", Icon = "staff",
		Description = "+40% ability damage and +30 max mana.", Stats = { { "Ability damage", 1.4, "x" }, { "Max mana", 30, "+" } },
		Apply = function(r) r.Modifiers.AbilityDamageMult *= 1.4; r.Modifiers.MaxManaAdd += 30 end },
	SorcerersPact = { Name = "Sorcerer's Pact", Rarity = "Epic", Icon = "book",
		Description = "+60% ability damage and +40 mana, but -10% max health.",
		Stats = { { "Ability damage", 1.6, "x" }, { "Max mana", 40, "+" }, { "Max health", 0.9, "x" } },
		Apply = function(r) r.Modifiers.AbilityDamageMult *= 1.6; r.Modifiers.MaxManaAdd += 40; r.Modifiers.MaxHealthMult *= 0.9 end },

	-- ===== Fortune: gold, XP and choices =====
	Greed = { Name = "Greed", Rarity = "Common", Icon = "coin",
		Description = "+25% gold gained.", Stats = { { "Gold", 1.25, "x" } },
		Apply = function(r) r.Modifiers.GoldMult *= 1.25 end },
	Fortune = { Name = "Lucky Charm", Rarity = "Common", Icon = "clover",
		Description = "+12% gold and +12% XP gained.", Stats = { { "Gold", 1.12, "x" }, { "XP", 1.12, "x" } },
		Apply = function(r) r.Modifiers.GoldMult *= 1.12; r.Modifiers.XPMult *= 1.12 end },
	Scholar = { Name = "Scholar", Rarity = "Uncommon", Icon = "scroll",
		Description = "+30% XP gained (more level-ups, more boons).", Stats = { { "XP", 1.3, "x" } },
		Apply = function(r) r.Modifiers.XPMult *= 1.3 end },
	Serendipity = { Name = "Serendipity", Rarity = "Uncommon", Icon = "dice", MaxStacks = 2,
		Description = "+2 boon rerolls and +10% gold.", Stats = { { "Rerolls", 2, "+" }, { "Gold", 1.1, "x" } },
		Apply = function(r) r.Rerolls = (r.Rerolls or 0) + 2; r.Modifiers.GoldMult *= 1.10 end },
	Avarice = { Name = "Avarice", Rarity = "Legendary", Icon = "chest",
		Description = "+60% gold, +40% XP, and one more boon to choose from on every level-up.",
		Stats = { { "Gold", 1.6, "x" }, { "XP", 1.4, "x" }, { "Boon choices", 1, "+" } },
		Apply = function(r)
			r.Modifiers.GoldMult *= 1.6; r.Modifiers.XPMult *= 1.4
			r.Modifiers.ExtraChoices = (r.Modifiers.ExtraChoices or 0) + 1
		end },

	-- ===== Volley: projectiles (offered only with a ranged weapon) =====
	Piercing = { Name = "Piercing Rounds", Rarity = "Uncommon", Icon = "arrow", RangedOnly = true,
		Description = "Projectiles pass through +2 more enemies.", Stats = { { "Pierce", 2, "+" } },
		Apply = function(r) r.Modifiers.PierceAdd += 2 end },
	Multishot = { Name = "Multishot", Rarity = "Rare", Icon = "arrows", MaxStacks = 2, RangedOnly = true,
		Description = "Fire +1 extra projectile with every shot.", Stats = { { "Projectiles", 1, "+" } },
		Apply = function(r) r.Modifiers.ProjectilesAdd += 1 end },
	Volley = { Name = "Volley", Rarity = "Rare", Icon = "quiver", MaxStacks = 1, RangedOnly = true,
		Description = "+1 projectile and +1 pierce.", Stats = { { "Projectiles", 1, "+" }, { "Pierce", 1, "+" } },
		Apply = function(r) r.Modifiers.ProjectilesAdd += 1; r.Modifiers.PierceAdd += 1 end },
	Detonate = { Name = "Detonate", Rarity = "Epic", Icon = "bomb",
		Description = "Enemies have a 30% chance to explode when they die, hurting those nearby.", Stats = { { "Explode chance", 0.3, "%" } },
		Apply = function(r) r.Modifiers.ExplodeOnKillChance = math.min(1, r.Modifiers.ExplodeOnKillChance + 0.30) end },
}
for id, up in Upgrades do
	up.Id = id
	up.MaxStacks = up.MaxStacks or MAX_BY_RARITY[up.Rarity] or 3
end

-- ===== build tags =====
-- Every boon belongs to one tag. Holding 3 boons of a tag unlocks its set bonus
-- and 6 unlocks it again (the bonus applies twice), so a run is pushed toward a
-- build rather than a pile of unrelated stats.
local TAG_OF: { [string]: string } = {
	Sharpened = "Might", Overpower = "Might", GlassCannon = "Might", Brutality = "Might",
	Berserker = "Might", Unstoppable = "Might",
	Vitality = "Guard", IronSkin = "Guard", Thorns = "Guard", Toughened = "Guard",
	Juggernaut = "Guard", Spikes = "Guard", Bulwark = "Guard", Hardy = "Guard", Warding = "Guard",
	Swift = "Swift", Frenzy = "Swift", Evasion = "Swift", Adrenaline = "Swift",
	Phantom = "Swift", Momentum = "Swift",
	DeadlyAim = "Precision", HeavyHits = "Precision", KeenEye = "Precision",
	Executioner = "Precision", Assassin = "Precision", ApexPredator = "Precision",
	Vampiric = "Blood", Bloodthirst = "Blood", Lifeblood = "Blood", Bloodlust = "Blood", Feast = "Blood",
	Insight = "Arcane", ManaFont = "Arcane", Spellpower = "Arcane", Archmage = "Arcane",
	SorcerersPact = "Arcane", Quickcast = "Arcane",
	Greed = "Fortune", Fortune = "Fortune", Scholar = "Fortune", Avarice = "Fortune", Serendipity = "Fortune",
	Multishot = "Volley", Piercing = "Volley", Volley = "Volley", Detonate = "Volley",
}
for id, up in Upgrades do
	if type(up) == "table" and up.Id then
		(up :: any).Tag = TAG_OF[id] or "Might"
	end
end

export type SetBonus = {
	Tag: string,
	Name: string,
	Color: Color3,
	Description: string,
	Apply: (run: RunState) -> (),
}

Upgrades.SET_THRESHOLDS = { 3, 6 }

Upgrades.Sets = {
	Might = {
		Tag = "Might", Name = "Warlord", Color = Color3.fromRGB(232, 96, 72),
		Description = "+20% damage.",
		Apply = function(r) r.Modifiers.DamageMult *= 1.20 end,
	},
	Guard = {
		Tag = "Guard", Name = "Bastion", Color = Color3.fromRGB(150, 170, 196),
		Description = "+4 armor and +10% max health.",
		Apply = function(r)
			r.Modifiers.ArmorAdd += 4
			r.Modifiers.MaxHealthMult *= 1.10
		end,
	},
	Swift = {
		Tag = "Swift", Name = "Quicksilver", Color = Color3.fromRGB(120, 214, 232),
		Description = "+10% dodge chance and +10% move speed.",
		Apply = function(r)
			r.Modifiers.DodgeChance = math.min(0.75, r.Modifiers.DodgeChance + 0.10)
			r.Modifiers.MoveSpeedMult *= 1.10
		end,
	},
	Precision = {
		Tag = "Precision", Name = "Deadeye", Color = Color3.fromRGB(246, 206, 96),
		Description = "+5% crit chance and +0.5 crit damage.",
		Apply = function(r)
			r.Modifiers.CritChanceAdd += 0.05
			r.Modifiers.CritMultAdd += 0.5
		end,
	},
	Blood = {
		Tag = "Blood", Name = "Sanguine", Color = Color3.fromRGB(200, 40, 70),
		Description = "Every kill heals 3% of your max health.",
		Apply = function(r) r.Modifiers.KillHealPct = (r.Modifiers.KillHealPct or 0) + 0.03 end,
	},
	Arcane = {
		Tag = "Arcane", Name = "Archon", Color = Color3.fromRGB(170, 120, 255),
		Description = "Ability cooldown -25%.",
		Apply = function(r) r.Modifiers.AbilityCooldownMult = (r.Modifiers.AbilityCooldownMult or 1) * 0.75 end,
	},
	Fortune = {
		Tag = "Fortune", Name = "Midas", Color = Color3.fromRGB(255, 200, 80),
		Description = "+1 boon choice on every level-up and +20% gold.",
		Apply = function(r)
			r.Modifiers.ExtraChoices = (r.Modifiers.ExtraChoices or 0) + 1
			r.Modifiers.GoldMult *= 1.20
		end,
	},
	Volley = {
		Tag = "Volley", Name = "Barrage", Color = Color3.fromRGB(120, 220, 140),
		Description = "+1 projectile and +1 pierce.",
		Apply = function(r)
			r.Modifiers.ProjectilesAdd += 1
			r.Modifiers.PierceAdd += 1
		end,
	},
} :: { [string]: SetBonus }

function Upgrades.tagOf(id: string): string
	return TAG_OF[id] or "Might"
end

-- how many boons of each tag the run holds
function Upgrades.tagCounts(stacksById: { [string]: number }): { [string]: number }
	local counts = {}
	for id, n in stacksById do
		local tag = TAG_OF[id]
		if tag then counts[tag] = (counts[tag] or 0) + n end
	end
	return counts
end

-- the next set threshold above `count`, or nil once every tier is unlocked
function Upgrades.nextThreshold(count: number): number?
	for _, t in Upgrades.SET_THRESHOLDS do
		if count < t then return t end
	end
	return nil
end

local RARITY_RANK = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 }
function Upgrades.rarityRank(rarity: string): number
	return RARITY_RANK[rarity] or 1
end

-- Returns a list of {value=Upgrade, weight=number} suitable for RNG:Weighted,
-- excluding upgrades the run has already maxed out. Boons of tags the run is
-- already building are weighted up, so builds come together. `minRank` keeps
-- only boons of at least that rarity rank.
-- `weaponType` ("Melee", "Ranged", "AoE"): projectile boons are only offered
-- to a ranged weapon, so nobody is handed a boon that does nothing.
function Upgrades.weightedPool(stacksById: { [string]: number }, minRank: number?, weaponType: string?): { { value: Upgrade, weight: number } }
	local tags = Upgrades.tagCounts(stacksById)
	local entries = {}
	for id, up in Upgrades do
		if type(up) ~= "table" or not up.Id then continue end
		local stacks = stacksById[id] or 0
		if up.MaxStacks and stacks >= up.MaxStacks then continue end
		if up.RangedOnly and weaponType ~= "Ranged" then continue end
		if minRank and (RARITY_RANK[up.Rarity] or 1) < minRank then continue end
		local w = RARITY_WEIGHT[up.Rarity] or 10
		if (tags[TAG_OF[id] or ""] or 0) > 0 then w *= 1.6 end
		table.insert(entries, { value = up, weight = w })
	end
	return entries
end

-- One stat line at a level: kind "x" compounds (1.15 -> +15%, +32%...),
-- "%" adds percent points, "+" adds a flat amount, "-x" compounds a cut.
local function fmtPct(v: number): string
	local n = math.floor(v * 1000 + 0.5) / 10
	local s = n == math.floor(n) and tostring(math.floor(n)) or string.format("%.1f", n)
	return (n >= 0 and "+" or "") .. s .. "%"
end
function Upgrades.statAt(stat, level: number): string
	local v, kind = stat[2], stat[3]
	if level <= 0 then return "—" end
	if kind == "x" then return fmtPct(v ^ level - 1)
	elseif kind == "-x" then return "-" .. math.floor((1 - (1 - v) ^ level) * 100 + 0.5) .. "%"
	elseif kind == "-%" then return "-" .. math.floor(v * level * 100 + 0.5) .. "%"
	elseif kind == "%" then return fmtPct(v * level)
	else
		local n = v * level
		return "+" .. (n == math.floor(n) and tostring(n) or string.format("%.1f", n))
	end
end

return Upgrades
