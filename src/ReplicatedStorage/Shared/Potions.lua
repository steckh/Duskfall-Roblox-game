--!strict
-- Potions (Consumables)
-- Found from kills / bought in the shop, held in a small inventory, used with the
-- number keys 1-5. Effects are data-driven so RunManager can apply them:
--   HealPct        -> restore this fraction of max health immediately
--   Buff           -> temporarily mutate a RunState.Modifiers field for Duration s
-- A Buff is { Field, Mult? | Add?, Duration }. RunManager applies it, recomputes
-- stats, then reverts after Duration.

export type Buff = {
	Field: string,
	Mult: number?,
	Add: number?,
	Duration: number,
}

export type Potion = {
	Id: string,
	Name: string,
	Rarity: string,
	Color: Color3,
	Description: string,
	HealPct: number?,
	Buff: Buff?,
}

local Potions: { [string]: Potion } = {
	MinorHealth = {
		Id = "MinorHealth", Name = "Minor Health Potion", Rarity = "Common",
		Color = Color3.fromRGB(230, 70, 80), HealPct = 0.35,
		Description = "Restores 35% of your max health.",
	},
	Health = {
		Id = "Health", Name = "Health Potion", Rarity = "Uncommon",
		Color = Color3.fromRGB(255, 50, 60), HealPct = 0.60,
		Description = "Restores 60% of your max health.",
	},
	GreaterHealth = {
		Id = "GreaterHealth", Name = "Greater Health Potion", Rarity = "Rare",
		Color = Color3.fromRGB(255, 30, 90), HealPct = 1.0,
		Description = "Restores your health to full.",
	},
	Swiftness = {
		Id = "Swiftness", Name = "Swiftness Draught", Rarity = "Uncommon",
		Color = Color3.fromRGB(80, 220, 255),
		Buff = { Field = "MoveSpeedMult", Mult = 1.40, Duration = 10 },
		Description = "+40% move speed for 10 seconds.",
	},
	Rage = {
		Id = "Rage", Name = "Potion of Rage", Rarity = "Rare",
		Color = Color3.fromRGB(255, 120, 30),
		Buff = { Field = "DamageMult", Mult = 1.50, Duration = 10 },
		Description = "+50% damage for 10 seconds.",
	},
	IronSkin = {
		Id = "IronSkin", Name = "Iron Skin Tonic", Rarity = "Rare",
		Color = Color3.fromRGB(160, 180, 200),
		Buff = { Field = "ArmorAdd", Add = 6, Duration = 12 },
		Description = "+6 armor for 12 seconds.",
	},
	Haste = {
		Id = "Haste", Name = "Potion of Haste", Rarity = "Epic",
		Color = Color3.fromRGB(255, 230, 90),
		Buff = { Field = "AttackSpeedMult", Mult = 1.50, Duration = 10 },
		Description = "+50% attack speed for 10 seconds.",
	},
}

local RARITY_WEIGHT = {
	Common = 50, Uncommon = 30, Rare = 16, Epic = 7, Legendary = 2,
}

-- a random potion id, weighted by rarity (used for kill drops + shop stock)
function Potions.randomId(rng): string
	local pool = {}
	for id, p in Potions do
		if type(p) ~= "table" or not p.Rarity then continue end
		local w = RARITY_WEIGHT[p.Rarity] or 10
		for _ = 1, w do
			table.insert(pool, id)
		end
	end
	local idx = rng and rng:Int(1, #pool) or math.random(1, #pool)
	return pool[idx]
end

return Potions
