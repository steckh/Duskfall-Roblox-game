--!strict
-- Classes
-- Playable hero classes. Each has base stats, a starting weapon, and an ability.
-- UnlockCost is in meta currency (Echoes). 0 = available from the start.

export type Stats = {
	MaxHealth: number,
	Damage: number,        -- flat bonus added on top of weapon damage
	MoveSpeed: number,
	AttackSpeed: number,   -- multiplier on weapon cooldown (higher = faster)
	CritChance: number,    -- 0..1
	CritMult: number,
	Armor: number,         -- flat damage reduction per hit
}

export type Class = {
	Id: string,
	Name: string,
	Description: string,
	BaseStats: Stats,
	StartingWeapon: string,
	Ability: string,
	UnlockCost: number,
	Color: Color3,
}

local Classes: { [string]: Class } = {
	Warrior = {
		Id = "Warrior", Name = "Warrior",
		Description = "Tanky bruiser. High health and armor, swings a sword.",
		BaseStats = {
			MaxHealth = 160, Damage = 6, MoveSpeed = 22, AttackSpeed = 1.0,
			CritChance = 0.05, CritMult = 1.5, Armor = 3,
		},
		StartingWeapon = "RustySword", Ability = "Whirlwind",
		UnlockCost = 0, Color = Color3.fromRGB(200, 80, 70),
	},
	Mage = {
		Id = "Mage", Name = "Mage",
		Description = "Glass cannon. Low health, huge ranged damage.",
		BaseStats = {
			MaxHealth = 90, Damage = 10, MoveSpeed = 21, AttackSpeed = 1.0,
			CritChance = 0.08, CritMult = 1.6, Armor = 0,
		},
		StartingWeapon = "TatteredTome", Ability = "Meteor",
		UnlockCost = 0, Color = Color3.fromRGB(120, 110, 255),
	},
	Ranger = {
		Id = "Ranger", Name = "Ranger",
		Description = "Mobile archer. Fast, pierces enemies, kites well.",
		BaseStats = {
			MaxHealth = 110, Damage = 4, MoveSpeed = 24, AttackSpeed = 1.1,
			CritChance = 0.12, CritMult = 1.5, Armor = 1,
		},
		StartingWeapon = "FrayedBow", Ability = "Dash",
		UnlockCost = 0, Color = Color3.fromRGB(90, 200, 120),
	},
	Assassin = {
		Id = "Assassin", Name = "Assassin",
		Description = "Crit-focused duelist. Twin daggers, high risk/reward.",
		BaseStats = {
			MaxHealth = 100, Damage = 3, MoveSpeed = 23, AttackSpeed = 1.25,
			CritChance = 0.20, CritMult = 2.0, Armor = 0,
		},
		StartingWeapon = "WornDagger", Ability = "Shadowstep",
		UnlockCost = 750, Color = Color3.fromRGB(160, 90, 200),
	},
	Frostweaver = {
		Id = "Frostweaver", Name = "Frostweaver",
		Description = "Crowd-control specialist. Frost bursts slow everything.",
		BaseStats = {
			MaxHealth = 120, Damage = 5, MoveSpeed = 21, AttackSpeed = 1.0,
			CritChance = 0.06, CritMult = 1.5, Armor = 2,
		},
		StartingWeapon = "WornStaff", Ability = "FrostNova",
		UnlockCost = 1200, Color = Color3.fromRGB(120, 220, 255),
	},

	-- ===== new heroes =====
	Berserker = {
		Id = "Berserker", Name = "Berserker",
		Description = "Reckless powerhouse. A heavy axe that sends foes flying.",
		BaseStats = {
			MaxHealth = 180, Damage = 8, MoveSpeed = 22, AttackSpeed = 0.95,
			CritChance = 0.07, CritMult = 1.7, Armor = 2,
		},
		StartingWeapon = "ChippedAxe", Ability = "Leap",
		UnlockCost = 0, Color = Color3.fromRGB(210, 90, 50),
	},
	Duelist = {
		Id = "Duelist", Name = "Duelist",
		Description = "Elegant and quick. A spear with deadly reach and crits.",
		BaseStats = {
			MaxHealth = 110, Damage = 4, MoveSpeed = 24, AttackSpeed = 1.3,
			CritChance = 0.16, CritMult = 1.9, Armor = 1,
		},
		StartingWeapon = "BentSpear", Ability = "ThousandCuts",
		UnlockCost = 0, Color = Color3.fromRGB(220, 210, 230),
	},
	Gunslinger = {
		Id = "Gunslinger", Name = "Gunslinger",
		Description = "Trigger-happy ranged duelist. Fast flintlock shots.",
		BaseStats = {
			MaxHealth = 100, Damage = 6, MoveSpeed = 23, AttackSpeed = 1.2,
			CritChance = 0.12, CritMult = 1.8, Armor = 0,
		},
		StartingWeapon = "RustyPistol", Ability = "FanTheHammer",
		UnlockCost = 99999, Color = Color3.fromRGB(200, 170, 110),
	},
	Reaper = {
		Id = "Reaper", Name = "Reaper",
		Description = "Death incarnate. A scythe that cleaves whole crowds.",
		BaseStats = {
			MaxHealth = 130, Damage = 7, MoveSpeed = 22, AttackSpeed = 1.05,
			CritChance = 0.10, CritMult = 1.8, Armor = 2,
		},
		StartingWeapon = "DullScythe", Ability = "SoulHarvest",
		UnlockCost = 99999, Color = Color3.fromRGB(90, 90, 110),
	},
	Tempest = {
		Id = "Tempest", Name = "Tempest",
		Description = "Storm caller. Brings lightning down on everything around them.",
		BaseStats = {
			MaxHealth = 95, Damage = 9, MoveSpeed = 21, AttackSpeed = 1.0,
			CritChance = 0.08, CritMult = 1.6, Armor = 0,
		},
		StartingWeapon = "CrackedWand", Ability = "Thunderstorm",
		UnlockCost = 99999, Color = Color3.fromRGB(255, 230, 120),
	},
}

-- Stable, ordered list for UIs (dictionaries have no guaranteed order).
local Order = { "Warrior", "Mage", "Ranger", "Assassin", "Frostweaver", "Berserker", "Duelist", "Gunslinger", "Reaper", "Tempest" }

function Classes.getOrdered(): { Class }
	local list = {}
	for _, id in Order do
		table.insert(list, Classes[id])
	end
	return list
end

return Classes
