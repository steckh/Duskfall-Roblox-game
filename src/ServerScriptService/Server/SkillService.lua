--!strict
-- SkillService
-- Server side of the Forge skill tree. Validates point spending, sends the panel
-- payload to the client, applies skill bonuses to a run's modifiers at run start,
-- and awards earned points at the end of a run.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SkillTree = require(ReplicatedStorage.Shared.SkillTree)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Net = require(ReplicatedStorage.Shared.Net)

local SkillService = {}
local services

-- build the payload describing a class's tree for the client UI
local function buildPayload(profile, classId: string)
	local levels = (profile.SkillLevels and profile.SkillLevels[classId]) or SkillTree.defaultLevels(classId)
	local unspent = (profile.SkillPoints and profile.SkillPoints[classId]) or 0
	local skills = {}
	for _, s in SkillTree.Skills do
		local lvl = levels[s.Id] or 0
		local total = lvl * s.PerLevel
		-- tidy number formatting (drop trailing .0)
		local num = (total == math.floor(total)) and string.format("%d", total) or string.format("%.1f", total)
		table.insert(skills, {
			id = s.Id, name = s.Name, description = s.Description,
			level = lvl, max = s.Max,
			bonusText = "+" .. num .. s.Suffix,
		})
	end
	return {
		open = true,
		className = (Classes[classId] and Classes[classId].Name) or classId,
		classId = classId,
		unspent = unspent,
		totalSpent = SkillTree.totalSpent(levels),
		totalCap = SkillTree.TOTAL_CAP,
		skills = skills,
	}
end

-- send the panel for the player's currently selected class
function SkillService:OpenFor(player)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local classId = services.RunManager:GetSelectedClass(player)
	Net:Get(Net.Names.SkillData):FireClient(player, buildPayload(profile, classId))
end

-- spend one point to raise a skill (validates cap + per-skill ceiling + balance)
function SkillService:Upgrade(player, skillId: string)
	if services.RunManager:GetRunState(player) then return end  -- not during a run
	local profile = services.DataService:Get(player)
	if not profile then return end
	local skill = SkillTree.getSkill(skillId)
	if not skill then return end
	local classId = services.RunManager:GetSelectedClass(player)

	profile.SkillLevels = profile.SkillLevels or {}
	profile.SkillPoints = profile.SkillPoints or {}
	profile.SkillLevels[classId] = profile.SkillLevels[classId] or SkillTree.defaultLevels(classId)
	local levels = profile.SkillLevels[classId]
	local unspent = profile.SkillPoints[classId] or 0

	if unspent <= 0 then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "No skill points to spend.", rarity = "Common" })
		Net:Get(Net.Names.SkillData):FireClient(player, buildPayload(profile, classId))
		return
	end
	if (levels[skillId] or 0) >= skill.Max then
		Net:Get(Net.Names.Notify):FireClient(player, { text = skill.Name .. " is maxed.", rarity = "Common" })
		return
	end
	if SkillTree.totalSpent(levels) >= SkillTree.TOTAL_CAP then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "This class is at the level cap.", rarity = "Common" })
		return
	end

	levels[skillId] = (levels[skillId] or 0) + 1
	profile.SkillPoints[classId] = unspent - 1
	Net:Get(Net.Names.SkillData):FireClient(player, buildPayload(profile, classId))
end

-- apply a class's skill bonuses onto a run's modifiers table (called at run start)
function SkillService:ApplyToModifiers(profile, classId: string, modifiers)
	local levels = profile.SkillLevels and profile.SkillLevels[classId]
	if not levels then return end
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

-- award skill points to the class a player just finished a run with
function SkillService:AwardPoints(player, classId: string, floorsReached: number, kills: number)
	local profile = services.DataService:Get(player)
	if not profile then return 0 end
	profile.SkillPoints = profile.SkillPoints or {}
	local earned = math.max(1, floorsReached * 2 + math.floor((kills or 0) / 5))
	profile.SkillPoints[classId] = (profile.SkillPoints[classId] or 0) + earned
	return earned
end

function SkillService:Init(s)
	services = s
end

return SkillService
