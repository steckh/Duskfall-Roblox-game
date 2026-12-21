--!strict
-- Upgrades (a.k.a. Boons)
-- Every boon is unique: once taken it leaves the pool. Boons belong to SETS of
-- four, one of each rarity (Common, Uncommon, Rare, Epic); holding all four
-- completes the set and grants its set bonus on top. Legendary boons belong to
-- no set: they are one-offs. When everything has been taken, level-ups offer
-- repeatable fallback picks (gold or healing) instead.
--
-- Each Apply mutates the run's Modifiers table (see RunManager.neutralModifiers),
-- which CombatService and RunManager read.

export type RunState = any

export type Upgrade = {
	Id: string,
	Name: string,
	Description: string,
	Rarity: string,
	Tag: string?,          -- the set it belongs to (nil for Legendaries and fallbacks)
	Icon: string?,
	Stats: { any }?,
	RangedOnly: boolean?,
	Filler: boolean?,      -- repeatable fallback, offered only when the pool runs dry
	MaxStacks: number?,
	Apply: (run: RunState) -> (),
}

local RARITY_WEIGHT = { Common = 60, Uncommon = 30, Rare = 14, Epic = 7, Legendary = 2.5 }
local RARITY_RANK = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 }

-- hard caps so no combination breaks the game
local DODGE_CAP = 0.5
local DR_CAP = 0.6
local function addDodge(r, v) r.Modifiers.DodgeChance = math.min(DODGE_CAP, r.Modifiers.DodgeChance + v) end
local function healNow(r, frac: number)
	local char = r.Player and r.Player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * frac) end
end

