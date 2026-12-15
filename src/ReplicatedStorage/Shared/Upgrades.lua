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

local Upgrades: { [string]: Upgrade } = {
	-- Common
	Sharpened = {
		Id = "Sharpened", Name = "Sharpened", Rarity = "Common",
		Description = "+20% damage.",
		Apply = function(r) r.Modifiers.DamageMult *= 1.20 end,
	},
	Vitality = {
		Id = "Vitality", Name = "Vitality", Rarity = "Common",
		Description = "+25% max health (and heal that much).",
		Apply = function(r) r.Modifiers.MaxHealthMult *= 1.25 end,
	},
	Swift = {
		Id = "Swift", Name = "Swift Feet", Rarity = "Common",
		Description = "+12% move speed.",
		Apply = function(r) r.Modifiers.MoveSpeedMult *= 1.12 end,
	},
	Frenzy = {
		Id = "Frenzy", Name = "Frenzy", Rarity = "Common",
		Description = "+15% attack speed.",
		Apply = function(r) r.Modifiers.AttackSpeedMult *= 1.15 end,
	},
	Greed = {
		Id = "Greed", Name = "Greed", Rarity = "Common",
		Description = "+25% gold gained.",
		Apply = function(r) r.Modifiers.GoldMult *= 1.25 end,
	},

	-- Uncommon
	DeadlyAim = {
		Id = "DeadlyAim", Name = "Deadly Aim", Rarity = "Uncommon",
		Description = "+8% crit chance.",
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.08 end,
	},
	HeavyHits = {
		Id = "HeavyHits", Name = "Heavy Hits", Rarity = "Uncommon",
		Description = "+0.4 crit damage multiplier.",
		Apply = function(r) r.Modifiers.CritMultAdd += 0.4 end,
	},
	IronSkin = {
		Id = "IronSkin", Name = "Iron Skin", Rarity = "Uncommon",
		Description = "+4 armor (flat reduction per hit).",
		Apply = function(r) r.Modifiers.ArmorAdd += 4 end,
	},
	Vampiric = {
		Id = "Vampiric", Name = "Vampiric", Rarity = "Uncommon",
		Description = "Heal for 6% of damage dealt.",
		Apply = function(r) r.Modifiers.Lifesteal += 0.06 end,
	},
	Scholar = {
		Id = "Scholar", Name = "Scholar", Rarity = "Uncommon",
		Description = "+25% XP gained.",
		Apply = function(r) r.Modifiers.XPMult *= 1.25 end,
	},

	-- Rare
	Multishot = {
		Id = "Multishot", Name = "Multishot", Rarity = "Rare", MaxStacks = 3,
		Description = "Ranged attacks fire +1 extra projectile.",
		Apply = function(r) r.Modifiers.ProjectilesAdd += 1 end,
	},
	Piercing = {
		Id = "Piercing", Name = "Piercing Rounds", Rarity = "Rare",
		Description = "Projectiles pierce +2 more enemies.",
		Apply = function(r) r.Modifiers.PierceAdd += 2 end,
	},
	Thorns = {
		Id = "Thorns", Name = "Thorns", Rarity = "Rare",
		Description = "Reflect 30% of damage taken.",
		Apply = function(r) r.Modifiers.ThornsPct += 0.30 end,
	},
	Evasion = {
		Id = "Evasion", Name = "Evasion", Rarity = "Rare",
		Description = "+15% chance to dodge an attack entirely.",
		Apply = function(r) r.Modifiers.DodgeChance = math.min(0.75, r.Modifiers.DodgeChance + 0.15) end,
	},

	-- Epic
	Overpower = {
		Id = "Overpower", Name = "Overpower", Rarity = "Epic",
		Description = "+50% damage, but -10% max health.",
		Apply = function(r)
			r.Modifiers.DamageMult *= 1.5
			r.Modifiers.MaxHealthMult *= 0.9
		end,
	},
	Detonate = {
		Id = "Detonate", Name = "Detonate", Rarity = "Epic",
		Description = "Enemies have a 30% chance to explode on death.",
		Apply = function(r) r.Modifiers.ExplodeOnKillChance = math.min(1, r.Modifiers.ExplodeOnKillChance + 0.30) end,
	},

	-- Legendary
	Berserker = {
		Id = "Berserker", Name = "Berserker", Rarity = "Legendary",
		Description = "Deal more damage the lower your health (up to +100%).",
		Apply = function(r) r.Modifiers.BerserkerActive = true end,
	},
	GlassCannon = {
		Id = "GlassCannon", Name = "Glass Cannon", Rarity = "Legendary",
		Description = "Double damage. Halve max health.",
		Apply = function(r)
			r.Modifiers.DamageMult *= 2
			r.Modifiers.MaxHealthMult *= 0.5
		end,
	},

	-- ===== expanded boon pool =====
	-- Common
	Toughened = {
		Id = "Toughened", Name = "Toughened", Rarity = "Common",
		Description = "+2 armor (flat damage reduction per hit).",
		Apply = function(r) r.Modifiers.ArmorAdd += 2 end,
	},
	KeenEye = {
		Id = "KeenEye", Name = "Keen Eye", Rarity = "Common",
		Description = "+5% critical strike chance.",
		Apply = function(r) r.Modifiers.CritChanceAdd += 0.05 end,
	},
	Fortune = {
		Id = "Fortune", Name = "Fortune", Rarity = "Common",
		Description = "+20% gold from all sources.",
		Apply = function(r) r.Modifiers.GoldMult *= 1.20 end,
	},
	-- Uncommon
	Bloodthirst = {
		Id = "Bloodthirst", Name = "Bloodthirst", Rarity = "Uncommon",
		Description = "+4% lifesteal on damage dealt.",
		Apply = function(r) r.Modifiers.Lifesteal += 0.04 end,
	},
	Adrenaline = {
		Id = "Adrenaline", Name = "Adrenaline", Rarity = "Uncommon",
		Description = "+20% attack speed and +8% move speed.",
		Apply = function(r)
			r.Modifiers.AttackSpeedMult *= 1.20
			r.Modifiers.MoveSpeedMult *= 1.08
		end,
	},
	Executioner = {
		Id = "Executioner", Name = "Executioner", Rarity = "Uncommon",
		Description = "+25% critical damage.",
		Apply = function(r) r.Modifiers.CritMultAdd += 0.25 end,
	},
	-- Rare
	Juggernaut = {
		Id = "Juggernaut", Name = "Juggernaut", Rarity = "Rare",
		Description = "+40% max health and +3 armor.",
		Apply = function(r)
			r.Modifiers.MaxHealthMult *= 1.40
			r.Modifiers.ArmorAdd += 3
		end,
	},
	Volley = {
		Id = "Volley", Name = "Volley", Rarity = "Rare", MaxStacks = 2,
		Description = "+1 projectile and +1 pierce.",
		Apply = function(r)
			r.Modifiers.ProjectilesAdd += 1
			r.Modifiers.PierceAdd += 1
		end,
	},
	Spikes = {
		Id = "Spikes", Name = "Spiked Hide", Rarity = "Rare",
		Description = "Reflect 15% of damage taken back as thorns.",
		Apply = function(r) r.Modifiers.ThornsPct += 0.15 end,
	},
	-- Epic
	Assassin = {
		Id = "Assassin", Name = "Assassin", Rarity = "Epic",
		Description = "+12% crit chance and +40% crit damage.",
		Apply = function(r)
			r.Modifiers.CritChanceAdd += 0.12
			r.Modifiers.CritMultAdd += 0.40
		end,
	},
	Phantom = {
		Id = "Phantom", Name = "Phantom", Rarity = "Epic",
		Description = "+18% chance to dodge attacks entirely.",
		Apply = function(r) r.Modifiers.DodgeChance = math.min(0.75, r.Modifiers.DodgeChance + 0.18) end,
	},
	-- Legendary
	Avarice = {
		Id = "Avarice", Name = "Avarice", Rarity = "Legendary",
		Description = "Double gold and +50% XP, but -15% damage.",
		Apply = function(r)
			r.Modifiers.GoldMult *= 2
			r.Modifiers.XPMult *= 1.5
			r.Modifiers.DamageMult *= 0.85
		end,
	},
	Bulwark = {
		Id = "Bulwark", Name = "Bulwark", Rarity = "Legendary",
		Description = "+80% max health, +5 armor, +20% thorns.",
		Apply = function(r)
			r.Modifiers.MaxHealthMult *= 1.80
			r.Modifiers.ArmorAdd += 5
			r.Modifiers.ThornsPct += 0.20
		end,
	},

	-- ===== expanded boon pool (wave 2) =====
	-- Common
	Insight = {
		Id = "Insight", Name = "Insight", Rarity = "Common",
		Description = "+12% ability damage.",
		Apply = function(r) r.Modifiers.AbilityDamageMult *= 1.12 end,
	},
	ManaFont = {
		Id = "ManaFont", Name = "Mana Font", Rarity = "Common",
		Description = "+25 maximum mana.",
		Apply = function(r) r.Modifiers.MaxManaAdd += 25 end,
	},
	Hardy = {
		Id = "Hardy", Name = "Hardy", Rarity = "Common",
		Description = "+15% max health.",
		Apply = function(r) r.Modifiers.MaxHealthMult *= 1.15 end,
	},
	-- Uncommon
	Spellpower = {
		Id = "Spellpower", Name = "Spellpower", Rarity = "Uncommon",
		Description = "+25% ability damage.",
		Apply = function(r) r.Modifiers.AbilityDamageMult *= 1.25 end,
	},
	Brutality = {
		Id = "Brutality", Name = "Brutality", Rarity = "Uncommon",
		Description = "+30% damage, but -6% attack speed.",
		Apply = function(r)
			r.Modifiers.DamageMult *= 1.30
			r.Modifiers.AttackSpeedMult *= 0.94
		end,
	},
	Lifeblood = {
		Id = "Lifeblood", Name = "Lifeblood", Rarity = "Uncommon",
		Description = "+5% lifesteal and +12% max health.",
		Apply = function(r)
			r.Modifiers.Lifesteal += 0.05
			r.Modifiers.MaxHealthMult *= 1.12
		end,
	},
	-- Rare
	Archmage = {
		Id = "Archmage", Name = "Archmage", Rarity = "Rare",
		Description = "+45% ability damage and +30 max mana.",
		Apply = function(r)
			r.Modifiers.AbilityDamageMult *= 1.45
			r.Modifiers.MaxManaAdd += 30
		end,
	},
	Momentum = {
		Id = "Momentum", Name = "Momentum", Rarity = "Rare",
		Description = "+18% move speed and +15% attack speed.",
		Apply = function(r)
			r.Modifiers.MoveSpeedMult *= 1.18
			r.Modifiers.AttackSpeedMult *= 1.15
		end,
	},
	Warding = {
		Id = "Warding", Name = "Warding", Rarity = "Rare",
		Description = "+5 armor and +20% max health.",
		Apply = function(r)
			r.Modifiers.ArmorAdd += 5
			r.Modifiers.MaxHealthMult *= 1.20
		end,
	},
	-- Epic
	Bloodlust = {
		Id = "Bloodlust", Name = "Bloodlust", Rarity = "Epic",
		Description = "+9% lifesteal and +25% attack speed.",
		Apply = function(r)
			r.Modifiers.Lifesteal += 0.09
			r.Modifiers.AttackSpeedMult *= 1.25
		end,
	},
	SorcerersPact = {
		Id = "SorcerersPact", Name = "Sorcerer's Pact", Rarity = "Epic",
		Description = "+60% ability damage and +40 mana, but -10% max health.",
		Apply = function(r)
			r.Modifiers.AbilityDamageMult *= 1.60
			r.Modifiers.MaxManaAdd += 40
			r.Modifiers.MaxHealthMult *= 0.90
		end,
	},
	-- Legendary
	ApexPredator = {
		Id = "ApexPredator", Name = "Apex Predator", Rarity = "Legendary",
		Description = "+15% crit chance, +50% crit damage, +8% lifesteal.",
		Apply = function(r)
			r.Modifiers.CritChanceAdd += 0.15
			r.Modifiers.CritMultAdd += 0.50
			r.Modifiers.Lifesteal += 0.08
		end,
	},
	Unstoppable = {
		Id = "Unstoppable", Name = "Unstoppable", Rarity = "Legendary",
		Description = "+35% damage, +20% attack speed, +15% move speed.",
		Apply = function(r)
			r.Modifiers.DamageMult *= 1.35
			r.Modifiers.AttackSpeedMult *= 1.20
			r.Modifiers.MoveSpeedMult *= 1.15
		end,
	},
}

-- Returns a list of {value=Upgrade, weight=number} suitable for RNG:Weighted,
-- excluding upgrades the run has already maxed out.
function Upgrades.weightedPool(stacksById: { [string]: number }): { { value: Upgrade, weight: number } }
	local entries = {}
	for id, up in Upgrades do
		if type(up) ~= "table" or not up.Id then continue end
		local stacks = stacksById[id] or 0
		if up.MaxStacks and stacks >= up.MaxStacks then continue end
		table.insert(entries, { value = up, weight = RARITY_WEIGHT[up.Rarity] or 10 })
	end
	return entries
end

return Upgrades
