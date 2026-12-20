--!strict
-- SkillService
-- Each class's built-in stat spread (its identity: the Warrior's health and
-- armor, the Mage's magic...), applied to every run. Points are no longer
-- earned or spent here: permanent growth is the Soul Tree (SoulService).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SkillTree = require(ReplicatedStorage.Shared.SkillTree)

local SkillService = {}
local services

-- apply a class's skill bonuses onto a run's modifiers table (called at run start)
function SkillService:ApplyToModifiers(profile, classId: string, modifiers)
	local levels = SkillTree.defaultLevels(classId)
	modifiers.DamageMult *= (1 + (levels.AttackDamage or 0) * 0.01)
	modifiers.AttackSpeedMult *= (1 + (levels.AttackSpeed or 0) * 0.005)
	modifiers.MaxHealthMult *= (1 + (levels.Health or 0) * 0.01)
	modifiers.ArmorAdd += (levels.Armor or 0) * 0.2
	if modifiers.AbilityDamageMult ~= nil then
		modifiers.AbilityDamageMult *= (1 + (levels.MagicDamage or 0) * 0.01)
	end
	-- Mana skill -> flat max mana (PerLevel 5)
	if modifiers.MaxManaAdd ~= nil then
		modifiers.MaxManaAdd += (levels.Mana or 0) * 5
	end
end

function SkillService:Init(s)
	services = s
end

return SkillService
