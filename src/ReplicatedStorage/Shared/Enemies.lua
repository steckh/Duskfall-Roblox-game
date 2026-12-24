--!strict
-- Enemies
-- Base stat definitions. EnemyService scales these by floor difficulty at spawn.
-- Tier is used to decide which enemies are allowed to appear on which floors.

export type Enemy = {
	Id: string,
	Name: string,
	MaxHealth: number,
	Damage: number,
	MoveSpeed: number,
	AttackRange: number,
	AttackCooldown: number,
	XP: number,
	Gold: number,
	Color: Color3,
	Size: Vector3,
	Tier: number,        -- minimum floor "tier" this enemy belongs to
	IsBoss: boolean?,
	Ranged: boolean?,    -- if true, attacks from AttackRange with a projectile
	Behavior: string?,   -- special move (see EnemyMoves): charge, leap, stomp, fan, blink, summon, split
	Visual: string?,     -- asset name under Assets/Enemies when it differs from Id
	Minion: boolean?,    -- spawned by another enemy; never in floor pools, never elite
}

local Enemies: { [string]: Enemy } = {
	Slime = {
		Id = "Slime", Name = "Slime", MaxHealth = 30, Damage = 6,
		MoveSpeed = 9, AttackRange = 5, AttackCooldown = 1.2,
		XP = 8, Gold = 4, Color = Color3.fromRGB(100, 220, 120),
		Size = Vector3.new(3, 3, 3), Tier = 1,
	},
	Skeleton = {
		Id = "Skeleton", Name = "Skeleton", MaxHealth = 45, Damage = 10,
		MoveSpeed = 12, AttackRange = 5, AttackCooldown = 1.0,
		XP = 12, Gold = 6, Color = Color3.fromRGB(220, 220, 200),
		Size = Vector3.new(2.5, 5, 2.5), Tier = 1,
	},
	Archer = {
		Id = "Archer", Name = "Bone Archer", MaxHealth = 35, Damage = 12,
		MoveSpeed = 10, AttackRange = 45, AttackCooldown = 1.8,
		XP = 16, Gold = 8, Color = Color3.fromRGB(200, 180, 140),
		Size = Vector3.new(2.5, 5, 2.5), Tier = 2, Ranged = true,
	},
	Brute = {
		Id = "Brute", Name = "Brute", MaxHealth = 120, Damage = 22,
		MoveSpeed = 8, AttackRange = 6, AttackCooldown = 1.6,
		XP = 30, Gold = 18, Color = Color3.fromRGB(180, 70, 70),
		Size = Vector3.new(4, 7, 4), Tier = 3,
	},
	Wraith = {
		Id = "Wraith", Name = "Wraith", MaxHealth = 70, Damage = 16,
		MoveSpeed = 16, AttackRange = 5, AttackCooldown = 0.9,
		XP = 26, Gold = 14, Color = Color3.fromRGB(140, 120, 200),
		Size = Vector3.new(3, 6, 3), Tier = 4,
	},

	-- ===== Bosses =====
	Boss_SlimeKing = {
		Id = "Boss_SlimeKing", Name = "The Slime King", MaxHealth = 600,
		Damage = 24, MoveSpeed = 7, AttackRange = 8, AttackCooldown = 1.4,
		XP = 150, Gold = 120, Color = Color3.fromRGB(60, 200, 90),
		Size = Vector3.new(8, 8, 8), Tier = 1, IsBoss = true,
	},
	-- ===== expanded enemy roster =====
	Bat = {
		Id = "Bat", Name = "Cave Bat", MaxHealth = 22, Damage = 7,
		MoveSpeed = 20, AttackRange = 4, AttackCooldown = 0.8,
		XP = 9, Gold = 5, Color = Color3.fromRGB(90, 70, 90),
		Size = Vector3.new(2.5, 2, 3.5), Tier = 1,
	},
	Spider = {
		Id = "Spider", Name = "Venom Spider", MaxHealth = 40, Damage = 13,
		MoveSpeed = 15, AttackRange = 5, AttackCooldown = 1.0,
		XP = 15, Gold = 9, Color = Color3.fromRGB(60, 40, 70),
		Size = Vector3.new(4, 2.5, 4), Tier = 2,
	},
	Cultist = {
		Id = "Cultist", Name = "Cultist", MaxHealth = 55, Damage = 18,
		MoveSpeed = 11, AttackRange = 50, AttackCooldown = 2.0,
		XP = 22, Gold = 13, Color = Color3.fromRGB(120, 40, 120),
		Size = Vector3.new(2.5, 5, 2.5), Tier = 3, Ranged = true,
	},
	Golem = {
		Id = "Golem", Name = "Stone Golem", MaxHealth = 220, Damage = 30,
		MoveSpeed = 6, AttackRange = 7, AttackCooldown = 1.9,
		XP = 44, Gold = 28, Color = Color3.fromRGB(110, 110, 120),
		Size = Vector3.new(5, 8, 5), Tier = 4,
	},
	Sorcerer = {
		Id = "Sorcerer", Name = "Dark Sorcerer", MaxHealth = 90, Damage = 26,
		MoveSpeed = 12, AttackRange = 60, AttackCooldown = 1.5,
		XP = 40, Gold = 24, Color = Color3.fromRGB(150, 60, 220),
		Size = Vector3.new(3, 6, 3), Tier = 5, Ranged = true,
	},
	Revenant = {
		Id = "Revenant", Name = "Revenant", MaxHealth = 160, Damage = 34,
		MoveSpeed = 18, AttackRange = 5, AttackCooldown = 0.8,
		XP = 60, Gold = 38, Color = Color3.fromRGB(80, 200, 180),
		Size = Vector3.new(3.5, 6.5, 3.5), Tier = 6,
	},

	-- ===== more bosses =====
	Boss_BruteChieftain = {
		Id = "Boss_BruteChieftain", Name = "The Brute Chieftain", MaxHealth = 2600,
		Damage = 52, MoveSpeed = 11, AttackRange = 9, AttackCooldown = 1.3,
		XP = 520, Gold = 420, Color = Color3.fromRGB(200, 80, 60),
		Size = Vector3.new(8, 13, 8), Tier = 3, IsBoss = true,
	},
	Boss_Archmage = {
		Id = "Boss_Archmage", Name = "The Archmage", MaxHealth = 3400,
		Damage = 60, MoveSpeed = 12, AttackRange = 70, AttackCooldown = 1.0,
		XP = 720, Gold = 600, Color = Color3.fromRGB(170, 90, 255),
		Size = Vector3.new(6, 12, 6), Tier = 5, IsBoss = true, Ranged = true,
	},
	Boss_DuskWyrm = {
		Id = "Boss_DuskWyrm", Name = "The Dusk Wyrm", MaxHealth = 5200,
		Damage = 78, MoveSpeed = 14, AttackRange = 12, AttackCooldown = 1.1,
		XP = 1100, Gold = 950, Color = Color3.fromRGB(60, 30, 80),
		Size = Vector3.new(10, 14, 10), Tier = 7, IsBoss = true,
	},

	-- ===== expanded roster (wave 2) =====
	Imp = {
		Id = "Imp", Name = "Imp", MaxHealth = 28, Damage = 9,
		MoveSpeed = 18, AttackRange = 40, AttackCooldown = 1.4,
		XP = 14, Gold = 8, Color = Color3.fromRGB(220, 80, 50),
		Size = Vector3.new(2, 2.5, 2), Tier = 2, Ranged = true,
	},
	Ghoul = {
		Id = "Ghoul", Name = "Ghoul", MaxHealth = 65, Damage = 17,
		MoveSpeed = 17, AttackRange = 5, AttackCooldown = 0.85,
		XP = 24, Gold = 13, Color = Color3.fromRGB(130, 150, 110),
		Size = Vector3.new(3, 5.5, 3), Tier = 3,
	},
	Hellhound = {
		Id = "Hellhound", Name = "Hellhound", MaxHealth = 80, Damage = 20,
		MoveSpeed = 22, AttackRange = 5, AttackCooldown = 0.9,
		XP = 30, Gold = 17, Color = Color3.fromRGB(60, 40, 40),
		Size = Vector3.new(4, 3, 6), Tier = 4,
	},
	Crystalback = {
		Id = "Crystalback", Name = "Crystalback", MaxHealth = 180, Damage = 24,
		MoveSpeed = 6, AttackRange = 6, AttackCooldown = 1.7,
		XP = 40, Gold = 26, Color = Color3.fromRGB(120, 200, 230),
		Size = Vector3.new(4.5, 5, 4.5), Tier = 4,
	},
	Wisp = {
		Id = "Wisp", Name = "Corrupt Wisp", MaxHealth = 70, Damage = 22,
		MoveSpeed = 15, AttackRange = 55, AttackCooldown = 1.3,
		XP = 36, Gold = 22, Color = Color3.fromRGB(180, 255, 200),
		Size = Vector3.new(2, 2, 2), Tier = 5, Ranged = true,
	},
	Necromancer = {
		Id = "Necromancer", Name = "Necromancer", MaxHealth = 110, Damage = 28,
		MoveSpeed = 10, AttackRange = 58, AttackCooldown = 1.6,
		XP = 50, Gold = 32, Color = Color3.fromRGB(90, 60, 130),
		Size = Vector3.new(3, 6, 3), Tier = 6, Ranged = true,
	},
	Troll = {
		Id = "Troll", Name = "Cave Troll", MaxHealth = 320, Damage = 40,
		MoveSpeed = 7, AttackRange = 8, AttackCooldown = 2.0,
		XP = 70, Gold = 45, Color = Color3.fromRGB(90, 130, 90),
		Size = Vector3.new(6, 10, 6), Tier = 7,
	},
	Banshee = {
		Id = "Banshee", Name = "Banshee", MaxHealth = 140, Damage = 36,
		MoveSpeed = 16, AttackRange = 60, AttackCooldown = 1.4,
		XP = 64, Gold = 40, Color = Color3.fromRGB(200, 220, 255),
		Size = Vector3.new(3, 7, 3), Tier = 8, Ranged = true,
	},
	Wendigo = {
		Id = "Wendigo", Name = "Wendigo", MaxHealth = 240, Damage = 52,
		MoveSpeed = 20, AttackRange = 6, AttackCooldown = 0.8,
		XP = 90, Gold = 58, Color = Color3.fromRGB(210, 210, 220),
		Size = Vector3.new(4, 9, 4), Tier = 9,
	},
	Abomination = {
		Id = "Abomination", Name = "Abomination", MaxHealth = 420, Damage = 60,
		MoveSpeed = 9, AttackRange = 7, AttackCooldown = 1.6,
		XP = 120, Gold = 75, Color = Color3.fromRGB(140, 90, 90),
		Size = Vector3.new(6, 9, 6), Tier = 10,
	},

	-- ===== more bosses (wave 2) =====
	Boss_BoneLord = {
		Id = "Boss_BoneLord", Name = "The Bone Lord", MaxHealth = 1400,
		Damage = 38, MoveSpeed = 10, AttackRange = 55, AttackCooldown = 1.2,
		XP = 320, Gold = 260, Color = Color3.fromRGB(230, 225, 200),
		Size = Vector3.new(7, 12, 7), Tier = 2, IsBoss = true, Ranged = true,
	},
	Boss_SpiderQueen = {
		Id = "Boss_SpiderQueen", Name = "The Spider Queen", MaxHealth = 3000,
		Damage = 48, MoveSpeed = 13, AttackRange = 8, AttackCooldown = 1.1,
		XP = 640, Gold = 520, Color = Color3.fromRGB(80, 50, 90),
		Size = Vector3.new(11, 7, 11), Tier = 4, IsBoss = true,
	},
	Boss_Lich = {
		Id = "Boss_Lich", Name = "The Lich", MaxHealth = 4200,
		Damage = 66, MoveSpeed = 11, AttackRange = 72, AttackCooldown = 0.95,
		XP = 880, Gold = 720, Color = Color3.fromRGB(120, 200, 160),
		Size = Vector3.new(6, 12, 6), Tier = 6, IsBoss = true, Ranged = true,
	},
	Boss_Titan = {
		Id = "Boss_Titan", Name = "The Stone Titan", MaxHealth = 6500,
		Damage = 88, MoveSpeed = 9, AttackRange = 14, AttackCooldown = 1.3,
		XP = 1300, Gold = 1050, Color = Color3.fromRGB(130, 130, 140),
		Size = Vector3.new(13, 18, 13), Tier = 8, IsBoss = true,
	},
	Boss_Nightmare = {
		Id = "Boss_Nightmare", Name = "The Nightmare", MaxHealth = 8000,
		Damage = 105, MoveSpeed = 16, AttackRange = 12, AttackCooldown = 1.0,
		XP = 1700, Gold = 1400, Color = Color3.fromRGB(40, 20, 60),
		Size = Vector3.new(14, 20, 14), Tier = 10, IsBoss = true, -- the final boss towers over the rest
	},
}

