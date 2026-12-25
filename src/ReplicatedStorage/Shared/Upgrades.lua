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

local Bonds = require(script.Parent.Bonds)
local GameConfig = require(script.Parent.GameConfig)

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
	Bond: boolean?,        -- ties two friends, offered only in a party (Shared/Bonds)
	Filler: boolean?,      -- repeatable fallback, offered only when the pool runs dry
	MaxStacks: number?,
	Apply: (run: RunState) -> (),
}

local RARITY_WEIGHT = { Common = 60, Uncommon = 30, Rare = 14, Epic = 7, Legendary = 2.5 }
local RARITY_RANK = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 }

-- hard caps so no combination breaks the game
local DODGE_CAP = GameConfig.DodgeCap
local DR_CAP = GameConfig.DamageReductionCap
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
		Description = "+8% damage.", Stats = { { "Damage", 1.08, "x" } },
		Apply = function(r) r.Modifiers.DamageMult += 0.08 end },
	Brutality = { Tag = "Might", Rarity = "Uncommon", Name = "Brutality", Icon = "fist",
		Description = "+12% damage, but -5% move speed.", Stats = { { "Damage", 1.12, "x" }, { "Move speed", 0.95, "x" } },
		Apply = function(r) r.Modifiers.DamageMult += 0.12; r.Modifiers.MoveSpeedMult *= 0.95 end },
	Warcry = { Tag = "Might", Rarity = "Rare", Name = "Warcry", Icon = "burst",
		Description = "+11% damage and +5% attack speed.", Stats = { { "Damage", 1.11, "x" }, { "Attack speed", 1.05, "x" } },
		Apply = function(r) r.Modifiers.DamageMult += 0.11; r.Modifiers.AttackSpeedMult *= 1.05 end },
	Overpower = { Tag = "Might", Rarity = "Epic", Name = "Overpower", Icon = "hammer",
		Description = "+22% damage, but -10% max health.", Stats = { { "Damage", 1.22, "x" }, { "Max health", 0.9, "x" } },
		Apply = function(r) r.Modifiers.DamageMult += 0.22; r.Modifiers.MaxHealthMult *= 0.9 end },

	-- ===== Guard · Bastion: health and armour =====
	Vitality = { Tag = "Guard", Rarity = "Common", Name = "Vitality", Icon = "heart",
		Description = "+9% max health.", Stats = { { "Max health", 1.09, "x" } },
		Apply = function(r) r.Modifiers.MaxHealthMult *= 1.09 end },
	IronSkin = { Tag = "Guard", Rarity = "Uncommon", Name = "Iron Skin", Icon = "shield",
		Description = "+2 armor and +4% max health.", Stats = { { "Armor", 2, "+" }, { "Max health", 1.04, "x" } },
		Apply = function(r) r.Modifiers.ArmorAdd += 2; r.Modifiers.MaxHealthMult *= 1.04 end },
	Juggernaut = { Tag = "Guard", Rarity = "Rare", Name = "Juggernaut", Icon = "helm",
		Description = "+15% max health and +2 armor.", Stats = { { "Max health", 1.15, "x" }, { "Armor", 2, "+" } },
		Apply = function(r) r.Modifiers.MaxHealthMult *= 1.15; r.Modifiers.ArmorAdd += 2 end },
	Warding = { Tag = "Guard", Rarity = "Epic", Name = "Warding", Icon = "ward",
		Description = "Take 8% less damage from everything.", Stats = { { "Damage taken", 0.08, "-%" } },
		Apply = function(r) r.Modifiers.DamageReductionPct = math.min(DR_CAP, (r.Modifiers.DamageReductionPct or 0) + 0.08) end },

	-- ===== Swift · Quicksilver: speed and dodging =====
	Swift = { Tag = "Swift", Rarity = "Common", Name = "Swift Feet", Icon = "boot",
		Description = "+5% move speed and +2% dodge chance.", Stats = { { "Move speed", 1.05, "x" }, { "Dodge", 0.02, "%" } },
		Apply = function(r) r.Modifiers.MoveSpeedMult *= 1.05; addDodge(r, 0.02) end },
	Adrenaline = { Tag = "Swift", Rarity = "Uncommon", Name = "Adrenaline", Icon = "bolt",
		Description = "+8% attack speed and +3% move speed.", Stats = { { "Attack speed", 1.08, "x" }, { "Move speed", 1.03, "x" } },
		Apply = function(r) r.Modifiers.AttackSpeedMult *= 1.08; r.Modifiers.MoveSpeedMult *= 1.03 end },
	Momentum = { Tag = "Swift", Rarity = "Rare", Name = "Momentum", Icon = "dash",
		Description = "+6% move speed and +9% attack speed.", Stats = { { "Move speed", 1.06, "x" }, { "Attack speed", 1.09, "x" } },
		Apply = function(r) r.Modifiers.MoveSpeedMult *= 1.06; r.Modifiers.AttackSpeedMult *= 1.09 end },
	Phantom = { Tag = "Swift", Rarity = "Epic", Name = "Phantom", Icon = "ghost",
		Description = "+9% dodge chance and +5% move speed (dodge caps at 35%).", Stats = { { "Dodge", 0.09, "%" }, { "Move speed", 1.05, "x" } },
		Apply = function(r) addDodge(r, 0.09); r.Modifiers.MoveSpeedMult *= 1.05 end },

	-- ===== Precision · Deadeye: critical hits =====
	KeenEye = { Tag = "Precision", Rarity = "Common", Name = "Keen Eye", Icon = "eye",
		Description = "+4% critical hit chance.", Stats = { { "Crit chance", 0.04, "%" } },
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.04 end },
	HeavyHits = { Tag = "Precision", Rarity = "Uncommon", Name = "Heavy Hits", Icon = "target",
		Description = "Critical hits deal +22% more damage.", Stats = { { "Crit damage", 0.22, "%" } },
		Apply = function(r) r.Modifiers.CritMultAdd += 0.22 end },
	Executioner = { Tag = "Precision", Rarity = "Rare", Name = "Executioner", Icon = "axe",
		Description = "+22% damage to enemies below 35% health.", Stats = { { "Finisher damage", 0.22, "%" } },
		Apply = function(r) r.Modifiers.ExecuteBonus = (r.Modifiers.ExecuteBonus or 0) + 0.22 end },
	Assassin = { Tag = "Precision", Rarity = "Epic", Name = "Assassin", Icon = "dagger",
		Description = "+6% crit chance and crits deal +30% more damage.", Stats = { { "Crit chance", 0.06, "%" }, { "Crit damage", 0.3, "%" } },
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.06; r.Modifiers.CritMultAdd += 0.3 end },

	-- ===== Blood · Sanguine: healing from damage and kills =====
	Bloodthirst = { Tag = "Blood", Rarity = "Common", Name = "Bloodthirst", Icon = "drop",
		Description = "Heal for 2% of the damage you deal (lifesteal caps at 8%).", Stats = { { "Lifesteal", 0.02, "%" } },
		Apply = function(r) r.Modifiers.Lifesteal += 0.02 end },
	Feast = { Tag = "Blood", Rarity = "Uncommon", Name = "Feast", Icon = "fang",
		Description = "Every kill heals 1% of your max health.", Stats = { { "Heal per kill", 0.01, "%" } },
		Apply = function(r) r.Modifiers.KillHealPct = (r.Modifiers.KillHealPct or 0) + 0.01 end },
	Lifeblood = { Tag = "Blood", Rarity = "Rare", Name = "Lifeblood", Icon = "chalice",
		Description = "+2% lifesteal (caps at 8%) and +6% max health.", Stats = { { "Lifesteal", 0.02, "%" }, { "Max health", 1.06, "x" } },
		Apply = function(r) r.Modifiers.Lifesteal += 0.02; r.Modifiers.MaxHealthMult *= 1.06 end },
	Bloodlust = { Tag = "Blood", Rarity = "Epic", Name = "Bloodlust", Icon = "heartdrop",
		Description = "+2% lifesteal (caps at 8%) and +10% attack speed.", Stats = { { "Lifesteal", 0.02, "%" }, { "Attack speed", 1.1, "x" } },
		Apply = function(r) r.Modifiers.Lifesteal += 0.02; r.Modifiers.AttackSpeedMult *= 1.1 end },

	-- ===== Arcane · Archon: your class ability =====
	Insight = { Tag = "Arcane", Rarity = "Common", Name = "Insight", Icon = "rune",
		Description = "+9% ability damage.", Stats = { { "Ability damage", 1.09, "x" } },
		Apply = function(r) r.Modifiers.AbilityDamageMult *= 1.09 end },
	Quickcast = { Tag = "Arcane", Rarity = "Uncommon", Name = "Quickcast", Icon = "hourglass",
		Description = "Ability cooldown -8%.", Stats = { { "Cooldown", 0.08, "-x" } },
		Apply = function(r) r.Modifiers.AbilityCooldownMult = (r.Modifiers.AbilityCooldownMult or 1) * 0.92 end },
	Archmage = { Tag = "Arcane", Rarity = "Rare", Name = "Archmage", Icon = "staff",
		Description = "+18% ability damage and +20 max mana.", Stats = { { "Ability damage", 1.18, "x" }, { "Max mana", 20, "+" } },
		Apply = function(r) r.Modifiers.AbilityDamageMult *= 1.18; r.Modifiers.MaxManaAdd += 20 end },
	SorcerersPact = { Tag = "Arcane", Rarity = "Epic", Name = "Sorcerer's Pact", Icon = "book",
		Description = "+30% ability damage and +30 mana, but -10% max health.",
		Stats = { { "Ability damage", 1.3, "x" }, { "Max mana", 30, "+" }, { "Max health", 0.9, "x" } },
		Apply = function(r) r.Modifiers.AbilityDamageMult *= 1.3; r.Modifiers.MaxManaAdd += 30; r.Modifiers.MaxHealthMult *= 0.9 end },

	-- ===== Fortune · Midas: gold, XP and choices =====
	Greed = { Tag = "Fortune", Rarity = "Common", Name = "Greed", Icon = "coin",
		Description = "+20% gold gained.", Stats = { { "Gold", 1.2, "x" } },
		Apply = function(r) r.Modifiers.GoldMult *= 1.2 end },
	Scholar = { Tag = "Fortune", Rarity = "Uncommon", Name = "Scholar", Icon = "scroll",
		Description = "+12% XP gained: more level-ups, more boons.", Stats = { { "XP", 1.12, "x" } },
		Apply = function(r) r.Modifiers.XPMult *= 1.12 end },
	Serendipity = { Tag = "Fortune", Rarity = "Rare", Name = "Serendipity", Icon = "dice",
		Description = "+2 boon rerolls and +15% gold.", Stats = { { "Rerolls", 2, "+" }, { "Gold", 1.15, "x" } },
		Apply = function(r) r.Rerolls = (r.Rerolls or 0) + 2; r.Modifiers.GoldMult *= 1.15 end },
	Fortune = { Tag = "Fortune", Rarity = "Epic", Name = "Lucky Star", Icon = "clover",
		Description = "+20% gold, +12% XP and +4% crit chance.", Stats = { { "Gold", 1.2, "x" }, { "XP", 1.12, "x" }, { "Crit chance", 0.04, "%" } },
		Apply = function(r) r.Modifiers.GoldMult *= 1.2; r.Modifiers.XPMult *= 1.12; r.Modifiers.CritChanceAdd += 0.04 end },

	-- ===== Volley · Barrage: projectiles (the first three need a ranged weapon) =====
	Piercing = { Tag = "Volley", Rarity = "Common", Name = "Piercing Rounds", Icon = "arrow", RangedOnly = true,
		Description = "Projectiles pass through +1 more enemy.", Stats = { { "Pierce", 1, "+" } },
		Apply = function(r) r.Modifiers.PierceAdd += 1 end },
	Multishot = { Tag = "Volley", Rarity = "Uncommon", Name = "Multishot", Icon = "arrows", RangedOnly = true,
		Description = "Fire +1 extra projectile with every shot, for half damage.", Stats = { { "Projectiles", 1, "+" } },
		Apply = function(r) r.Modifiers.ProjectilesAdd += 1 end },
	Volley = { Tag = "Volley", Rarity = "Rare", Name = "Volley", Icon = "quiver", RangedOnly = true,
		Description = "+1 projectile (half damage) and +1 pierce.", Stats = { { "Projectiles", 1, "+" }, { "Pierce", 1, "+" } },
		Apply = function(r) r.Modifiers.ProjectilesAdd += 1; r.Modifiers.PierceAdd += 1 end },
	Detonate = { Tag = "Volley", Rarity = "Epic", Name = "Detonate", Icon = "bomb",
		Description = "Enemies have an 18% chance to explode when they die, hurting those nearby.", Stats = { { "Explode chance", 0.18, "%" } },
		Apply = function(r) r.Modifiers.ExplodeOnKillChance = math.min(1, r.Modifiers.ExplodeOnKillChance + 0.18) end },

	-- ===== Thorns · Briarheart: hurt what hurts you =====
	Spikes = { Tag = "Thorns", Rarity = "Common", Name = "Spiked Hide", Icon = "spikes",
		Description = "Reflect 8% of damage taken, and +1 armor.", Stats = { { "Thorns", 0.08, "%" }, { "Armor", 1, "+" } },
		Apply = function(r) r.Modifiers.ThornsPct += 0.08; r.Modifiers.ArmorAdd += 1 end },
	Toughened = { Tag = "Thorns", Rarity = "Uncommon", Name = "Toughened", Icon = "plate",
		Description = "+2 armor and reflect 6% of damage taken.", Stats = { { "Armor", 2, "+" }, { "Thorns", 0.06, "%" } },
		Apply = function(r) r.Modifiers.ArmorAdd += 2; r.Modifiers.ThornsPct += 0.06 end },
	Thorns = { Tag = "Thorns", Rarity = "Rare", Name = "Thorns", Icon = "thorns",
		Description = "Reflect 18% of damage taken back at the attacker (reflection caps at 75%).", Stats = { { "Thorns", 0.18, "%" } },
		Apply = function(r) r.Modifiers.ThornsPct += 0.18 end },
	IronMaiden = { Tag = "Thorns", Rarity = "Epic", Name = "Iron Maiden", Icon = "tower",
		Description = "Reflect 20% of damage taken, +2 armor and +8% max health.",
		Stats = { { "Thorns", 0.2, "%" }, { "Armor", 2, "+" }, { "Max health", 1.08, "x" } },
		Apply = function(r) r.Modifiers.ThornsPct += 0.2; r.Modifiers.ArmorAdd += 2; r.Modifiers.MaxHealthMult *= 1.08 end },

	-- ===== Elements: status on any weapon =====
	Kindling = { Tag = "Elements", Rarity = "Common", Name = "Kindling", Icon = "flask",
		Description = "8% chance on hit to set the foe burning (40% of the hit over 2.5s).", Stats = { { "Burn chance", 0.08, "%" } },
		Apply = function(r) r.Modifiers.BurnChance = (r.Modifiers.BurnChance or 0) + 0.08 end },
	Frostbite = { Tag = "Elements", Rarity = "Uncommon", Name = "Frostbite", Icon = "gem",
		Description = "11% chance on hit to chill the foe (30% slower for 2s).", Stats = { { "Chill chance", 0.11, "%" } },
		Apply = function(r) r.Modifiers.ChillChance = (r.Modifiers.ChillChance or 0) + 0.11 end },
	Static = { Tag = "Elements", Rarity = "Rare", Name = "Static", Icon = "bolt",
		Description = "6% chance on hit for lightning to arc to 2 more foes.", Stats = { { "Arc chance", 0.06, "%" } },
		Apply = function(r) r.Modifiers.ChainChance = (r.Modifiers.ChainChance or 0) + 0.06 end },
	Wildfire = { Tag = "Elements", Rarity = "Epic", Name = "Wildfire", Icon = "burst",
		Description = "+8% burn chance, and burning foes take 10% more damage.",
		Stats = { { "Burn chance", 0.08, "%" }, { "Vs burning", 1.1, "x" } },
		Apply = function(r)
			r.Modifiers.BurnChance = (r.Modifiers.BurnChance or 0) + 0.08
			r.Modifiers.BurnVuln = (r.Modifiers.BurnVuln or 0) + 0.10
		end },

	-- ===== Legendary one-offs: no set =====
	GlassCannon = { Rarity = "Legendary", Name = "Glass Cannon", Icon = "cannon",
		Description = "+40% damage, but -30% max health.", Stats = { { "Damage", 1.4, "x" }, { "Max health", 0.7, "x" } },
		Apply = function(r) r.Modifiers.DamageMult += 0.4; r.Modifiers.MaxHealthMult *= 0.7 end },
	Berserker = { Rarity = "Legendary", Name = "Berserker", Icon = "skull",
		Description = "Deal more damage the lower your health: up to +70% when nearly dead.",
		Apply = function(r) r.Modifiers.BerserkerActive = true end },
	Unstoppable = { Rarity = "Legendary", Name = "Unstoppable", Icon = "crown",
		Description = "+15% damage, +10% attack speed and +6% move speed.",
		Stats = { { "Damage", 1.15, "x" }, { "Attack speed", 1.1, "x" }, { "Move speed", 1.06, "x" } },
		Apply = function(r) r.Modifiers.DamageMult += 0.15; r.Modifiers.AttackSpeedMult *= 1.1; r.Modifiers.MoveSpeedMult *= 1.06 end },
	Bulwark = { Rarity = "Legendary", Name = "Bulwark", Icon = "shield",
		Description = "+25% max health, +3 armor and reflect 12% of damage taken.",
		Stats = { { "Max health", 1.25, "x" }, { "Armor", 3, "+" }, { "Thorns", 0.12, "%" } },
		Apply = function(r) r.Modifiers.MaxHealthMult *= 1.25; r.Modifiers.ArmorAdd += 3; r.Modifiers.ThornsPct += 0.12 end },
	ApexPredator = { Rarity = "Legendary", Name = "Apex Predator", Icon = "claw",
		Description = "+8% crit chance, crits deal +35% more damage, and 2% lifesteal (caps at 8%).",
		Stats = { { "Crit chance", 0.08, "%" }, { "Crit damage", 0.35, "%" }, { "Lifesteal", 0.02, "%" } },
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.08; r.Modifiers.CritMultAdd += 0.35; r.Modifiers.Lifesteal += 0.02 end },
	Avarice = { Rarity = "Legendary", Name = "Avarice", Icon = "chest",
		Description = "+40% gold, +15% XP, and one more boon to choose from every time.",
		Stats = { { "Gold", 1.4, "x" }, { "XP", 1.15, "x" }, { "Boon choices", 1, "+" } },
		Apply = function(r)
			r.Modifiers.GoldMult *= 1.4; r.Modifiers.XPMult *= 1.15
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
for _, b in Bonds.List do
	Upgrades[b.Id] = { Rarity = "Epic", Name = b.Name, Icon = b.Icon, Description = b.Desc, Bond = true, Apply = b.Apply or function() end }
end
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
		Description = "+10% damage and +5% attack speed.",
		Apply = function(r) r.Modifiers.DamageMult += 0.1; r.Modifiers.AttackSpeedMult *= 1.05 end },
	Guard = { Tag = "Guard", Name = "Bastion", Color = Color3.fromRGB(150, 170, 196),
		Description = "+2 armor and +8% max health.",
		Apply = function(r) r.Modifiers.ArmorAdd += 2; r.Modifiers.MaxHealthMult *= 1.08 end },
	Swift = { Tag = "Swift", Name = "Quicksilver", Color = Color3.fromRGB(120, 214, 232),
		Description = "+5% dodge chance and +6% move speed.",
		Apply = function(r) addDodge(r, 0.05); r.Modifiers.MoveSpeedMult *= 1.06 end },
	Precision = { Tag = "Precision", Name = "Deadeye", Color = Color3.fromRGB(246, 206, 96),
		Description = "+5% crit chance and crits deal +25% more damage.",
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.05; r.Modifiers.CritMultAdd += 0.25 end },
	Blood = { Tag = "Blood", Name = "Sanguine", Color = Color3.fromRGB(200, 40, 70),
		Description = "Every kill heals 2% of your max health.",
		Apply = function(r) r.Modifiers.KillHealPct = (r.Modifiers.KillHealPct or 0) + 0.02 end },
	Arcane = { Tag = "Arcane", Name = "Archon", Color = Color3.fromRGB(170, 120, 255),
		Description = "Ability cooldown -14%.",
		Apply = function(r) r.Modifiers.AbilityCooldownMult = (r.Modifiers.AbilityCooldownMult or 1) * 0.86 end },
	Fortune = { Tag = "Fortune", Name = "Midas", Color = Color3.fromRGB(255, 200, 80),
		Description = "+10% extra gold from every kill, and one more boon choice every time.",
		Apply = function(r)
			r.Modifiers.ExtraChoices = (r.Modifiers.ExtraChoices or 0) + 1
			r.Modifiers.GoldMult *= 1.10
		end },
	Volley = { Tag = "Volley", Name = "Barrage", Color = Color3.fromRGB(120, 220, 140),
		Description = "+1 projectile (half damage) and +1 pierce.",
		Apply = function(r) r.Modifiers.ProjectilesAdd += 1; r.Modifiers.PierceAdd += 1 end },
	Elements = { Tag = "Elements", Name = "Elementalist", Color = Color3.fromRGB(255, 150, 70),
		Description = "+5% chance for every elemental effect (burn, chill, arc).",
		Apply = function(r)
			local m = r.Modifiers
			m.BurnChance = (m.BurnChance or 0) + 0.05
			m.ChillChance = (m.ChillChance or 0) + 0.05
			m.ChainChance = (m.ChainChance or 0) + 0.05
		end },
	Thorns = { Tag = "Thorns", Name = "Briarheart", Color = Color3.fromRGB(110, 160, 80),
		Description = "Reflect 12% more damage, and +2 armor.",
		Apply = function(r) r.Modifiers.ThornsPct += 0.12; r.Modifiers.ArmorAdd += 2 end },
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
		if type(up) ~= "table" or not up.Id or up.Filler or up.Bond then continue end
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