-- Stats: { label, value, kind } for the card's stat lines.
--   kind "x" = percent multiplier (1.15 = +15%), "%" = added percent (0.07),
--   "+" = flat amount, "-x" = percent cut (0.12 = -12%), "-%" = less damage taken
local Upgrades: { [string]: any } = {
	-- ===== Might · Warlord: raw damage =====
	Sharpened = { Tag = "Might", Rarity = "Common", Name = "Sharpened", Icon = "sword",
		Description = "+15% damage.", Stats = { { "Damage", 1.15, "x" } },
		Apply = function(r) r.Modifiers.DamageMult += 0.15 end },
	Brutality = { Tag = "Might", Rarity = "Uncommon", Name = "Brutality", Icon = "fist",
		Description = "+25% damage, but -5% move speed.", Stats = { { "Damage", 1.25, "x" }, { "Move speed", 0.95, "x" } },
		Apply = function(r) r.Modifiers.DamageMult += 0.25; r.Modifiers.MoveSpeedMult *= 0.95 end },
	Warcry = { Tag = "Might", Rarity = "Rare", Name = "Warcry", Icon = "burst",
		Description = "+22% damage and +10% attack speed.", Stats = { { "Damage", 1.22, "x" }, { "Attack speed", 1.1, "x" } },
		Apply = function(r) r.Modifiers.DamageMult += 0.22; r.Modifiers.AttackSpeedMult *= 1.1 end },
	Overpower = { Tag = "Might", Rarity = "Epic", Name = "Overpower", Icon = "hammer",
		Description = "+45% damage, but -10% max health.", Stats = { { "Damage", 1.45, "x" }, { "Max health", 0.9, "x" } },
		Apply = function(r) r.Modifiers.DamageMult += 0.45; r.Modifiers.MaxHealthMult *= 0.9 end },

	-- ===== Guard · Bastion: health and armour =====
	Vitality = { Tag = "Guard", Rarity = "Common", Name = "Vitality", Icon = "heart",
		Description = "+20% max health.", Stats = { { "Max health", 1.2, "x" } },
		Apply = function(r) r.Modifiers.MaxHealthMult *= 1.2 end },
	IronSkin = { Tag = "Guard", Rarity = "Uncommon", Name = "Iron Skin", Icon = "shield",
		Description = "+3 armor and +8% max health.", Stats = { { "Armor", 3, "+" }, { "Max health", 1.08, "x" } },
		Apply = function(r) r.Modifiers.ArmorAdd += 3; r.Modifiers.MaxHealthMult *= 1.08 end },
	Juggernaut = { Tag = "Guard", Rarity = "Rare", Name = "Juggernaut", Icon = "helm",
		Description = "+35% max health and +2 armor.", Stats = { { "Max health", 1.35, "x" }, { "Armor", 2, "+" } },
		Apply = function(r) r.Modifiers.MaxHealthMult *= 1.35; r.Modifiers.ArmorAdd += 2 end },
	Warding = { Tag = "Guard", Rarity = "Epic", Name = "Warding", Icon = "ward",
		Description = "Take 15% less damage from everything.", Stats = { { "Damage taken", 0.15, "-%" } },
		Apply = function(r) r.Modifiers.DamageReductionPct = math.min(DR_CAP, (r.Modifiers.DamageReductionPct or 0) + 0.15) end },

	-- ===== Swift · Quicksilver: speed and dodging =====
	Swift = { Tag = "Swift", Rarity = "Common", Name = "Swift Feet", Icon = "boot",
		Description = "+10% move speed and +3% dodge chance.", Stats = { { "Move speed", 1.1, "x" }, { "Dodge", 0.03, "%" } },
		Apply = function(r) r.Modifiers.MoveSpeedMult *= 1.1; addDodge(r, 0.03) end },
	Adrenaline = { Tag = "Swift", Rarity = "Uncommon", Name = "Adrenaline", Icon = "bolt",
		Description = "+16% attack speed and +6% move speed.", Stats = { { "Attack speed", 1.16, "x" }, { "Move speed", 1.06, "x" } },
		Apply = function(r) r.Modifiers.AttackSpeedMult *= 1.16; r.Modifiers.MoveSpeedMult *= 1.06 end },
	Momentum = { Tag = "Swift", Rarity = "Rare", Name = "Momentum", Icon = "dash",
		Description = "+15% move speed and +18% attack speed.", Stats = { { "Move speed", 1.15, "x" }, { "Attack speed", 1.18, "x" } },
		Apply = function(r) r.Modifiers.MoveSpeedMult *= 1.15; r.Modifiers.AttackSpeedMult *= 1.18 end },
	Phantom = { Tag = "Swift", Rarity = "Epic", Name = "Phantom", Icon = "ghost",
		Description = "+18% dodge chance and +10% move speed (dodge caps at 50%).", Stats = { { "Dodge", 0.18, "%" }, { "Move speed", 1.1, "x" } },
		Apply = function(r) addDodge(r, 0.18); r.Modifiers.MoveSpeedMult *= 1.1 end },

	-- ===== Precision · Deadeye: critical hits =====
	KeenEye = { Tag = "Precision", Rarity = "Common", Name = "Keen Eye", Icon = "eye",
		Description = "+8% critical hit chance.", Stats = { { "Crit chance", 0.08, "%" } },
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.08 end },
	HeavyHits = { Tag = "Precision", Rarity = "Uncommon", Name = "Heavy Hits", Icon = "target",
		Description = "Critical hits deal +50% more damage.", Stats = { { "Crit damage", 0.5, "%" } },
		Apply = function(r) r.Modifiers.CritMultAdd += 0.5 end },
	Executioner = { Tag = "Precision", Rarity = "Rare", Name = "Executioner", Icon = "axe",
		Description = "+50% damage to enemies below 35% health.", Stats = { { "Finisher damage", 0.5, "%" } },
		Apply = function(r) r.Modifiers.ExecuteBonus = (r.Modifiers.ExecuteBonus or 0) + 0.5 end },
	Assassin = { Tag = "Precision", Rarity = "Epic", Name = "Assassin", Icon = "dagger",
		Description = "+12% crit chance and crits deal +60% more damage.", Stats = { { "Crit chance", 0.12, "%" }, { "Crit damage", 0.6, "%" } },
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.12; r.Modifiers.CritMultAdd += 0.6 end },

	-- ===== Blood · Sanguine: healing from damage and kills =====
	Bloodthirst = { Tag = "Blood", Rarity = "Common", Name = "Bloodthirst", Icon = "drop",
		Description = "Heal for 3% of the damage you deal (lifesteal caps at 8%).", Stats = { { "Lifesteal", 0.03, "%" } },
		Apply = function(r) r.Modifiers.Lifesteal += 0.03 end },
	Feast = { Tag = "Blood", Rarity = "Uncommon", Name = "Feast", Icon = "fang",
		Description = "Every kill heals 2% of your max health.", Stats = { { "Heal per kill", 0.02, "%" } },
		Apply = function(r) r.Modifiers.KillHealPct = (r.Modifiers.KillHealPct or 0) + 0.02 end },
	Lifeblood = { Tag = "Blood", Rarity = "Rare", Name = "Lifeblood", Icon = "chalice",
		Description = "+4% lifesteal (caps at 8%) and +12% max health.", Stats = { { "Lifesteal", 0.04, "%" }, { "Max health", 1.12, "x" } },
		Apply = function(r) r.Modifiers.Lifesteal += 0.04; r.Modifiers.MaxHealthMult *= 1.12 end },
	Bloodlust = { Tag = "Blood", Rarity = "Epic", Name = "Bloodlust", Icon = "heartdrop",
		Description = "+4% lifesteal (caps at 8%) and +22% attack speed.", Stats = { { "Lifesteal", 0.04, "%" }, { "Attack speed", 1.22, "x" } },
		Apply = function(r) r.Modifiers.Lifesteal += 0.04; r.Modifiers.AttackSpeedMult *= 1.22 end },

	-- ===== Arcane · Archon: your class ability =====
	Insight = { Tag = "Arcane", Rarity = "Common", Name = "Insight", Icon = "rune",
		Description = "+18% ability damage.", Stats = { { "Ability damage", 1.18, "x" } },
		Apply = function(r) r.Modifiers.AbilityDamageMult *= 1.18 end },
	Quickcast = { Tag = "Arcane", Rarity = "Uncommon", Name = "Quickcast", Icon = "hourglass",
		Description = "Ability cooldown -15%.", Stats = { { "Cooldown", 0.15, "-x" } },
		Apply = function(r) r.Modifiers.AbilityCooldownMult = (r.Modifiers.AbilityCooldownMult or 1) * 0.85 end },
	Archmage = { Tag = "Arcane", Rarity = "Rare", Name = "Archmage", Icon = "staff",
		Description = "+40% ability damage and +30 max mana.", Stats = { { "Ability damage", 1.4, "x" }, { "Max mana", 30, "+" } },
		Apply = function(r) r.Modifiers.AbilityDamageMult *= 1.4; r.Modifiers.MaxManaAdd += 30 end },
	SorcerersPact = { Tag = "Arcane", Rarity = "Epic", Name = "Sorcerer's Pact", Icon = "book",
		Description = "+65% ability damage and +40 mana, but -10% max health.",
		Stats = { { "Ability damage", 1.65, "x" }, { "Max mana", 40, "+" }, { "Max health", 0.9, "x" } },
		Apply = function(r) r.Modifiers.AbilityDamageMult *= 1.65; r.Modifiers.MaxManaAdd += 40; r.Modifiers.MaxHealthMult *= 0.9 end },

	-- ===== Fortune · Midas: gold, XP and choices =====
	Greed = { Tag = "Fortune", Rarity = "Common", Name = "Greed", Icon = "coin",
		Description = "+25% gold gained.", Stats = { { "Gold", 1.25, "x" } },
		Apply = function(r) r.Modifiers.GoldMult *= 1.25 end },
	Scholar = { Tag = "Fortune", Rarity = "Uncommon", Name = "Scholar", Icon = "scroll",
		Description = "+30% XP gained: more level-ups, more boons.", Stats = { { "XP", 1.3, "x" } },
		Apply = function(r) r.Modifiers.XPMult *= 1.3 end },
	Serendipity = { Tag = "Fortune", Rarity = "Rare", Name = "Serendipity", Icon = "dice",
		Description = "+3 boon rerolls and +15% gold.", Stats = { { "Rerolls", 3, "+" }, { "Gold", 1.15, "x" } },
		Apply = function(r) r.Rerolls = (r.Rerolls or 0) + 3; r.Modifiers.GoldMult *= 1.15 end },
	Fortune = { Tag = "Fortune", Rarity = "Epic", Name = "Lucky Star", Icon = "clover",
		Description = "+30% gold, +30% XP and +6% crit chance.", Stats = { { "Gold", 1.3, "x" }, { "XP", 1.3, "x" }, { "Crit chance", 0.06, "%" } },
		Apply = function(r) r.Modifiers.GoldMult *= 1.3; r.Modifiers.XPMult *= 1.3; r.Modifiers.CritChanceAdd += 0.06 end },

	-- ===== Volley · Barrage: projectiles (the first three need a ranged weapon) =====
	Piercing = { Tag = "Volley", Rarity = "Common", Name = "Piercing Rounds", Icon = "arrow", RangedOnly = true,
		Description = "Projectiles pass through +2 more enemies.", Stats = { { "Pierce", 2, "+" } },
		Apply = function(r) r.Modifiers.PierceAdd += 2 end },
	Multishot = { Tag = "Volley", Rarity = "Uncommon", Name = "Multishot", Icon = "arrows", RangedOnly = true,
		Description = "Fire +1 extra projectile with every shot.", Stats = { { "Projectiles", 1, "+" } },
		Apply = function(r) r.Modifiers.ProjectilesAdd += 1 end },
	Volley = { Tag = "Volley", Rarity = "Rare", Name = "Volley", Icon = "quiver", RangedOnly = true,
		Description = "+1 projectile, +1 pierce and +10% damage.", Stats = { { "Projectiles", 1, "+" }, { "Pierce", 1, "+" }, { "Damage", 1.1, "x" } },
		Apply = function(r) r.Modifiers.ProjectilesAdd += 1; r.Modifiers.PierceAdd += 1; r.Modifiers.DamageMult += 0.1 end },
	Detonate = { Tag = "Volley", Rarity = "Epic", Name = "Detonate", Icon = "bomb",
		Description = "Enemies have a 35% chance to explode when they die, hurting those nearby.", Stats = { { "Explode chance", 0.35, "%" } },
		Apply = function(r) r.Modifiers.ExplodeOnKillChance = math.min(1, r.Modifiers.ExplodeOnKillChance + 0.35) end },

	-- ===== Thorns · Briarheart: hurt what hurts you =====
	Spikes = { Tag = "Thorns", Rarity = "Common", Name = "Spiked Hide", Icon = "spikes",
		Description = "Reflect 15% of damage taken, and +1 armor.", Stats = { { "Thorns", 0.15, "%" }, { "Armor", 1, "+" } },
		Apply = function(r) r.Modifiers.ThornsPct += 0.15; r.Modifiers.ArmorAdd += 1 end },
	Toughened = { Tag = "Thorns", Rarity = "Uncommon", Name = "Toughened", Icon = "plate",
		Description = "+3 armor and reflect 10% of damage taken.", Stats = { { "Armor", 3, "+" }, { "Thorns", 0.1, "%" } },
		Apply = function(r) r.Modifiers.ArmorAdd += 3; r.Modifiers.ThornsPct += 0.10 end },
	Thorns = { Tag = "Thorns", Rarity = "Rare", Name = "Thorns", Icon = "thorns",
		Description = "Reflect 35% of damage taken back at the attacker (reflection caps at 75%).", Stats = { { "Thorns", 0.35, "%" } },
		Apply = function(r) r.Modifiers.ThornsPct += 0.35 end },
	IronMaiden = { Tag = "Thorns", Rarity = "Epic", Name = "Iron Maiden", Icon = "tower",
		Description = "Reflect 40% of damage taken, +3 armor and +15% max health.",
		Stats = { { "Thorns", 0.4, "%" }, { "Armor", 3, "+" }, { "Max health", 1.15, "x" } },
		Apply = function(r) r.Modifiers.ThornsPct += 0.40; r.Modifiers.ArmorAdd += 3; r.Modifiers.MaxHealthMult *= 1.15 end },

	-- ===== Elements: status on any weapon =====
	Kindling = { Tag = "Elements", Rarity = "Common", Name = "Kindling", Icon = "flask",
		Description = "15% chance on hit to set the foe burning (40% of the hit over 2.5s).", Stats = { { "Burn chance", 0.15, "%" } },
		Apply = function(r) r.Modifiers.BurnChance = (r.Modifiers.BurnChance or 0) + 0.15 end },
	Frostbite = { Tag = "Elements", Rarity = "Uncommon", Name = "Frostbite", Icon = "gem",
		Description = "20% chance on hit to chill the foe (30% slower for 2s).", Stats = { { "Chill chance", 0.2, "%" } },
		Apply = function(r) r.Modifiers.ChillChance = (r.Modifiers.ChillChance or 0) + 0.2 end },
	Static = { Tag = "Elements", Rarity = "Rare", Name = "Static", Icon = "bolt",
		Description = "12% chance on hit for lightning to arc to 2 more foes.", Stats = { { "Arc chance", 0.12, "%" } },
		Apply = function(r) r.Modifiers.ChainChance = (r.Modifiers.ChainChance or 0) + 0.12 end },
	Wildfire = { Tag = "Elements", Rarity = "Epic", Name = "Wildfire", Icon = "burst",
		Description = "+15% burn chance, and burning foes take 20% more damage.",
		Stats = { { "Burn chance", 0.15, "%" }, { "Vs burning", 1.2, "x" } },
		Apply = function(r)
			r.Modifiers.BurnChance = (r.Modifiers.BurnChance or 0) + 0.15
			r.Modifiers.BurnVuln = (r.Modifiers.BurnVuln or 0) + 0.2
		end },

	-- ===== Legendary one-offs: no set =====
	GlassCannon = { Rarity = "Legendary", Name = "Glass Cannon", Icon = "cannon",
		Description = "+80% damage, but -40% max health.", Stats = { { "Damage", 1.8, "x" }, { "Max health", 0.6, "x" } },
		Apply = function(r) r.Modifiers.DamageMult += 0.8; r.Modifiers.MaxHealthMult *= 0.6 end },
	Berserker = { Rarity = "Legendary", Name = "Berserker", Icon = "skull",
		Description = "Deal more damage the lower your health: up to +100% when nearly dead.",
		Apply = function(r) r.Modifiers.BerserkerActive = true end },
	Unstoppable = { Rarity = "Legendary", Name = "Unstoppable", Icon = "crown",
		Description = "+30% damage, +20% attack speed and +12% move speed.",
		Stats = { { "Damage", 1.3, "x" }, { "Attack speed", 1.2, "x" }, { "Move speed", 1.12, "x" } },
		Apply = function(r) r.Modifiers.DamageMult += 0.3; r.Modifiers.AttackSpeedMult *= 1.2; r.Modifiers.MoveSpeedMult *= 1.12 end },
	Bulwark = { Rarity = "Legendary", Name = "Bulwark", Icon = "shield",
		Description = "+60% max health, +4 armor and reflect 20% of damage taken.",
		Stats = { { "Max health", 1.6, "x" }, { "Armor", 4, "+" }, { "Thorns", 0.2, "%" } },
		Apply = function(r) r.Modifiers.MaxHealthMult *= 1.6; r.Modifiers.ArmorAdd += 4; r.Modifiers.ThornsPct += 0.20 end },
	ApexPredator = { Rarity = "Legendary", Name = "Apex Predator", Icon = "claw",
		Description = "+15% crit chance, crits deal +75% more damage, and 5% lifesteal (caps at 8%).",
		Stats = { { "Crit chance", 0.15, "%" }, { "Crit damage", 0.75, "%" }, { "Lifesteal", 0.05, "%" } },
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.15; r.Modifiers.CritMultAdd += 0.75; r.Modifiers.Lifesteal += 0.05 end },
	Avarice = { Rarity = "Legendary", Name = "Avarice", Icon = "chest",
		Description = "+60% gold, +40% XP, and one more boon to choose from on every level-up.",
		Stats = { { "Gold", 1.6, "x" }, { "XP", 1.4, "x" }, { "Boon choices", 1, "+" } },
		Apply = function(r)
			r.Modifiers.GoldMult *= 1.6; r.Modifiers.XPMult *= 1.4
			r.Modifiers.ExtraChoices = (r.Modifiers.ExtraChoices or 0) + 1
		end },

	-- ===== fallbacks: repeatable, offered only once the pool runs dry =====
	GoldCache = { Rarity = "Common", Name = "Gold Cache", Icon = "coin", Filler = true,
		Description = "Take a purse of gold (more on deeper floors).",
		Apply = function(r) r.Gold = (r.Gold or 0) + 30 + 15 * (r.Floor or 1) end },
	Hardy = { Rarity = "Common", Name = "Second Wind", Icon = "heartplus", Filler = true,
		Description = "Heal 50% of your max health.",
		Apply = function(r) healNow(r, 0.5) end },
}
for id, up in Upgrades do
	up.Id = id
	up.MaxStacks = up.Filler and nil or 1