-- small slimes a Slime splits into (and the Slime King calls up)
Enemies.Slimelet = {
	Id = "Slimelet", Name = "Slimelet", MaxHealth = 12, Damage = 4,
	MoveSpeed = 12, AttackRange = 4, AttackCooldown = 1.0,
	XP = 3, Gold = 1, Color = Color3.fromRGB(130, 235, 140),
	Size = Vector3.new(1.8, 1.8, 1.8), Tier = 1, Visual = "Slime", Minion = true,
}

-- each enemy's special move; plain fodder (Bat, Skeleton, Archer, Imp) has none
local BEHAVIOR = {
	Slime = "split",
	Spider = "leap", Ghoul = "leap",
	Hellhound = "charge", Brute = "charge", Wendigo = "charge", Revenant = "charge",
	Crystalback = "stomp", Golem = "stomp", Troll = "stomp", Abomination = "stomp",
	Cultist = "fan", Sorcerer = "fan", Banshee = "fan",
	Wraith = "blink", Wisp = "blink",
	Necromancer = "summon",
}
for id, b in BEHAVIOR do
	(Enemies[id] :: Enemy).Behavior = b
end

-- Pools used by the dungeon generator, keyed loosely by floor band.
function Enemies.poolForFloor(floor: number): { string }
	local pool = { "Slime", "Skeleton", "Bat" }
	if floor >= 2 then table.insert(pool, "Spider") end
	-- the first foes that shoot come one kind a floor, and never on floor 2;
	-- two or more hard newcomers at once made floor 4 a wall
	if floor >= 3 then table.insert(pool, "Imp"); table.insert(pool, "Ghoul") end
	if floor >= 4 then table.insert(pool, "Archer") end
	if floor >= 5 then table.insert(pool, "Cultist") end
	if floor >= 6 then table.insert(pool, "Hellhound"); table.insert(pool, "Crystalback") end
	if floor >= 7 then table.insert(pool, "Wisp"); table.insert(pool, "Brute") end
	if floor >= 8 then table.insert(pool, "Golem"); table.insert(pool, "Troll") end
	if floor >= 9 then table.insert(pool, "Necromancer"); table.insert(pool, "Wraith") end
	if floor >= 10 then table.insert(pool, "Banshee"); table.insert(pool, "Sorcerer") end
	if floor >= 11 then table.insert(pool, "Wendigo") end
	if floor >= 12 then table.insert(pool, "Revenant"); table.insert(pool, "Abomination") end
	return pool
