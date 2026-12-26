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
		Description = "The wall. Most health and armor, but slow on their feet.",
		BaseStats = {
			MaxHealth = 180, Damage = 6, MoveSpeed = 20, AttackSpeed = 0.95,
			CritChance = 0.05, CritMult = 1.5, Armor = 5,
		},
		StartingWeapon = "RustySword", Ability = "Whirlwind",
		UnlockCost = 0, Color = Color3.fromRGB(200, 80, 70),
	},
	Mage = {
		Id = "Mage", Name = "Mage",
		Description = "Glass cannon. Slow casts that hit hard from afar, and little health.",
		BaseStats = {
			MaxHealth = 90, Damage = 13, MoveSpeed = 20, AttackSpeed = 0.85,
			CritChance = 0.08, CritMult = 1.7, Armor = 0,
		},
		StartingWeapon = "TatteredTome", Ability = "Meteor",
		UnlockCost = 0, Color = Color3.fromRGB(120, 110, 255),
	},
	Ranger = {
		Id = "Ranger", Name = "Ranger",
		Description = "The fastest hero. Quick, light arrows; stay out of reach.",
		BaseStats = {
			MaxHealth = 110, Damage = 5, MoveSpeed = 27, AttackSpeed = 1.2,
			CritChance = 0.12, CritMult = 1.5, Armor = 1,
		},
		StartingWeapon = "FrayedBow", Ability = "Dash",
		UnlockCost = 0, Color = Color3.fromRGB(90, 200, 120),
	},
	Assassin = {
		Id = "Assassin", Name = "Assassin",
		Description = "A blur of twin daggers. Fastest attacks, big crits, little health.",
		BaseStats = {
			MaxHealth = 110, Damage = 3, MoveSpeed = 26, AttackSpeed = 1.4,
			CritChance = 0.20, CritMult = 2.0, Armor = 2,
		},
		StartingWeapon = "WornDagger", Ability = "Shadowstep",
		UnlockCost = 750, Color = Color3.fromRGB(160, 90, 200),
	},
	Frostweaver = {
		Id = "Frostweaver", Name = "Frostweaver",
		Description = "Crowd-control specialist. Frost bursts slow everything.",
		BaseStats = {
			MaxHealth = 140, Damage = 8, MoveSpeed = 20, AttackSpeed = 1.0,
			CritChance = 0.06, CritMult = 1.5, Armor = 4,
		},
		StartingWeapon = "WornStaff", Ability = "FrostNova",
		UnlockCost = 1200, Color = Color3.fromRGB(120, 220, 255),
	},

	Lamplighter = {
		Id = "Lamplighter", Name = "Lamplighter",
		Description = "Swings a lantern on a chain and plants lamps. Allies are stronger in their light, foes weaker.",
		-- a support: little damage, so it is second only to the Warrior in staying alive
		BaseStats = {
			MaxHealth = 170, Damage = 8, MoveSpeed = 21, AttackSpeed = 1.0,
			CritChance = 0.06, CritMult = 1.5, Armor = 4,
		},
		StartingWeapon = "StableLantern", Ability = "Waylight",
		UnlockCost = 1000, Color = Color3.fromRGB(255, 186, 84),
	},

	Hollow = {
		Id = "Hollow", Name = "Hollow",
		Description = "Half taken by the Dusk. Claw at foes to feed it, then let it out and become the monster for a while.",
		BaseStats = {
			MaxHealth = 135, Damage = 5, MoveSpeed = 24, AttackSpeed = 1.1,
			CritChance = 0.08, CritMult = 1.7, Armor = 2,
		},
		StartingWeapon = "CellarHooks", Ability = "LetItOut",
		UnlockCost = 1500, Color = Color3.fromRGB(150, 90, 235),
	},

	-- ===== new heroes =====
	Berserker = {
		Id = "Berserker", Name = "Berserker",
		Description = "Slow, crushing axe blows on quick feet. Healthy, but no armor.",
		BaseStats = {
			MaxHealth = 155, Damage = 13, MoveSpeed = 24, AttackSpeed = 0.8,
			CritChance = 0.07, CritMult = 1.8, Armor = 0,
		},
		StartingWeapon = "ChippedAxe", Ability = "Leap",
		UnlockCost = 0, Color = Color3.fromRGB(210, 90, 50),
	},
	Gunslinger = {
		Id = "Gunslinger", Name = "Gunslinger",
		Description = "Trigger-happy ranged duelist. Fast flintlock shots.",
		BaseStats = {
			MaxHealth = 95, Damage = 4, MoveSpeed = 23, AttackSpeed = 1.35,
			CritChance = 0.12, CritMult = 1.8, Armor = 0,
		},
		StartingWeapon = "RustyPistol", Ability = "FanTheHammer",
		UnlockCost = 99999, Color = Color3.fromRGB(200, 170, 110),
	},
	Reaper = {
		Id = "Reaper", Name = "Reaper",
		Description = "Death incarnate. A scythe that cleaves whole crowds.",
		BaseStats = {
			MaxHealth = 135, Damage = 10, MoveSpeed = 21, AttackSpeed = 0.92,
			CritChance = 0.12, CritMult = 1.9, Armor = 2,
		},
		StartingWeapon = "DullScythe", Ability = "SoulHarvest",
		UnlockCost = 99999, Color = Color3.fromRGB(90, 90, 110),
	},
	Tempest = {
		Id = "Tempest", Name = "Tempest",
		Description = "Storm caller. Brings lightning down on everything around them.",
		BaseStats = {
			MaxHealth = 90, Damage = 6, MoveSpeed = 24, AttackSpeed = 1.2,
			CritChance = 0.08, CritMult = 1.6, Armor = 0,
		},
		StartingWeapon = "CrackedWand", Ability = "Thunderstorm",
		UnlockCost = 99999, Color = Color3.fromRGB(255, 230, 120),
	},
}

-- Stable, ordered list for UIs (dictionaries have no guaranteed order).
local Order = { "Warrior", "Mage", "Ranger", "Assassin", "Lamplighter", "Hollow", "Frostweaver", "Berserker", "Gunslinger", "Reaper", "Tempest" }

function Classes.getOrdered(): { Class }
	local list = {}
	for _, id in Order do
		table.insert(list, Classes[id])
	end
	return list
end

return Classes