end

-- ===== sets =====
export type SetBonus = { Tag: string, Name: string, Color: Color3, Description: string, Apply: (run: RunState) -> () }

Upgrades.SET_SIZE = 4
Upgrades.SET_THRESHOLDS = { 4 }

Upgrades.Sets = {
	Might = { Tag = "Might", Name = "Warlord", Color = Color3.fromRGB(232, 96, 72),
		Description = "+20% damage and +10% attack speed.",
		Apply = function(r) r.Modifiers.DamageMult += 0.2; r.Modifiers.AttackSpeedMult *= 1.1 end },
	Guard = { Tag = "Guard", Name = "Bastion", Color = Color3.fromRGB(150, 170, 196),
		Description = "+5 armor and +15% max health.",
		Apply = function(r) r.Modifiers.ArmorAdd += 5; r.Modifiers.MaxHealthMult *= 1.15 end },
	Swift = { Tag = "Swift", Name = "Quicksilver", Color = Color3.fromRGB(120, 214, 232),
		Description = "+10% dodge chance and +12% move speed.",
		Apply = function(r) addDodge(r, 0.10); r.Modifiers.MoveSpeedMult *= 1.12 end },
	Precision = { Tag = "Precision", Name = "Deadeye", Color = Color3.fromRGB(246, 206, 96),
		Description = "+10% crit chance and crits deal +50% more damage.",
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.10; r.Modifiers.CritMultAdd += 0.5 end },
	Blood = { Tag = "Blood", Name = "Sanguine", Color = Color3.fromRGB(200, 40, 70),
		Description = "Every kill heals 4% of your max health.",
		Apply = function(r) r.Modifiers.KillHealPct = (r.Modifiers.KillHealPct or 0) + 0.04 end },
	Arcane = { Tag = "Arcane", Name = "Archon", Color = Color3.fromRGB(170, 120, 255),
		Description = "Ability cooldown -25%.",
		Apply = function(r) r.Modifiers.AbilityCooldownMult = (r.Modifiers.AbilityCooldownMult or 1) * 0.75 end },
	Fortune = { Tag = "Fortune", Name = "Midas", Color = Color3.fromRGB(255, 200, 80),
		Description = "+10% extra gold from every kill, and one more boon choice on every level-up.",
		Apply = function(r)
			r.Modifiers.ExtraChoices = (r.Modifiers.ExtraChoices or 0) + 1
			r.Modifiers.GoldMult *= 1.10
		end },
	Volley = { Tag = "Volley", Name = "Barrage", Color = Color3.fromRGB(120, 220, 140),
		Description = "+1 projectile and +1 pierce.",
		Apply = function(r) r.Modifiers.ProjectilesAdd += 1; r.Modifiers.PierceAdd += 1 end },
	Elements = { Tag = "Elements", Name = "Elementalist", Color = Color3.fromRGB(255, 150, 70),
		Description = "+10% chance for every elemental effect (burn, chill, arc).",
		Apply = function(r)
			local m = r.Modifiers
			m.BurnChance = (m.BurnChance or 0) + 0.1
			m.ChillChance = (m.ChillChance or 0) + 0.1
			m.ChainChance = (m.ChainChance or 0) + 0.1
		end },
	Thorns = { Tag = "Thorns", Name = "Briarheart", Color = Color3.fromRGB(110, 160, 80),
		Description = "Reflect 25% more damage, and +3 armor.",
		Apply = function(r) r.Modifiers.ThornsPct += 0.25; r.Modifiers.ArmorAdd += 3 end },
} :: { [string]: SetBonus }

