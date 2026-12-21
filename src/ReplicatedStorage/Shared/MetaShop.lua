--!strict
-- MetaShop
-- Permanent upgrades bought between runs with Echoes. These persist forever and
-- apply to the start of EVERY future run (classic roguelite meta-progression,
-- e.g. Hades' Mirror). Each upgrade has levels with rising cost and effect.

export type MetaUpgrade = {
	Id: string,
	Name: string,
	Description: string,
	MaxLevel: number,
	BaseCost: number,
	CostGrowth: number,        -- cost = BaseCost * CostGrowth^level
	PerLevel: number,          -- effect magnitude per level (interpreted by RunManager)
	Field: string,             -- which run modifier/stat it boosts
}

local MetaShop: { [string]: MetaUpgrade } = {
	Health = {
		Id = "Health", Name = "Fortitude", Field = "MaxHealthMult",
		Description = "+5% max health per level.",
		MaxLevel = 10, BaseCost = 100, CostGrowth = 1.5, PerLevel = 0.05,
	},
	Damage = {
		Id = "Damage", Name = "Might", Field = "DamageMult",
		Description = "+4% damage per level.",
		MaxLevel = 10, BaseCost = 120, CostGrowth = 1.5, PerLevel = 0.04,
	},
	Crit = {
		Id = "Crit", Name = "Precision", Field = "CritChanceAdd",
		Description = "+2% crit chance per level.",
		MaxLevel = 8, BaseCost = 150, CostGrowth = 1.6, PerLevel = 0.02,
	},
	Speed = {
		Id = "Speed", Name = "Fleetfoot", Field = "MoveSpeedMult",
		Description = "+3% move speed per level.",
		MaxLevel = 6, BaseCost = 100, CostGrowth = 1.5, PerLevel = 0.03,
	},
	Gold = {
		Id = "Gold", Name = "Fortune", Field = "GoldMult",
		Description = "+8% gold per level.",
		MaxLevel = 6, BaseCost = 130, CostGrowth = 1.5, PerLevel = 0.08,
	},
	StartLevel = {
		Id = "StartLevel", Name = "Head Start", Field = "StartingLevel",
		Description = "Start each run +1 level higher (a boon every 2 levels).",
		MaxLevel = 4, BaseCost = 400, CostGrowth = 2.0, PerLevel = 1,
	},
}

local Order = { "Health", "Damage", "Crit", "Speed", "Gold", "StartLevel" }

function MetaShop.getOrdered(): { MetaUpgrade }
	local list = {}
	for _, id in Order do
		table.insert(list, MetaShop[id])
	end
	return list
end

function MetaShop.costFor(id: string, currentLevel: number): number
	local up = MetaShop[id]
	if not up then return math.huge end
	if currentLevel >= up.MaxLevel then return math.huge end
	return math.floor(up.BaseCost * (up.CostGrowth ^ currentLevel))
end

return MetaShop
