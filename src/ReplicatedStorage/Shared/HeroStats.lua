--!strict
-- HeroStats
-- What sets one hero apart from another, as the hero screens show it: real
-- numbers at the start of a run (base stats, the class's built-in spread and
-- its first weapon, no gear), and how each ranks among all the heroes.

local Classes = require(script.Parent.Classes)
local SkillTree = require(script.Parent.SkillTree)
local Weapons = require(script.Parent.Weapons)

local HeroStats = {}

export type Row = { Id: string, Name: string, Icon: string, Text: string, Value: number, Rank: number }

HeroStats.ROWS = {
	{ Id = "Health", Name = "Health", Icon = "heart", Format = "%.0f" },
	{ Id = "Hit", Name = "Damage", Icon = "sword", Format = "%.0f" },
	{ Id = "Rate", Name = "Attack speed", Icon = "bolt", Format = "%.1f/s" },
	{ Id = "Speed", Name = "Move speed", Icon = "boot", Format = "%.0f" },
	{ Id = "Armor", Name = "Armor", Icon = "shield", Format = "%.0f" },
}

local function measure(class: any): { [string]: number }
	local b, own = class.BaseStats, SkillTree.defaultLevels(class.Id) -- see SkillService
	local w: any = Weapons[class.StartingWeapon]
	return {
		Health = math.floor(b.MaxHealth * (1 + own.Health * 0.01)),
		Hit = (w.Damage + b.Damage) * (1 + own.AttackDamage * 0.01),
		Rate = b.AttackSpeed * (1 + own.AttackSpeed * 0.005) / w.Cooldown,
		Speed = b.MoveSpeed,
		Armor = b.Armor + own.Armor * 0.2,
	}
end

local all: { [string]: { [string]: number } } = {}
local low: { [string]: number }, high: { [string]: number } = {}, {}
for _, class in Classes.getOrdered() do
	local m = measure(class)
	all[class.Id] = m
	for id, v in m do
		low[id] = math.min(low[id] or v, v)
		high[id] = math.max(high[id] or v, v)
	end
end

-- the rows for one hero; Rank runs from 0.12 (the lowest hero) to 1 (the best)
function HeroStats.of(classId: string): { Row }
	local out = {}
	local m = all[classId]
	if not m then return out end
	for _, r in HeroStats.ROWS do
		local v, span = m[r.Id], high[r.Id] - low[r.Id]
		table.insert(out, {
			Id = r.Id, Name = r.Name, Icon = r.Icon, Value = v, Text = r.Format:format(v),
			Rank = 0.12 + 0.88 * (span > 0 and (v - low[r.Id]) / span or 1),
		})
	end
	return out
end

return HeroStats
