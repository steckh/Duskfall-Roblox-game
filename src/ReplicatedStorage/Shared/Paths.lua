--!strict
-- Paths
-- The specialisations of each hero, opened on the Paths page of the Soul Tree.
-- A hero walks one path at a time. Each path has three steps, bought in order
-- with Soul Shards:
--   1  a calling    a passive, always on during a run
--   2  a skill      an ability of its own (key R)
--   3  a mastery    a stronger ability of its own (key T)
-- Steps are kept for good: a hero who has opened two paths can change between
-- them in the castle for nothing. The abilities are in Shared/PathAbilities.
--
-- `Apply` changes the run's modifiers (RunManager.neutralModifiers). The ones
-- only paths use: HealPower (healing and wards), SummonPower (allies' damage),
-- RaiseChance (a kill raises a skeleton), BleedChance, PoisonChance, Regen (health a second),
-- and the Lamplighter's (Server/Lamps): LampMend (health a second in the light), LampBurn (damage
-- a second to foes in it, in shares of the hero's power), DarkBonus (more damage out of the light),
-- and the Hollow's (Server/Hunger): HungerKill, HungerGuard, HungerKept, HungerSplit.

export type Path = {
	Id: string, Name: string, Role: string, Color: Color3, Icon: string,
	Calling: string, Text: string, Apply: (any) -> (),
	Skill: string, Mastery: string,
	Class: string?,
}

local Paths = {}

Paths.COSTS = { 2, 4, 6 } -- shards for each step
Paths.KEYS = { "", "R", "T" }

local rgb = Color3.fromRGB

-- short ways to write a calling: multiply or add to one modifier
local function mul(m: any, field: string, by: number) m[field] = (m[field] or 1) * by end
local function add(m: any, field: string, by: number) m[field] = (m[field] or 0) + by end

local LIST: { [string]: { Path } } = {
	Warrior = {
		{ Id = "Paladin", Name = "Paladin", Role = "Holy protector", Color = rgb(255, 214, 110), Icon = "heartplus",
			Calling = "Oath of Light", Text = "Healing and wards are 25% stronger, and you slowly mend wounds in a run.",
			Apply = function(m) mul(m, "HealPower", 1.25); add(m, "Regen", 0.003) end,
			Skill = "HolyLight", Mastery = "Consecration" },
		{ Id = "Knight", Name = "Knight", Role = "Immovable shield", Color = rgb(150, 190, 235), Icon = "shield",
			Calling = "Plated", Text = "+8 armor and 6% less damage taken.",
			Apply = function(m) add(m, "ArmorAdd", 8); add(m, "DamageReductionPct", 0.06) end,
			Skill = "ShieldCharge", Mastery = "Bulwark" },
		{ Id = "Warlord", Name = "Warlord", Role = "Leader of the charge", Color = rgb(235, 90, 70), Icon = "crown",
			Calling = "Battle-hardened", Text = "+10% damage and +6% attack speed.",
			Apply = function(m) mul(m, "DamageMult", 1.1); mul(m, "AttackSpeedMult", 1.06) end,
			Skill = "WarCry", Mastery = "SwordRain" },
		{ Id = "Duelist", Name = "Duelist", Role = "Parry and answer", Color = rgb(240, 220, 160), Icon = "sword",
			Calling = "Measured", Text = "+5% critical chance, +4% dodge chance and +6% attack speed.",
			Apply = function(m) add(m, "CritChanceAdd", 0.05); add(m, "DodgeChance", 0.04); mul(m, "AttackSpeedMult", 1.06) end,
			Skill = "Riposte", Mastery = "PerfectLunge" },
	},
	Mage = {
		{ Id = "Arcanist", Name = "Arcanist", Role = "Pure arcane power", Color = rgb(185, 120, 255), Icon = "staff",
			Calling = "Deep Well", Text = "+30 mana, and mana returns 25% faster.",
			Apply = function(m) add(m, "MaxManaAdd", 30); mul(m, "ManaRegenMult", 1.25) end,
			Skill = "ArcaneBarrage", Mastery = "Singularity" },
		{ Id = "Necromancer", Name = "Necromancer", Role = "Raises the dead", Color = rgb(120, 230, 150), Icon = "skull",
			Calling = "Grave Bond", Text = "Each foe you kill has a 12% chance to rise as a skeleton that fights for you.",
			Apply = function(m) add(m, "RaiseChance", 0.12) end,
			Skill = "RaiseDead", Mastery = "BoneColossus" },
		{ Id = "Warlock", Name = "Warlock", Role = "Curses and hellfire", Color = rgb(255, 95, 60), Icon = "eye",
			Calling = "Fel Brand", Text = "10% chance to burn foes on hit, and burning foes take 12% more damage.",
			Apply = function(m) add(m, "BurnChance", 0.1); add(m, "BurnVuln", 0.12) end,
			Skill = "Hex", Mastery = "Hellgate" },
		{ Id = "Lifeweaver", Name = "Lifeweaver", Role = "Healer mage", Color = rgb(130, 240, 190), Icon = "heart",
			Calling = "Green Thread", Text = "Healing is 30% stronger, and you slowly mend wounds in a run.",
			Apply = function(m) mul(m, "HealPower", 1.3); add(m, "Regen", 0.004) end,
			Skill = "MendingWave", Mastery = "Sanctuary" },
	},
	Ranger = {
		{ Id = "Beastmaster", Name = "Beastmaster", Role = "Fights beside wolves", Color = rgb(190, 150, 90), Icon = "claw",
			Calling = "Pack Leader", Text = "Your allies hit 25% harder, and you move 5% faster.",
			Apply = function(m) mul(m, "SummonPower", 1.25); mul(m, "MoveSpeedMult", 1.05) end,
			Skill = "CallWolf", Mastery = "WildHunt" },
		{ Id = "Sharpshooter", Name = "Sharpshooter", Role = "One shot, one kill", Color = rgb(255, 225, 130), Icon = "target",
			Calling = "Steady Hand", Text = "+6% critical chance and +20% critical damage.",
			Apply = function(m) add(m, "CritChanceAdd", 0.06); add(m, "CritMultAdd", 0.2) end,
			Skill = "HeartPiercer", Mastery = "ArrowStorm" },
		{ Id = "Trapper", Name = "Trapper", Role = "Snares and mines", Color = rgb(140, 200, 100), Icon = "spikes",
			Calling = "Barbed Tips", Text = "12% chance to make foes bleed on hit.",
			Apply = function(m) add(m, "BleedChance", 0.12) end,
			Skill = "SnareTrap", Mastery = "Minefield" },
	},
	Assassin = {
		{ Id = "Shadowdancer", Name = "Shadowdancer", Role = "Smoke and mirrors", Color = rgb(150, 110, 235), Icon = "ghost",
			Calling = "Light Feet", Text = "+6% dodge chance, and your roll returns 10% sooner.",
			Apply = function(m) add(m, "DodgeChance", 0.06); mul(m, "RollCooldownMult", 0.9) end,
			Skill = "SmokeVeil", Mastery = "ShadowClones" },
		{ Id = "Venomblade", Name = "Venomblade", Role = "Poison and patience", Color = rgb(150, 220, 70), Icon = "flask",
			Calling = "Coated Blades", Text = "15% chance to poison foes on hit.",
			Apply = function(m) add(m, "PoisonChance", 0.15) end,
			Skill = "PoisonFlask", Mastery = "ToxicBloom" },
		{ Id = "Nightblade", Name = "Nightblade", Role = "Marks and executes", Color = rgb(225, 60, 80), Icon = "dagger",
			Calling = "Cold Finish", Text = "+20% damage to foes below 35% health.",
			Apply = function(m) add(m, "ExecuteBonus", 0.2) end,
			Skill = "DeathMark", Mastery = "Execution" },
		{ Id = "Bladedancer", Name = "Bladedancer", Role = "Never stands still", Color = rgb(255, 130, 170), Icon = "wing",
			Calling = "Flow", Text = "+6% attack speed and +5% move speed.",
			Apply = function(m) mul(m, "AttackSpeedMult", 1.06); mul(m, "MoveSpeedMult", 1.05) end,
			Skill = "BladeDance", Mastery = "PhantomBlades" },
	},
	Frostweaver = {
		{ Id = "Cryomancer", Name = "Cryomancer", Role = "Ice and blizzards", Color = rgb(150, 220, 255), Icon = "orb",
			Calling = "Bitter Cold", Text = "+10% ability damage and a 10% chance to chill foes on hit.",
			Apply = function(m) mul(m, "AbilityDamageMult", 1.1); add(m, "ChillChance", 0.1) end,
			Skill = "IceLance", Mastery = "Blizzard" },
		{ Id = "Glacier", Name = "Glacier Warden", Role = "Armored in ice", Color = rgb(110, 170, 230), Icon = "ward",
			Calling = "Permafrost", Text = "+10% health and +5 armor.",
			Apply = function(m) mul(m, "MaxHealthMult", 1.1); add(m, "ArmorAdd", 5) end,
			Skill = "IceArmor", Mastery = "Avalanche" },
		{ Id = "Wintercaller", Name = "Wintercaller", Role = "Spirits of winter", Color = rgb(200, 235, 255), Icon = "star",
			Calling = "Winter's Kin", Text = "Your allies hit 25% harder.",
			Apply = function(m) mul(m, "SummonPower", 1.25) end,
			Skill = "FrostWisps", Mastery = "IceGolem" },
	},
	Berserker = {
		{ Id = "Ravager", Name = "Ravager", Role = "Blood and frenzy", Color = rgb(225, 45, 45), Icon = "drop",
			Calling = "Red Mist", Text = "+3% lifesteal and a 10% chance to make foes bleed on hit.",
			Apply = function(m) add(m, "Lifesteal", 0.03); add(m, "BleedChance", 0.1) end,
			Skill = "BloodRage", Mastery = "Carnage" },
		{ Id = "Jarl", Name = "Jarl", Role = "Calls the ancestors", Color = rgb(120, 190, 230), Icon = "helm",
			Calling = "Old Blood", Text = "+8% health, and your allies hit 15% harder.",
			Apply = function(m) mul(m, "MaxHealthMult", 1.08); mul(m, "SummonPower", 1.15) end,
			Skill = "WarHorn", Mastery = "Ancestors" },
		{ Id = "Earthshaker", Name = "Earthshaker", Role = "Breaks the ground", Color = rgb(215, 150, 80), Icon = "hammer",
			Calling = "Heavy Tread", Text = "+12% ability damage.",
			Apply = function(m) mul(m, "AbilityDamageMult", 1.12) end,
			Skill = "Fissure", Mastery = "Worldbreaker" },
	},
	Gunslinger = {
		{ Id = "Outlaw", Name = "Outlaw", Role = "Fast hands", Color = rgb(240, 190, 90), Icon = "star",
			Calling = "Itchy Trigger", Text = "+8% attack speed and +3% critical chance.",
			Apply = function(m) mul(m, "AttackSpeedMult", 1.08); add(m, "CritChanceAdd", 0.03) end,
			Skill = "DeadMansHand", Mastery = "HighNoon" },
		{ Id = "Engineer", Name = "Engineer", Role = "Turrets and gadgets", Color = rgb(110, 210, 220), Icon = "cog",
			Calling = "Tinkerer", Text = "Your turrets hit 25% harder.",
			Apply = function(m) mul(m, "SummonPower", 1.25) end,
			Skill = "SentryTurret", Mastery = "TeslaTower" },
		{ Id = "Demolitionist", Name = "Demolitionist", Role = "Bigger booms", Color = rgb(255, 130, 50), Icon = "bomb",
			Calling = "Short Fuse", Text = "8% chance for foes you kill to explode.",
			Apply = function(m) add(m, "ExplodeOnKillChance", 0.08) end,
			Skill = "Dynamite", Mastery = "CarpetBomb" },
	},
	Reaper = {
		{ Id = "Soulbinder", Name = "Soulbinder", Role = "Commands the lost", Color = rgb(110, 230, 215), Icon = "orb",
			Calling = "Tether", Text = "Your allies hit 20% harder, and healing is 10% stronger.",
			Apply = function(m) mul(m, "SummonPower", 1.2); mul(m, "HealPower", 1.1) end,
			Skill = "SoulDrain", Mastery = "SpectralLegion" },
		{ Id = "Executioner", Name = "Executioner", Role = "Ends what's wounded", Color = rgb(215, 60, 70), Icon = "axe",
			Calling = "Headsman", Text = "+25% damage to foes below 35% health.",
			Apply = function(m) add(m, "ExecuteBonus", 0.25) end,
			Skill = "GrimCleave", Mastery = "Doom" },
		{ Id = "Phantom", Name = "Phantom", Role = "Walks between", Color = rgb(170, 150, 230), Icon = "ghost",
			Calling = "Half Here", Text = "+6% dodge chance and +4% move speed.",
			Apply = function(m) add(m, "DodgeChance", 0.06); mul(m, "MoveSpeedMult", 1.04) end,
			Skill = "WraithForm", Mastery = "Nightfall" },
	},
	Tempest = {
		{ Id = "Stormcaller", Name = "Stormcaller", Role = "Lightning without end", Color = rgb(140, 190, 255), Icon = "bolt",
			Calling = "Conductor", Text = "10% chance for hits to arc to nearby foes.",
			Apply = function(m) add(m, "ChainChance", 0.1) end,
			Skill = "BallLightning", Mastery = "EyeOfTheStorm" },
		{ Id = "Windwalker", Name = "Windwalker", Role = "Rides the gale", Color = rgb(170, 240, 210), Icon = "wing",
			Calling = "Tailwind", Text = "+7% move speed, and your roll returns 10% sooner.",
			Apply = function(m) mul(m, "MoveSpeedMult", 1.07); mul(m, "RollCooldownMult", 0.9) end,
			Skill = "GaleBurst", Mastery = "Cyclone" },
		{ Id = "Thunderlord", Name = "Thunderlord", Role = "Falls like thunder", Color = rgb(255, 230, 110), Icon = "fist",
			Calling = "Grounded", Text = "+8% health and +8% ability damage.",
			Apply = function(m) mul(m, "MaxHealthMult", 1.08); mul(m, "AbilityDamageMult", 1.08) end,
			Skill = "StaticField", Mastery = "Thunderfall" },
	},
	Lamplighter = {
		{ Id = "Beacon", Name = "Beacon", Role = "Keeps friends safe", Color = rgb(255, 214, 120), Icon = "lamp",
			Calling = "Warm Windows", Text = "Healing and wards are 20% stronger. Wounded heroes slowly mend in your lamps' light, up to 10% health a floor.",
			Apply = function(m) mul(m, "HealPower", 1.2); add(m, "LampMend", 0.004) end,
			Skill = "Lampguard", Mastery = "GreatBeacon" },
		{ Id = "Wildfire", Name = "Wildfire", Role = "Lamps that burn", Color = rgb(255, 112, 44), Icon = "flame",
			Calling = "Spilled Oil", Text = "8% chance to burn foes on hit, and foes in your lamps' light burn.",
			Apply = function(m) add(m, "BurnChance", 0.08); add(m, "LampBurn", 0.25) end,
			Skill = "OilAndSpark", Mastery = "EveryFlame" },
		{ Id = "Snuffer", Name = "Snuffer", Role = "Puts lights out", Color = rgb(124, 134, 200), Icon = "eye",
			Calling = "Used to the Dark", Text = "+15% damage while you stand outside all lamplight.",
			Apply = function(m) add(m, "DarkBonus", 0.15) end,
			Skill = "SnuffOut", Mastery = "LightsOut" },
	},
	Hollow = {
		{ Id = "Beast", Name = "Beast", Role = "Stays changed", Color = rgb(226, 74, 84), Icon = "claw",
			Calling = "Not Yet", Text = "Each kill while you are changed keeps it out 1s longer, up to 6s more.",
			Apply = function(m) add(m, "HungerKill", 1) end,
			Skill = "Maul", Mastery = "OffTheChain" },
		{ Id = "Jailer", Name = "Warden", Role = "Keeps it on a leash", Color = rgb(130, 150, 214), Icon = "shield",
			Calling = "Short Leash", Text = "You take 12% less damage while changed, and a third of your hunger is left when you change back.",
			Apply = function(m) add(m, "HungerGuard", 0.12); add(m, "HungerKept", 0.33) end,
			Skill = "Leash", Mastery = "BlackGround" },
		{ Id = "Swarm", Name = "Swarm", Role = "Comes apart", Color = rgb(156, 104, 240), Icon = "twin",
			Calling = "Loose Ends", Text = "Two small shadows tear loose when you change, and 12% of your kills free another. They fight for you for 8s.",
			Apply = function(m) add(m, "HungerSplit", 0.12) end,
			Skill = "Scatter", Mastery = "ManyMouths" },
	},
}

Paths.ByClass = LIST
Paths.ById = {} :: { [string]: Path }
Paths.ByAbility = {} :: { [string]: Path }
for classId, list in LIST do
	for _, p in list do
		p.Class = classId
		Paths.ById[p.Id] = p
		Paths.ByAbility[p.Skill] = p
		Paths.ByAbility[p.Mastery] = p
	end
end

-- ===== a hero's paths on the profile =====
-- soul.Paths[classId] = { Active = pathId?, Steps = { [pathId] = 0..3 } }

function Paths.of(soul: any, classId: string): (Path?, number)
	local mine = type(soul.Paths) == "table" and soul.Paths[classId]
	local path = mine and mine.Active and Paths.ById[mine.Active] or nil
	if not path or path.Class ~= classId then return nil, 0 end
	return path, math.clamp((mine.Steps or {})[path.Id] or 0, 0, 3)
end

-- the abilities the hero's path has taught them, in slot order (R, then T)
function Paths.learned(soul: any, classId: string): { string }
	local path, steps = Paths.of(soul, classId)
	local out = {}
	if path and steps >= 2 then table.insert(out, path.Skill) end
	if path and steps >= 3 then table.insert(out, path.Mastery) end
	return out
end

-- every shard spent on paths, for a Soul Rewind
function Paths.spent(soul: any): number
	local total = 0
	for _, mine in type(soul.Paths) == "table" and soul.Paths or {} do
		for id, n in mine.Steps or {} do
			if Paths.ById[id] then
				for i = 1, math.min(n, #Paths.COSTS) do total += Paths.COSTS[i] end
			end
		end
	end
	return total
end

return Paths