-- the boons of each set, Common first
Upgrades.SET_MEMBERS = {} :: { [string]: { string } }
for id, up in Upgrades do
	if type(up) == "table" and up.Id and up.Tag then
		Upgrades.SET_MEMBERS[up.Tag] = Upgrades.SET_MEMBERS[up.Tag] or {}
		table.insert(Upgrades.SET_MEMBERS[up.Tag], id)
	end
end
for _, list in Upgrades.SET_MEMBERS do
	table.sort(list, function(a, b) return RARITY_RANK[Upgrades[a].Rarity] < RARITY_RANK[Upgrades[b].Rarity] end)
end

function Upgrades.tagOf(id: string): string?
	local up = Upgrades[id]
	return type(up) == "table" and up.Tag or nil
end

-- how many boons of each set the run holds
function Upgrades.tagCounts(stacksById: { [string]: number }): { [string]: number }
	local counts = {}
	for id, n in stacksById do
		local tag = Upgrades.tagOf(id)
		if tag and n > 0 then counts[tag] = (counts[tag] or 0) + 1 end
	end
	return counts
end

-- the set size above `count`, or nil once complete
function Upgrades.nextThreshold(count: number): number?
	return count < Upgrades.SET_SIZE and Upgrades.SET_SIZE or nil
end

