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
	Behavior: string?,   -- special move (see EnemyMoves and FoePowers)
	Trick: any?,         -- numbers for that move where they differ from its usual ones
	Pack: number?,       -- comes in a group this big (each still counts as one of the room's foes)
	Shot: string?,       -- the look of its shots (ProjectileStyles)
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
		Damage = 19, MoveSpeed = 7, AttackRange = 8, AttackCooldown = 1.6,
		SlamRadius = 15, -- the first boss: a blade hero can walk out of its slam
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
		Id = "Revenant", Name = "Revenant", MaxHealth = 160, Damage = 31,
		MoveSpeed = 18, AttackRange = 5, AttackCooldown = 1,
		XP = 60, Gold = 38, Color = Color3.fromRGB(80, 200, 180),
		Size = Vector3.new(3.5, 6.5, 3.5), Tier = 6,
	},

	-- ===== more bosses =====
	Boss_BruteChieftain = {
		Id = "Boss_BruteChieftain", Name = "The Brute Chieftain", MaxHealth = 1720,
		Damage = 24, MoveSpeed = 11, AttackRange = 9, AttackCooldown = 1.7,
		XP = 520, Gold = 420, Color = Color3.fromRGB(200, 80, 60),
		Size = Vector3.new(8, 13, 8), Tier = 3, IsBoss = true,
	},
	Boss_Archmage = {
		Id = "Boss_Archmage", Name = "The Archmage", MaxHealth = 1850,
		Damage = 32, MoveSpeed = 12, AttackRange = 70, AttackCooldown = 1.5,
		XP = 720, Gold = 600, Color = Color3.fromRGB(170, 90, 255),
		Size = Vector3.new(6, 12, 6), Tier = 5, IsBoss = true, Ranged = true,
	},
	Boss_DuskWyrm = {
		Id = "Boss_DuskWyrm", Name = "The Dusk Wyrm", MaxHealth = 2700,
		Damage = 36, MoveSpeed = 14, AttackRange = 12, AttackCooldown = 1.6,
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
		Id = "Troll", Name = "Cave Troll", MaxHealth = 320, Damage = 35,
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
		Id = "Wendigo", Name = "Wendigo", MaxHealth = 190, Damage = 31,
		MoveSpeed = 18, AttackRange = 6, AttackCooldown = 1.1,
		XP = 90, Gold = 58, Color = Color3.fromRGB(210, 210, 220),
		Size = Vector3.new(4, 9, 4), Tier = 9,
	},
	Abomination = {
		Id = "Abomination", Name = "Abomination", MaxHealth = 420, Damage = 48,
		MoveSpeed = 9, AttackRange = 7, AttackCooldown = 1.6,
		XP = 120, Gold = 75, Color = Color3.fromRGB(140, 90, 90),
		Size = Vector3.new(6, 9, 6), Tier = 10,
	},

	-- ===== more bosses (wave 2) =====
	Boss_BoneLord = {
		Id = "Boss_BoneLord", Name = "The Bone Lord", MaxHealth = 820,
		Damage = 24, MoveSpeed = 10, AttackRange = 55, AttackCooldown = 1.6,
		XP = 320, Gold = 260, Color = Color3.fromRGB(230, 225, 200),
		Size = Vector3.new(7, 12, 7), Tier = 2, IsBoss = true, Ranged = true,
	},
	Boss_SpiderQueen = {
		Id = "Boss_SpiderQueen", Name = "The Spider Queen", MaxHealth = 1830,
		Damage = 26, MoveSpeed = 13, AttackRange = 8, AttackCooldown = 1.6,
		XP = 640, Gold = 520, Color = Color3.fromRGB(80, 50, 90),
		Size = Vector3.new(11, 7, 11), Tier = 4, IsBoss = true,
	},
	Boss_Lich = {
		Id = "Boss_Lich", Name = "The Lich", MaxHealth = 1950,
		Damage = 33, MoveSpeed = 11, AttackRange = 72, AttackCooldown = 1.5,
		XP = 880, Gold = 720, Color = Color3.fromRGB(120, 200, 160),
		Size = Vector3.new(6, 12, 6), Tier = 6, IsBoss = true, Ranged = true,
	},
	Boss_Titan = {
		Id = "Boss_Titan", Name = "The Stone Titan", MaxHealth = 2800,
		Damage = 36, MoveSpeed = 9, AttackRange = 14, AttackCooldown = 1.8,
		XP = 1300, Gold = 1050, Color = Color3.fromRGB(130, 130, 140),
		Size = Vector3.new(13, 18, 13), Tier = 8, IsBoss = true,
	},
	Boss_Nightmare = {
		Id = "Boss_Nightmare", Name = "The Nightmare", MaxHealth = 3100,
		Damage = 37, MoveSpeed = 16, AttackRange = 12, AttackCooldown = 1.4,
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

-- ===== the casts of the five depths =====
-- Each depth of the caves has foes of its own. Their moves are in FoePowers, and
-- CAST below says where each is met. Sizes keep the proportions of the models (a
-- model is fitted inside, never stretched). Health, damage and pay are set so that
-- a floor's foes are together worth about what they were before these came.
local CASTS: { [string]: Enemy } = {
	-- depth 1, the Old Workings: the first floors, so slow and easy to read
	Kobold = {
		Id = "Kobold", Name = "Kobold Miner", MaxHealth = 20, Damage = 5,
		MoveSpeed = 13, AttackRange = 4, AttackCooldown = 1.1,
		XP = 9, Gold = 5, Color = Color3.fromRGB(176, 132, 88),
		Size = Vector3.new(3.4, 2.9, 2.2), Tier = 1,
		Pack = 3,
	},
	Sporeling = {
		Id = "Sporeling", Name = "Sporeling", MaxHealth = 36, Damage = 7,
		MoveSpeed = 9, AttackRange = 4.5, AttackCooldown = 1.3,
		XP = 15, Gold = 8, Color = Color3.fromRGB(150, 190, 110),
		Size = Vector3.new(2.9, 3.9, 2.8), Tier = 1, Behavior = "spores",
		Trick = { patch = "spore", radius = 7, life = 4, hurt = 0.3 },
	},
	CaveCrawler = {
		Id = "CaveCrawler", Name = "Cave Crawler", MaxHealth = 60, Damage = 10,
		MoveSpeed = 12, AttackRange = 5, AttackCooldown = 1.2,
		XP = 22, Gold = 12, Color = Color3.fromRGB(150, 86, 60),
		Size = Vector3.new(4, 3.7, 4.4), Tier = 2, Behavior = "trail",
		Trick = { patch = "poison", radius = 3.5, life = 4, hurt = 0.3 },
	},
	Rockslinger = {
		Id = "Rockslinger", Name = "Rockslinger", MaxHealth = 42, Damage = 11,
		MoveSpeed = 9, AttackRange = 40, AttackCooldown = 2.6,
		XP = 22, Gold = 13, Color = Color3.fromRGB(140, 126, 110),
		Size = Vector3.new(3.6, 4.4, 2.8), Tier = 2, Ranged = true, Behavior = "lob",
		Shot = "stone",
	},
	PowderRat = {
		Id = "PowderRat", Name = "Powder Rat", MaxHealth = 22, Damage = 14,
		MoveSpeed = 17, AttackRange = 4, AttackCooldown = 1.3,
		XP = 20, Gold = 12, Color = Color3.fromRGB(120, 96, 84),
		Size = Vector3.new(2.6, 2.3, 2.3), Tier = 3, Behavior = "bomb",
	},
	Tunneler = {
		Id = "Tunneler", Name = "Tunneler", MaxHealth = 85, Damage = 16,
		MoveSpeed = 10, AttackRange = 5.5, AttackCooldown = 1.4,
		XP = 32, Gold = 19, Color = Color3.fromRGB(110, 88, 80),
		Size = Vector3.new(4.2, 4.8, 4.4), Tier = 3, Behavior = "burrow",
	},
	-- depth 2, the Forsaken Delvings
	ShieldBones = {
		Id = "ShieldBones", Name = "Shieldbearer", MaxHealth = 100, Damage = 18,
		MoveSpeed = 9, AttackRange = 6, AttackCooldown = 1.3,
		XP = 36, Gold = 22, Color = Color3.fromRGB(206, 200, 176),
		Size = Vector3.new(3.2, 5.5, 2.5), Tier = 4, Behavior = "guard",
	},
	BonePikeman = {
		Id = "BonePikeman", Name = "Bone Pikeman", MaxHealth = 90, Damage = 21,
		MoveSpeed = 11, AttackRange = 9, AttackCooldown = 1.4,
		XP = 36, Gold = 22, Color = Color3.fromRGB(214, 204, 170),
		Size = Vector3.new(3.3, 5.6, 2.2), Tier = 4, Behavior = "thrust",
	},
	GraveDrummer = {
		Id = "GraveDrummer", Name = "Grave Drummer", MaxHealth = 95, Damage = 15,
		MoveSpeed = 10, AttackRange = 5.5, AttackCooldown = 1.5,
		XP = 40, Gold = 25, Color = Color3.fromRGB(150, 120, 96),
		Size = Vector3.new(2.6, 5.7, 2.6), Tier = 4, Behavior = "rally",
	},
	Mimic = {
		Id = "Mimic", Name = "Mimic", MaxHealth = 150, Damage = 28,
		MoveSpeed = 15, AttackRange = 5.5, AttackCooldown = 1.0,
		XP = 58, Gold = 45, Color = Color3.fromRGB(168, 112, 56),
		Size = Vector3.new(3.6, 3.8, 2.8), Tier = 4, Behavior = "ambush",
	},
	WrappedOne = {
		Id = "WrappedOne", Name = "The Wrapped One", MaxHealth = 140, Damage = 23,
		MoveSpeed = 9, AttackRange = 6, AttackCooldown = 1.4,
		XP = 46, Gold = 28, Color = Color3.fromRGB(200, 184, 140),
		Size = Vector3.new(2.8, 6, 2.2), Tier = 5, Behavior = "hook",
	},
	CryptPriest = {
		Id = "CryptPriest", Name = "Crypt Priest", MaxHealth = 80, Damage = 20,
		MoveSpeed = 10, AttackRange = 46, AttackCooldown = 2.0,
		XP = 42, Gold = 27, Color = Color3.fromRGB(110, 170, 120),
		Size = Vector3.new(3.4, 6, 2.5), Tier = 5, Ranged = true, Behavior = "mend",
	},
	-- depth 3, the Amethyst Hollows
	ShardSpider = {
		Id = "ShardSpider", Name = "Shard Spider", MaxHealth = 85, Damage = 22,
		MoveSpeed = 14, AttackRange = 5.5, AttackCooldown = 1.1,
		XP = 38, Gold = 23, Color = Color3.fromRGB(180, 110, 240),
		Size = Vector3.new(4.7, 3.1, 4.9), Tier = 5, Behavior = "fan",
		Trick = { count = 5, spread = 56, range = 30, mult = 0.5 },
	},
	GemLeech = {
		Id = "GemLeech", Name = "Gem Leech", MaxHealth = 65, Damage = 19,
		MoveSpeed = 15, AttackRange = 4.5, AttackCooldown = 1.1,
		XP = 32, Gold = 20, Color = Color3.fromRGB(230, 80, 170),
		Size = Vector3.new(1.7, 3.2, 3), Tier = 5, Behavior = "latch",
	},
	GeodeBeetle = {
		Id = "GeodeBeetle", Name = "Geode Beetle", MaxHealth = 165, Damage = 26,
		MoveSpeed = 8, AttackRange = 6, AttackCooldown = 1.6,
		XP = 46, Gold = 28, Color = Color3.fromRGB(120, 96, 170),
		Size = Vector3.new(4.2, 4.8, 4.1), Tier = 6, Behavior = "roll",
	},
	PrismWatcher = {
		Id = "PrismWatcher", Name = "Prism Watcher", MaxHealth = 90, Damage = 26,
		MoveSpeed = 9, AttackRange = 40, AttackCooldown = 2.4,
		XP = 46, Gold = 28, Color = Color3.fromRGB(150, 220, 255),
		Size = Vector3.new(3.7, 3.6, 2.5), Tier = 6, Ranged = true, Behavior = "beam",
	},
	HollowArmor = {
		Id = "HollowArmor", Name = "Hollow Armor", MaxHealth = 180, Damage = 29,
		MoveSpeed = 10, AttackRange = 6.5, AttackCooldown = 1.4,
		XP = 52, Gold = 32, Color = Color3.fromRGB(140, 136, 170),
		Size = Vector3.new(3.1, 6.8, 2.4), Tier = 6, Behavior = "combo",
	},
	MirrorWisp = {
		Id = "MirrorWisp", Name = "Mirror Wisp", MaxHealth = 100, Damage = 25,
		MoveSpeed = 15, AttackRange = 5, AttackCooldown = 1.2,
		XP = 50, Gold = 30, Color = Color3.fromRGB(210, 180, 255),
		Size = Vector3.new(2.4, 3.7, 2), Tier = 6, Behavior = "mirror",
	},
	-- depth 4, the Frostvein Depths
	FrostWolf = {
		Id = "FrostWolf", Name = "Frost Wolf", MaxHealth = 65, Damage = 19,
		MoveSpeed = 20, AttackRange = 5, AttackCooldown = 1.0,
		XP = 24, Gold = 15, Color = Color3.fromRGB(200, 226, 244),
		Size = Vector3.new(2.2, 3.9, 4.8), Tier = 7, Behavior = "leap",
		Pack = 3,
	},
	Rimeghast = {
		Id = "Rimeghast", Name = "Rimeghast", MaxHealth = 95, Damage = 22,
		MoveSpeed = 14, AttackRange = 5, AttackCooldown = 1.1,
		XP = 38, Gold = 23, Color = Color3.fromRGB(170, 224, 240),
		Size = Vector3.new(3.5, 6, 2.2), Tier = 7, Behavior = "trail",
		Trick = { patch = "frost", radius = 4, life = 4.5, hurt = 0.2, chill = { 0.35, 1.5 } },
	},
	RimeArcher = {
		Id = "RimeArcher", Name = "Rime Archer", MaxHealth = 75, Damage = 22,
		MoveSpeed = 11, AttackRange = 46, AttackCooldown = 1.9,
		XP = 36, Gold = 22, Color = Color3.fromRGB(150, 200, 230),
		Size = Vector3.new(3.6, 5.5, 2.4), Tier = 7, Ranged = true, Behavior = "fan",
		Shot = "arrow", Trick = { count = 4, spread = 36, mult = 0.7, chill = { 0.3, 2 } },
	},
	FrozenKnight = {
		Id = "FrozenKnight", Name = "Frozen Knight", MaxHealth = 125, Damage = 28,
		MoveSpeed = 9, AttackRange = 6.5, AttackCooldown = 1.5,
		XP = 50, Gold = 31, Color = Color3.fromRGB(140, 190, 226),
		Size = Vector3.new(4.2, 6.5, 4.3), Tier = 7, Behavior = "barrier",
	},
	SnowStalker = {
		Id = "SnowStalker", Name = "Snow Stalker", MaxHealth = 110, Damage = 30,
		MoveSpeed = 16, AttackRange = 5.5, AttackCooldown = 1.1,
		XP = 46, Gold = 29, Color = Color3.fromRGB(224, 234, 242),
		Size = Vector3.new(3, 4.3, 6), Tier = 8, Behavior = "stalk",
	},
	Yeti = {
		Id = "Yeti", Name = "Yeti", MaxHealth = 230, Damage = 32,
		MoveSpeed = 8, AttackRange = 7.5, AttackCooldown = 1.8,
		XP = 64, Gold = 40, Color = Color3.fromRGB(232, 238, 246),
		Size = Vector3.new(6.8, 7.2, 3.8), Tier = 8, Behavior = "boulder",
		Trick = { look = "ice", radius = 8 },
	},
	-- depth 5, the Emberdeep
	Cinderling = {
		Id = "Cinderling", Name = "Cinderling", MaxHealth = 45, Damage = 22,
		MoveSpeed = 17, AttackRange = 4.5, AttackCooldown = 1.2,
		XP = 24, Gold = 15, Color = Color3.fromRGB(255, 130, 50),
		Size = Vector3.new(2.5, 2.6, 1.9), Tier = 8, Behavior = "bomb",
		Trick = { radius = 8, patch = "fire", patchRadius = 5, life = 3.5, hurt = 0.3 }, Pack = 2,
	},
	MagmaCrab = {
		Id = "MagmaCrab", Name = "Magma Crab", MaxHealth = 135, Damage = 26,
		MoveSpeed = 9, AttackRange = 6, AttackCooldown = 1.5,
		XP = 42, Gold = 26, Color = Color3.fromRGB(220, 86, 40),
		Size = Vector3.new(5.5, 3.3, 5.2), Tier = 8, Behavior = "lob",
		Trick = { look = "lava", count = 2, radius = 5.5, patch = "fire", life = 4, hurt = 0.3 },
	},
	EmberDrake = {
		Id = "EmberDrake", Name = "Ember Drake", MaxHealth = 130, Damage = 28,
		MoveSpeed = 13, AttackRange = 6, AttackCooldown = 1.3,
		XP = 48, Gold = 30, Color = Color3.fromRGB(240, 110, 50),
		Size = Vector3.new(5.6, 4.1, 5.5), Tier = 9, Behavior = "breath",
	},
	AshKnight = {
		Id = "AshKnight", Name = "Ash Knight", MaxHealth = 165, Damage = 33,
		MoveSpeed = 11, AttackRange = 7, AttackCooldown = 1.4,
		XP = 56, Gold = 35, Color = Color3.fromRGB(96, 86, 90),
		Size = Vector3.new(3.5, 7.2, 2.8), Tier = 9, Behavior = "onslaught",
	},
	LavaSerpent = {
		Id = "LavaSerpent", Name = "Lava Serpent", MaxHealth = 145, Damage = 29,
		MoveSpeed = 10, AttackRange = 6.5, AttackCooldown = 1.5,
		XP = 50, Gold = 31, Color = Color3.fromRGB(255, 96, 30),
		Size = Vector3.new(5.6, 5.4, 5.6), Tier = 9, Behavior = "erupt",
		Trick = { count = 5, spread = 60, range = 34, mult = 0.6 },
	},
	ForgeBrute = {
		Id = "ForgeBrute", Name = "Forge Brute", MaxHealth = 280, Damage = 41,
		MoveSpeed = 8, AttackRange = 8, AttackCooldown = 1.9,
		XP = 74, Gold = 46, Color = Color3.fromRGB(170, 80, 50),
		Size = Vector3.new(7.2, 8.1, 4), Tier = 10, Behavior = "shockwave",
	},
	-- anywhere from floor 20 down
	VoidStalker = {
		Id = "VoidStalker", Name = "Void Stalker", MaxHealth = 112, Damage = 30,
		MoveSpeed = 15, AttackRange = 6, AttackCooldown = 1.1,
		XP = 50, Gold = 32, Color = Color3.fromRGB(90, 60, 150),
		Size = Vector3.new(5, 5.9, 2.6), Tier = 9, Behavior = "riftstrike",
	},
	Duskcaller = {
		Id = "Duskcaller", Name = "Duskcaller", MaxHealth = 105, Damage = 25,
		MoveSpeed = 10, AttackRange = 52, AttackCooldown = 2.0,
		XP = 50, Gold = 32, Color = Color3.fromRGB(120, 70, 160),
		Size = Vector3.new(4.4, 5.8, 3), Tier = 9, Ranged = true, Behavior = "summon",
		Trick = { calls = "Duskling", count = 3 },
	},
}
for id, def in CASTS do Enemies[id] = def end

-- past the Nightmare, the Drowned Works. What lives there breathes water, so the
-- floods of its rooms (Shared/Hazards) don't hurt it
local DROWNED: { [string]: Enemy } = {
	BrineCrawler = {
		Id = "BrineCrawler", Name = "Brine Crawler", MaxHealth = 58, Damage = 23,
		MoveSpeed = 16, AttackRange = 4.5, AttackCooldown = 1.1,
		XP = 22, Gold = 14, Color = Color3.fromRGB(150, 196, 200),
		Size = Vector3.new(3.6, 2.2, 3.6), Tier = 11, Behavior = "spores", Pack = 3,
		Trick = { radius = 5, patch = "brine", life = 3.5, hurt = 0.22, chill = { 0.3, 1 } },
	},
	DrownedMiner = {
		Id = "DrownedMiner", Name = "Drowned Miner", MaxHealth = 172, Damage = 33,
		MoveSpeed = 11, AttackRange = 6.5, AttackCooldown = 1.3,
		XP = 56, Gold = 35, Color = Color3.fromRGB(94, 142, 138),
		Size = Vector3.new(3.7, 6.2, 3), Tier = 11, Behavior = "hook",
	},
	LureFish = {
		Id = "LureFish", Name = "Lure Fish", MaxHealth = 150, Damage = 32,
		MoveSpeed = 14, AttackRange = 6, AttackCooldown = 1.2,
		XP = 54, Gold = 34, Color = Color3.fromRGB(44, 120, 128),
		Size = Vector3.new(4.2, 4.8, 5.6), Tier = 11, Behavior = "lure",
	},
	BilgeEel = {
		Id = "BilgeEel", Name = "Bilge Eel", MaxHealth = 145, Damage = 30,
		MoveSpeed = 12, AttackRange = 6.5, AttackCooldown = 1.3,
		XP = 54, Gold = 34, Color = Color3.fromRGB(60, 200, 220),
		Size = Vector3.new(4.6, 5.8, 5), Tier = 11, Behavior = "voltage",
	},
	TideCaller = {
		Id = "TideCaller", Name = "Tide Caller", MaxHealth = 118, Damage = 28,
		MoveSpeed = 10, AttackRange = 48, AttackCooldown = 2,
		XP = 56, Gold = 36, Color = Color3.fromRGB(70, 190, 186),
		Size = Vector3.new(3.6, 6.6, 3), Tier = 11, Ranged = true, Behavior = "surge",
	},
	OldDiver = {
		Id = "OldDiver", Name = "Old Diver", MaxHealth = 300, Damage = 42,
		MoveSpeed = 7.5, AttackRange = 8, AttackCooldown = 1.9,
		XP = 78, Gold = 48, Color = Color3.fromRGB(190, 146, 78),
		Size = Vector3.new(6.6, 8.2, 4.6), Tier = 12, Behavior = "plunge",
		Trick = { radius = 10, patch = "brine", patchRadius = 9, life = 4, hurt = 0.2, chill = { 0.35, 1.2 } },
	},
	-- floors 35 and 40, and by turns with the others after that
	Boss_Foreman = {
		Id = "Boss_Foreman", Name = "The Foreman", MaxHealth = 3800,
		Damage = 40, MoveSpeed = 10, AttackRange = 11, AttackCooldown = 1.7,
		XP = 900, Gold = 700, Color = Color3.fromRGB(120, 176, 164),
		Size = Vector3.new(9, 13, 6.5), Tier = 12, IsBoss = true, SlamRadius = 20,
	},
	Boss_Tide = {
		Id = "Boss_Tide", Name = "The Tide Below", MaxHealth = 4200,
		Damage = 41, MoveSpeed = 8, AttackRange = 13, AttackCooldown = 1.8,
		XP = 1000, Gold = 800, Color = Color3.fromRGB(60, 200, 206),
		Size = Vector3.new(12, 13, 9), Tier = 13, IsBoss = true, SlamRadius = 22,
	},
}
for id, def in DROWNED do
	Enemies[id] = def;
	(def :: any).Swims = true
end
-- the Foreman's crew: half a Drowned Miner
Enemies.PitHand = {
	Id = "PitHand", Name = "Pit Hand", MaxHealth = 62, Damage = 20,
	MoveSpeed = 13, AttackRange = 5.5, AttackCooldown = 1.3,
	XP = 6, Gold = 2, Color = Color3.fromRGB(94, 142, 138),
	Size = Vector3.new(3, 5, 2.4), Tier = 12, Visual = "DrownedMiner", Minion = true,
}
;(Enemies.PitHand :: any).Swims = true

-- what a Mirror Wisp's false copies are: they pay nothing and go when it goes
Enemies.MirrorImage = {
	Id = "MirrorImage", Name = "Mirror Wisp", MaxHealth = 16, Damage = 6,
	MoveSpeed = 14, AttackRange = 5, AttackCooldown = 1.4,
	XP = 0, Gold = 0, Color = Color3.fromRGB(210, 180, 255),
	Size = Vector3.new(2.4, 3.7, 2), Tier = 6, Visual = "MirrorWisp", Minion = true,
}
-- what comes out of a Duskcaller's rifts
Enemies.Duskling = {
	Id = "Duskling", Name = "Duskling", MaxHealth = 20, Damage = 8,
	MoveSpeed = 17, AttackRange = 4.5, AttackCooldown = 1.1,
	XP = 4, Gold = 1, Color = Color3.fromRGB(110, 80, 170),
	Size = Vector3.new(1.9, 2.4, 1.9), Tier = 9, Visual = "Imp", Minion = true,
}

-- the older foes' special moves; plain fodder (Bat, Skeleton, Archer, Imp) has none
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

-- Who is met where: a foe, and the first and last floor of its stay. The first
-- floors teach the game, so each brings one new kind and no more (two or more
-- hard newcomers at once made floor 4 a wall): nothing that shoots or hides
-- before floor 4, and what floor 2 brings is only dangerous to stand in. Deeper
-- down two or three new kinds a floor take over from the depth above.
local CAST: { { any } } = {
	-- the Old Workings, floors 1 to 6
	{ "Slime", 1, 5 }, { "Skeleton", 1, 11 }, { "Bat", 1, 6 },
	{ "Kobold", 1, 7 }, { "Sporeling", 2, 8 }, { "CaveCrawler", 3, 9 },
	{ "Rockslinger", 4, 9 }, { "PowderRat", 5, 10 }, { "Tunneler", 6, 11 },
	-- the Forsaken Delvings, floors 7 to 12
	{ "Ghoul", 7, 12 }, { "ShieldBones", 7, 13 }, { "Brute", 7, 13 },
	{ "Archer", 8, 12 }, { "BonePikeman", 8, 14 }, { "Mimic", 9, 15 },
	{ "GraveDrummer", 9, 14 }, { "Cultist", 10, 14 }, { "WrappedOne", 10, 15 },
	{ "CryptPriest", 11, 16 }, { "Wraith", 11, 17 }, { "Necromancer", 12, 16 },
	-- the Amethyst Hollows, floors 13 to 18
	{ "Spider", 13, 17 }, { "ShardSpider", 13, 19 }, { "Crystalback", 13, 18 },
	{ "GemLeech", 14, 20 }, { "GeodeBeetle", 14, 19 }, { "Wisp", 15, 20 },
	{ "PrismWatcher", 15, 20 }, { "HollowArmor", 16, 21 }, { "Golem", 16, 20 },
	{ "Sorcerer", 17, 22 }, { "MirrorWisp", 17, 22 },
	-- the Frostvein Depths, floors 19 to 24
	{ "FrostWolf", 19, 25 }, { "Rimeghast", 19, 24 }, { "Troll", 19, 23 },
	{ "RimeArcher", 20, 25 }, { "FrozenKnight", 20, 24 }, { "VoidStalker", 20, 30 },
	{ "SnowStalker", 21, 25 }, { "Yeti", 21, 25 }, { "Banshee", 21, 24 },
	{ "Duskcaller", 22, 30 }, { "Wendigo", 23, 26 },
	-- the Emberdeep, floors 25 to 30
	{ "Hellhound", 24, 30 }, { "Imp", 25, 30 }, { "Cinderling", 25, 30 },
	{ "MagmaCrab", 25, 30 }, { "EmberDrake", 26, 30 }, { "AshKnight", 26, 30 },
	{ "Revenant", 26, 30 }, { "LavaSerpent", 27, 30 }, { "ForgeBrute", 28, 30 },
	{ "Abomination", 28, 30 },
	-- the Drowned Works, floor 31 and on
	{ "DrownedMiner", 31, 99 }, { "BrineCrawler", 31, 99 }, { "LureFish", 31, 99 },
	{ "Revenant", 31, 33 }, { "VoidStalker", 31, 36 }, { "Duskcaller", 31, 34 },
	{ "BilgeEel", 32, 99 }, { "TideCaller", 33, 99 }, { "OldDiver", 34, 99 },
	{ "FrozenKnight", 36, 99 }, { "Abomination", 37, 99 },
}
local LAST_CAST = 40 -- the floors past it keep its foes
Enemies.LAST_CAST = LAST_CAST

-- The kinds of foe on a floor, always in the same order (a daily's dice pick from
-- it). Each list is made once and shared: don't change it.
local pools: { [number]: { string } } = {}
function Enemies.poolForFloor(floor: number): { string }
	local f = math.clamp(math.floor(floor), 1, LAST_CAST)
	local pool = pools[f]
	if not pool then
		pool = {}
		for _, stay in CAST do
			if f >= stay[2] and f <= stay[3] then table.insert(pool, stay[1]) end
		end
		table.freeze(pool)
		pools[f] = pool
	end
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
	-- below the Nightmare, for those who go on
	{ "Boss_Foreman" },
	{ "Boss_Tide" },
}
-- and past them: every boss in turn, the deep ones first
local ENDLESS = { "Boss_DuskWyrm", "Boss_Titan", "Boss_Lich", "Boss_Archmage", "Boss_SpiderQueen",
	"Boss_BruteChieftain", "Boss_BoneLord", "Boss_SlimeKing", "Boss_Nightmare", "Boss_Foreman", "Boss_Tide" }

-- how many bosses the Boss Rush has: each slot once
function Enemies.rushLength(): number
	return #BOSS_SLOTS
end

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
