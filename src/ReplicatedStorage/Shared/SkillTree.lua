--!strict
-- SkillTree
-- Per-class stat progression (the Forge). Each class has its own skill levels,
-- spends earned points to raise them, and starts with a 100-point spread that
-- defines its identity. A class can invest up to TOTAL_CAP points total, with a
-- per-skill ceiling so you can't dump everything into one stat.
--
-- Skills feed the run's combat stats at run start (see SkillService.ApplyToModifiers):
--   AttackDamage -> +% damage        AttackSpeed -> +% attack speed
--   Health       -> +% max health    Armor       -> +flat armor
--   MagicDamage  -> +% ability dmg    Mana        -> +max mana (mana system)

local SkillTree = {}

SkillTree.TOTAL_CAP = 2000   -- max points a class may invest across all skills

export type Skill = {
	Id: string,
	Name: string,
	Description: string,
	Max: number,
	PerLevel: number,   -- numeric size of one level's bonus (for display/apply)
	Suffix: string,     -- how the bonus reads, e.g. "%" or " armor"
}

-- ordered for the UI
SkillTree.Skills = {
	{ Id = "AttackDamage", Name = "Attack Damage", Description = "Increases all damage you deal.",
		Max = 500, PerLevel = 1, Suffix = "% damage" },
	{ Id = "AttackSpeed", Name = "Attack Speed", Description = "Swing and fire faster.",
		Max = 400, PerLevel = 0.5, Suffix = "% attack speed" },
	{ Id = "Health", Name = "Max Health", Description = "Raises your maximum health.",
		Max = 500, PerLevel = 1, Suffix = "% max health" },
	{ Id = "Armor", Name = "Armor", Description = "Flat reduction to damage taken per hit.",
		Max = 300, PerLevel = 0.2, Suffix = " armor" },
	{ Id = "MagicDamage", Name = "Magic Damage", Description = "Increases your ability (magic) damage.",
		Max = 400, PerLevel = 1, Suffix = "% ability damage" },
	{ Id = "Mana", Name = "Max Mana", Description = "Raises your maximum mana. (Mana system)",
		Max = 300, PerLevel = 5, Suffix = " mana" },
}

function SkillTree.getSkill(id: string): Skill?
	for _, s in SkillTree.Skills do
		if s.Id == id then return s end
	end
	return nil
end

function SkillTree.maxFor(id: string): number
	local s = SkillTree.getSkill(id)
	return s and s.Max or 0
end

-- the 100-point starting spread per class (defines its identity)
local STARTING: { [string]: { [string]: number } } = {
	Warrior     = { Health = 40, Armor = 30, AttackDamage = 30 },
	Mage        = { MagicDamage = 45, Mana = 35, Health = 20 },
	Ranger      = { AttackSpeed = 40, AttackDamage = 40, Health = 20 },
	Assassin    = { AttackDamage = 45, AttackSpeed = 40, Health = 15 },
	Frostweaver = { MagicDamage = 35, Mana = 30, Health = 20, Armor = 15 },
	Berserker   = { AttackDamage = 50, Health = 35, Armor = 15 },
	Duelist     = { AttackSpeed = 45, AttackDamage = 35, Health = 20 },
	Gunslinger  = { AttackSpeed = 40, AttackDamage = 40, Health = 20 },
	Reaper      = { AttackDamage = 45, Health = 30, AttackSpeed = 25 },
	Tempest     = { MagicDamage = 45, Mana = 30, AttackSpeed = 25 },
}

-- a fresh copy of a class's starting skill levels (every skill present)
function SkillTree.defaultLevels(classId: string): { [string]: number }
	local out = {}
	for _, s in SkillTree.Skills do out[s.Id] = 0 end
	local preset = STARTING[classId]
	if preset then
		for id, lvl in preset do out[id] = lvl end
	end
	return out
end

-- total points currently invested across all skills
function SkillTree.totalSpent(levels: { [string]: number }): number
	local sum = 0
	for _, s in SkillTree.Skills do
		sum += (levels[s.Id] or 0)
	end
	return sum
end

return SkillTree