function Upgrades.rarityRank(rarity: string): number
	return RARITY_RANK[rarity] or 1
end

-- The boons a run can still be offered, as {value, weight} for RNG:Weighted.
-- Taken boons are gone. Sets you've started are weighted up, and the missing
-- piece of a set you hold three of is weighted up a lot, so sets come together.
-- `minRank` keeps only that rarity or better; `weaponType` drops projectile
-- boons unless the weapon is ranged.
function Upgrades.weightedPool(stacksById: { [string]: number }, minRank: number?, weaponType: string?): { { value: Upgrade, weight: number } }
	local tags = Upgrades.tagCounts(stacksById)
	local entries = {}
	for id, up in Upgrades do
		if type(up) ~= "table" or not up.Id or up.Filler then continue end
		if (stacksById[id] or 0) >= 1 then continue end
		if up.RangedOnly and weaponType ~= "Ranged" then continue end
		if minRank and (RARITY_RANK[up.Rarity] or 1) < minRank then continue end
		local w = RARITY_WEIGHT[up.Rarity] or 10
		local have = up.Tag and tags[up.Tag] or 0
		if have >= 3 then w *= 4 elseif have > 0 then w *= 1.8 end
		table.insert(entries, { value = up, weight = w })
	end
	return entries
end

-- Repeatable picks used to top up offers once the pool ran dry, which turned
-- every late level-up into the same Gold Cache / Second Wind pair. Now an
-- emptied pool simply offers fewer boons, and none once every boon is taken.
-- (Gold Cache stays as the altar's payout.)
function Upgrades.fillers(): { Upgrade }
	return {}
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