end

-- The descent's bosses, one slot every 5 floors. A slot with two holds a
-- pair of similar strength and the run's seed picks one, so runs differ.
-- The Nightmare always waits on the final floor.
local BOSS_SLOTS = {
	{ "Boss_SlimeKing" },
	{ "Boss_BoneLord" },
	{ "Boss_SpiderQueen", "Boss_BruteChieftain" },
	{ "Boss_Archmage", "Boss_Lich" },
	{ "Boss_DuskWyrm", "Boss_Titan" },
	{ "Boss_Nightmare" },
}
-- endless, past the final floor: every boss in turn, the deep ones first
local ENDLESS = { "Boss_DuskWyrm", "Boss_Titan", "Boss_Lich", "Boss_Archmage", "Boss_SpiderQueen",
	"Boss_BruteChieftain", "Boss_BoneLord", "Boss_SlimeKing", "Boss_Nightmare" }

function Enemies.bossForFloor(floor: number, seed: number?): string
	local slot = math.max(1, math.floor(floor / 5))
	local pair = BOSS_SLOTS[slot]
	if pair then
		return pair[((seed or 0) + slot) % #pair + 1]
	end
	return ENDLESS[(slot - #BOSS_SLOTS - 1) % #ENDLESS + 1]
end

-- Everything is drawn bigger than its table size: foes read better on screen
-- and are easier to hit. Normal foes grow 25% and small ones grow until their
-- largest side is 4.5 studs; bosses grow 10%. (Hit tests pad small foes
-- further, see EnemyService HitRadius.)
for _, def in Enemies do
	if type(def) == "table" and typeof(def.Size) == "Vector3" and not def.SizeScaled then
		def.SizeScaled = true
		local s = def.Size
		local k = def.IsBoss and 1.1 or math.max(1.25, 4.5 / math.max(s.X, s.Y, s.Z))
		def.Size = s * k
	end
end

return Enemies
