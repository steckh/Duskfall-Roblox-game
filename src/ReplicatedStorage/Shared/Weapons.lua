--!strict
-- Weapons
-- Data definitions for every weapon. Combat reads from these.
-- Type drives how CombatService resolves a hit:
--   "Melee"  -> arc/cone in front of the player
--   "Ranged" -> spawns a projectile
--   "AoE"    -> radial burst centered on the player

export type Weapon = {
	Id: string,
	Name: string,
	Type: string,         -- "Melee" | "Ranged" | "AoE"
	Damage: number,
	Range: number,        -- studs; for melee = reach, ranged = projectile travel
	Cooldown: number,     -- seconds between attacks
	Knockback: number,
	Rarity: string,
	ProjectileSpeed: number?,
	Pierce: number?,      -- ranged: how many enemies a shot passes through
	ConeAngle: number?,   -- melee: half-angle in degrees of the swing arc
	Color: Color3?,
	Description: string,
	Family: string?,
	Relic: boolean?,
	Premium: boolean?,     -- Exalted Armory pass only; never dropped
	Starter: boolean?,
}

local Weapons: { [string]: Weapon } = {
	Sword = {
		Id = "Sword", Name = "Iron Sword", Type = "Melee",
		Damage = 14, Range = 9, Cooldown = 0.45, Knockback = 25,
		ConeAngle = 50, Rarity = "Common",
		Color = Color3.fromRGB(180, 180, 190),
		Description = "A reliable blade. Fast, wide swings.",
	},
	Greataxe = {
		Id = "Greataxe", Name = "Greataxe", Type = "Melee",
		Damage = 32, Range = 10, Cooldown = 0.95, Knockback = 55,
		ConeAngle = 75, Rarity = "Uncommon",
		Color = Color3.fromRGB(120, 90, 60),
		Description = "Slow, heavy, devastating. Big knockback.",
	},
	Daggers = {
		Id = "Daggers", Name = "Twin Daggers", Type = "Melee",
		Damage = 8, Range = 7, Cooldown = 0.22, Knockback = 10,
		ConeAngle = 45, Rarity = "Uncommon",
		Color = Color3.fromRGB(150, 200, 200),
		Description = "Blink-fast strikes. Built for crit builds.",
	},
	Bow = {
		Id = "Bow", Name = "Hunter's Bow", Type = "Ranged",
		Damage = 16, Range = 90, Cooldown = 0.6, Knockback = 15,
		ProjectileSpeed = 120, Pierce = 1, Rarity = "Common",
		Color = Color3.fromRGB(120, 200, 120),
		Description = "Pierces one enemy. Keep your distance.",
	},
	Staff = {
		Id = "Staff", Name = "Arcane Staff", Type = "Ranged",
		Damage = 22, Range = 80, Cooldown = 0.8, Knockback = 20,
		ProjectileSpeed = 70, Pierce = 0, Rarity = "Rare",
		Color = Color3.fromRGB(150, 110, 255),
		Description = "Slow, hard-hitting bolts of pure mana.",
	},
	FrostNova = {
		Id = "FrostNova", Name = "Frostbrand", Type = "AoE",
		Damage = 18, Range = 16, Cooldown = 1.1, Knockback = 30,
		Rarity = "Epic",
		Color = Color3.fromRGB(120, 220, 255),
		Description = "Bursts frost around you, hitting everything close.",
	},

	-- ===== expanded arsenal =====
	Rapier = {
		Id = "Rapier", Name = "Rapier", Type = "Melee",
		Damage = 11, Range = 10, Cooldown = 0.30, Knockback = 12,
		ConeAngle = 30, Rarity = "Uncommon",
		Color = Color3.fromRGB(210, 210, 230),
		Description = "A narrow, lightning-quick thrust. Long reach.",
	},
	Warhammer = {
		Id = "Warhammer", Name = "Warhammer", Type = "Melee",
		Damage = 46, Range = 9, Cooldown = 1.25, Knockback = 80,
		ConeAngle = 65, Rarity = "Rare",
		Color = Color3.fromRGB(140, 120, 110),
		Description = "Crushing overhead blows with massive knockback.",
	},
	Scythe = {
		Id = "Scythe", Name = "Reaper's Scythe", Type = "Melee",
		Damage = 26, Range = 11, Cooldown = 0.7, Knockback = 30,
		ConeAngle = 110, Rarity = "Epic",
		Color = Color3.fromRGB(90, 90, 110),
		Description = "Sweeps a huge 220-degree arc. Cleaves crowds.",
	},
	Crossbow = {
		Id = "Crossbow", Name = "Heavy Crossbow", Type = "Ranged",
		Damage = 34, Range = 100, Cooldown = 1.1, Knockback = 30,
		ProjectileSpeed = 160, Pierce = 2, Rarity = "Rare",
		Color = Color3.fromRGB(150, 130, 90),
		Description = "Slow, punishing bolts that punch through two foes.",
	},
	Flintlock = {
		Id = "Flintlock", Name = "Flintlock Pistol", Type = "Ranged",
		Damage = 20, Range = 70, Cooldown = 0.5, Knockback = 22,
		ProjectileSpeed = 200, Pierce = 0, Rarity = "Uncommon",
		Color = Color3.fromRGB(180, 160, 120),
		Description = "Fast, snappy shots. No frills, just lead.",
	},
	Spellblade = {
		Id = "Spellblade", Name = "Spellblade", Type = "Ranged",
		Damage = 28, Range = 60, Cooldown = 0.45, Knockback = 18,
		ProjectileSpeed = 110, Pierce = 1, Rarity = "Epic",
		Color = Color3.fromRGB(255, 120, 200),
		Description = "Hurls cutting arcs of energy in rapid succession.",
	},
	StormCaller = {
		Id = "StormCaller", Name = "Storm Caller", Type = "AoE",
		Damage = 30, Range = 20, Cooldown = 1.3, Knockback = 40,
		Rarity = "Legendary",
		Color = Color3.fromRGB(255, 240, 120),
		Description = "Calls down a ring of lightning around you.",
	},
	Earthshaker = {
		Id = "Earthshaker", Name = "Earthshaker", Type = "AoE",
		Damage = 40, Range = 18, Cooldown = 1.6, Knockback = 70,
		Rarity = "Legendary",
		Color = Color3.fromRGB(170, 120, 70),
		Description = "Slams the ground, erupting stone in a wide blast.",
	},

	-- ===== second arsenal expansion =====
	Katana = {
		Id = "Katana", Name = "Katana", Type = "Melee",
		Damage = 18, Range = 10, Cooldown = 0.38, Knockback = 18,
		ConeAngle = 55, Rarity = "Rare",
		Color = Color3.fromRGB(220, 230, 240),
		Description = "A perfectly balanced blade. Fast, clean cuts.",
	},
	Flail = {
		Id = "Flail", Name = "Spiked Flail", Type = "Melee",
		Damage = 28, Range = 11, Cooldown = 0.8, Knockback = 60,
		ConeAngle = 90, Rarity = "Rare",
		Color = Color3.fromRGB(120, 110, 120),
		Description = "A whirling spiked ball that batters wide groups.",
	},
	Claymore = {
		Id = "Claymore", Name = "Claymore", Type = "Melee",
		Damage = 38, Range = 12, Cooldown = 0.85, Knockback = 50,
		ConeAngle = 70, Rarity = "Epic",
		Color = Color3.fromRGB(200, 200, 215),
		Description = "An enormous two-handed sword with great reach.",
	},
	Boomerang = {
		Id = "Boomerang", Name = "Razor Boomerang", Type = "Ranged",
		Damage = 22, Range = 65, Cooldown = 0.7, Knockback = 20,
		ProjectileSpeed = 90, Pierce = 3, Rarity = "Rare",
		Color = Color3.fromRGB(150, 220, 120),
		Description = "Slices through several enemies on its path.",
	},
	HandCannon = {
		Id = "HandCannon", Name = "Hand Cannon", Type = "Ranged",
		Damage = 54, Range = 80, Cooldown = 1.3, Knockback = 50,
		ProjectileSpeed = 150, Pierce = 1, Rarity = "Epic",
		Color = Color3.fromRGB(120, 110, 100),
		Description = "One huge, slow, devastating slug.",
	},
	Chakram = {
		Id = "Chakram", Name = "Chakram", Type = "Ranged",
		Damage = 16, Range = 70, Cooldown = 0.3, Knockback = 12,
		ProjectileSpeed = 170, Pierce = 2, Rarity = "Epic",
		Color = Color3.fromRGB(255, 200, 120),
		Description = "Spins out razor rings in a relentless stream.",
	},
	Inferno = {
		Id = "Inferno", Name = "Inferno Totem", Type = "AoE",
		Damage = 34, Range = 19, Cooldown = 1.4, Knockback = 30,
		Rarity = "Epic",
		Color = Color3.fromRGB(255, 110, 40),
		Description = "Erupts a roaring ring of fire around you.",
	},
	VoidPulse = {
		Id = "VoidPulse", Name = "Void Pulse", Type = "AoE",
		Damage = 46, Range = 22, Cooldown = 1.7, Knockback = 60,
		Rarity = "Legendary",
		Color = Color3.fromRGB(150, 60, 200),
		Description = "A collapsing wave of dark energy that crushes all near.",
	},
	-- ===== weak class starters (one per family; intentionally weak) =====
	RustySword = {
		Id = "RustySword", Name = "Rusty Sword", Type = "Melee", Family = "Sword",
		Damage = 7, Range = 9, Cooldown = 0.55, Knockback = 14, ConeAngle = 60,
		Rarity = "Common", Starter = true, Color = Color3.fromRGB(170, 176, 190),
		Description = "A pitted, blunt blade. It'll do, for now.",
	},
	ChippedAxe = {
		Id = "ChippedAxe", Name = "Chipped Axe", Type = "Melee", Family = "Axe",
		Damage = 9, Range = 8, Cooldown = 0.80, Knockback = 34, ConeAngle = 70,
		Rarity = "Common", Starter = true, Color = Color3.fromRGB(140, 110, 80),
		Description = "A woodcutter's axe. Heavy and slow.",
	},
	WornDagger = {
		Id = "WornDagger", Name = "Worn Dagger", Type = "Melee", Family = "Dagger",
		Damage = 4, Range = 7, Cooldown = 0.30, Knockback = 8, ConeAngle = 40,
		Rarity = "Common", Starter = true, Color = Color3.fromRGB(170, 176, 190),
		Description = "Quick little stabs. Barely sharp.",
	},
	CrackedMace = {
		Id = "CrackedMace", Name = "Cracked Mace", Type = "Melee", Family = "Mace",
		Damage = 11, Range = 8, Cooldown = 0.90, Knockback = 48, ConeAngle = 60,
		Rarity = "Common", Starter = true, Color = Color3.fromRGB(170, 176, 190),
		Description = "A dented bludgeon that still hits hard.",
	},
	BentSpear = {
		Id = "BentSpear", Name = "Bent Spear", Type = "Melee", Family = "Spear",
		Damage = 6, Range = 12, Cooldown = 0.55, Knockback = 16, ConeAngle = 35,
		Rarity = "Common", Starter = true, Color = Color3.fromRGB(120, 95, 65),
		Description = "Long reach, narrow thrust.",
	},
	DullScythe = {
		Id = "DullScythe", Name = "Dull Scythe", Type = "Melee", Family = "Scythe",
		Damage = 8, Range = 10, Cooldown = 0.70, Knockback = 22, ConeAngle = 110,
		Rarity = "Common", Starter = true, Color = Color3.fromRGB(90, 90, 110),
		Description = "A farm tool turned weapon. Wide, clumsy sweeps.",
	},
	FrayedBow = {
		Id = "FrayedBow", Name = "Frayed Bow", Type = "Ranged", Family = "Bow",
		Damage = 6, Range = 60, Cooldown = 0.62, Knockback = 10, ProjectileSpeed = 120,
		Rarity = "Common", Starter = true, Color = Color3.fromRGB(120, 95, 65),
		Description = "A worn shortbow with a fraying string.",
	},
	OldCrossbow = {
		Id = "OldCrossbow", Name = "Old Crossbow", Type = "Ranged", Family = "Crossbow",
		Damage = 10, Range = 70, Cooldown = 1.10, Knockback = 18, ProjectileSpeed = 150, Pierce = 1,
		Rarity = "Common", Starter = true, Color = Color3.fromRGB(120, 95, 65),
		Description = "Slow to reload, but the bolt punches through.",
	},
	RustyPistol = {
		Id = "RustyPistol", Name = "Rusty Pistol", Type = "Ranged", Family = "Gun",
		Damage = 7, Range = 55, Cooldown = 0.50, Knockback = 12, ProjectileSpeed = 160,
		Rarity = "Common", Starter = true, Color = Color3.fromRGB(190, 168, 120),
		Description = "A battered flintlock. Snappy but weak.",
	},
	TatteredTome = {
		Id = "TatteredTome", Name = "Tattered Tome", Type = "Ranged", Family = "Tome",
		Damage = 7, Range = 50, Cooldown = 0.55, Knockback = 10, ProjectileSpeed = 100,
		Rarity = "Common", Starter = true, Color = Color3.fromRGB(180, 120, 240),
		Description = "A water-stained spellbook. Hurls feeble bolts.",
	},
	CrackedWand = {
		Id = "CrackedWand", Name = "Cracked Wand", Type = "Ranged", Family = "Wand",
		Damage = 5, Range = 55, Cooldown = 0.40, Knockback = 8, ProjectileSpeed = 130,
		Rarity = "Common", Starter = true, Color = Color3.fromRGB(120, 200, 255),
		Description = "A splintered wand. Fast, fizzling sparks.",
	},
	WornStaff = {
		Id = "WornStaff", Name = "Worn Staff", Type = "AoE", Family = "Staff",
		Damage = 8, Range = 14, Cooldown = 0.90, Knockback = 24,
		Rarity = "Common", Starter = true, Color = Color3.fromRGB(120, 200, 255),
		Description = "A cracked staff that coughs out a weak burst.",
	},

	-- ===== relics: unique Legendaries, dropped only by bosses (rarely) ========
	Dawnbreaker = {
		Id = "Dawnbreaker", Name = "Dawnbreaker", Type = "Melee", Family = "Sword", Relic = true,
		Damage = 34, Range = 11, Cooldown = 0.40, Knockback = 35, ConeAngle = 60,
		Rarity = "Legendary", Color = Color3.fromRGB(255, 214, 120),
		Description = "A sword reforged in war. Every swing lights the dark.",
	},
	Gorefeast = {
		Id = "Gorefeast", Name = "Gorefeast", Type = "Melee", Family = "Axe", Relic = true,
		Damage = 62, Range = 11, Cooldown = 0.85, Knockback = 60, ConeAngle = 80,
		Rarity = "Legendary", Color = Color3.fromRGB(200, 40, 60),
		Description = "An axe that drinks. Huge, sweeping cleaves.",
	},
	Whisperfang = {
		Id = "Whisperfang", Name = "Whisperfang", Type = "Melee", Family = "Dagger", Relic = true,
		Damage = 15, Range = 8, Cooldown = 0.18, Knockback = 10, ConeAngle = 50,
		Rarity = "Legendary", Color = Color3.fromRGB(246, 220, 120),
		Description = "Twin fangs that find every gap in armor.",
	},
	Moonreaver = {
		Id = "Moonreaver", Name = "Moonreaver", Type = "Ranged", Family = "Dagger", Relic = true,
		Damage = 26, Range = 80, Cooldown = 0.28, Knockback = 14, ProjectileSpeed = 110, Pierce = 3,
		Rarity = "Legendary", Color = Color3.fromRGB(170, 230, 255),
		Description = "A silver crescent that cuts through whole packs.",
	},
	Mountainheart = {
		Id = "Mountainheart", Name = "Mountainheart", Type = "Melee", Family = "Mace", Relic = true,
		Damage = 78, Range = 10, Cooldown = 1.10, Knockback = 100, ConeAngle = 70,
		Rarity = "Legendary", Color = Color3.fromRGB(170, 190, 215),
		Description = "A maul with the weight of a mountain behind it.",
	},
	HarvestMoon = {
		Id = "HarvestMoon", Name = "Harvest Moon", Type = "Melee", Family = "Scythe", Relic = true,
		Damage = 44, Range = 13, Cooldown = 0.62, Knockback = 30, ConeAngle = 85,
		Rarity = "Legendary", Color = Color3.fromRGB(230, 90, 110),
		Description = "Reaps a full circle in front of you.",
	},
	Skypiercer = {
		Id = "Skypiercer", Name = "Skypiercer", Type = "Melee", Family = "Spear", Relic = true,
		Damage = 24, Range = 15, Cooldown = 0.40, Knockback = 20, ConeAngle = 28,
		Rarity = "Legendary", Color = Color3.fromRGB(140, 225, 240),
		Description = "A spear with the reach of a lightning bolt.",
	},
	Starfall = {
		Id = "Starfall", Name = "Starfall", Type = "Ranged", Family = "Bow", Relic = true,
		Damage = 34, Range = 110, Cooldown = 0.45, Knockback = 18, ProjectileSpeed = 150, Pierce = 3,
		Rarity = "Legendary", Color = Color3.fromRGB(150, 240, 170),
		Description = "Arrows like falling stars. Each pierces three foes.",
	},
	Thundercoil = {
		Id = "Thundercoil", Name = "Thundercoil", Type = "Ranged", Family = "Crossbow", Relic = true,
		Damage = 70, Range = 120, Cooldown = 0.90, Knockback = 40, ProjectileSpeed = 170, Pierce = 4,
		Rarity = "Legendary", Color = Color3.fromRGB(140, 200, 255),
		Description = "Bolts that crack like thunder through a whole line.",
	},
	DragonsBreath = {
		Id = "DragonsBreath", Name = "Dragon's Breath", Type = "Ranged", Family = "Gun", Relic = true,
		Damage = 60, Range = 85, Cooldown = 0.55, Knockback = 40, ProjectileSpeed = 140, Pierce = 1,
		Rarity = "Legendary", Color = Color3.fromRGB(255, 140, 60),
		Description = "A pistol that fires gouts of dragonfire.",
	},
	LastLight = {
		Id = "LastLight", Name = "The Last Light", Type = "AoE", Family = "Staff", Relic = true,
		Damage = 58, Range = 22, Cooldown = 1.15, Knockback = 40,
		Rarity = "Legendary", Color = Color3.fromRGB(255, 236, 170),
		Description = "The staff the old miners carried down. It still burns.",
	},
	AstralStaff = {
		Id = "AstralStaff", Name = "Astral Staff", Type = "Ranged", Family = "Staff", Relic = true,
		Damage = 44, Range = 95, Cooldown = 0.60, Knockback = 24, ProjectileSpeed = 90, Pierce = 2,
		Rarity = "Legendary", Color = Color3.fromRGB(190, 150, 255),
		Description = "Bolts of starlight that pass through two foes.",
	},
	Voidheart = {
		Id = "Voidheart", Name = "Voidheart", Type = "Ranged", Family = "Wand", Relic = true,
		Damage = 20, Range = 70, Cooldown = 0.28, Knockback = 10, ProjectileSpeed = 100, Pierce = 1,
		Rarity = "Legendary", Color = Color3.fromRGB(160, 90, 255),
		Description = "A wand carved from the Dusk itself. Rapid fire.",
	},
	CodexOfAsh = {
		Id = "CodexOfAsh", Name = "Codex of Ash", Type = "Ranged", Family = "Tome", Relic = true,
		Damage = 30, Range = 75, Cooldown = 0.40, Knockback = 16, ProjectileSpeed = 90, Pierce = 2,
		Rarity = "Legendary", Color = Color3.fromRGB(255, 160, 90),
		Description = "Every page a burning spell.",
	},

	-- ===== Exalted: the Exalted Armory pass (never dropped) ===================
	-- Epic-tier, about the same strength as an Epic dungeon find, so a lucky
	-- descent can still match them and relics go further. They evolve like any
	-- weapon of their family.
	SunforgedBlade = {
		Id = "SunforgedBlade", Name = "Sunforged Blade", Type = "Melee", Family = "Sword", Premium = true,
		Damage = 21, Range = 10, Cooldown = 0.40, Knockback = 28, ConeAngle = 58,
		Rarity = "Epic", Color = Color3.fromRGB(255, 200, 90),
		Description = "Exalted. A blade hammered in daylight, before the Dusk.",
	},
	WyrmboneAxe = {
		Id = "WyrmboneAxe", Name = "Wyrmbone Axe", Type = "Melee", Family = "Axe", Premium = true,
		Damage = 44, Range = 11, Cooldown = 0.86, Knockback = 58, ConeAngle = 78,
		Rarity = "Epic", Color = Color3.fromRGB(235, 225, 200),
		Description = "Exalted. Carved from a dead wyrm's jaw.",
	},
	NightglassFangs = {
		Id = "NightglassFangs", Name = "Nightglass Fangs", Type = "Melee", Family = "Dagger", Premium = true,
		Damage = 11, Range = 8, Cooldown = 0.21, Knockback = 8, ConeAngle = 50,
		Rarity = "Epic", Color = Color3.fromRGB(120, 80, 200),
		Description = "Exalted. Twin shards of black glass that never dull.",
	},
	Gravecaller = {
		Id = "Gravecaller", Name = "Gravecaller", Type = "Melee", Family = "Scythe", Premium = true,
		Damage = 30, Range = 12, Cooldown = 0.60, Knockback = 30, ConeAngle = 80,
		Rarity = "Epic", Color = Color3.fromRGB(110, 230, 170),
		Description = "Exalted. Its edge hums when the dead are near.",
	},
	Emberstring = {
		Id = "Emberstring", Name = "Emberstring", Type = "Ranged", Family = "Bow", Premium = true,
		Damage = 26, Range = 95, Cooldown = 0.50, Knockback = 18, ProjectileSpeed = 120, Pierce = 1,
		Rarity = "Epic", Color = Color3.fromRGB(255, 120, 60),
		Description = "Exalted. A longbow strung with a forge-fire's last thread.",
	},
	Stormglass = {
		Id = "Stormglass", Name = "Stormglass Staff", Type = "Ranged", Family = "Staff", Premium = true,
		Damage = 30, Range = 85, Cooldown = 0.60, Knockback = 20, ProjectileSpeed = 95, Pierce = 1,
		Rarity = "Epic", Color = Color3.fromRGB(130, 200, 255),
		Description = "Exalted. A bottled thunderhead on a stick.",
	},
	Duskflare = {
		Id = "Duskflare", Name = "Duskflare", Type = "Ranged", Family = "Gun", Premium = true,
		Damage = 40, Range = 85, Cooldown = 0.80, Knockback = 30, ProjectileSpeed = 140, Pierce = 0,
		Rarity = "Epic", Color = Color3.fromRGB(200, 90, 255),
		Description = "Exalted. Its shot burns violet all the way down.",
	},
}

-- the Exalted Armory, in display order
Weapons.PREMIUM = { "SunforgedBlade", "WyrmboneAxe", "NightglassFangs", "Gravecaller", "Emberstring", "Stormglass", "Duskflare" }

-- Weapon evolutions (Vampire Survivors / Hades Daedalus style): hold a weapon
-- of a family, gather 3 boons of the matching set, and the weapon becomes its
-- relic. Keyed "<family>:<type>" so a relic keeps its weapon's fighting style.
Weapons.EVOLVE_AT = 3
Weapons.EVOLUTIONS = {
	["Sword:Melee"] = { Set = "Might", Into = "Dawnbreaker" },
	["Axe:Melee"] = { Set = "Blood", Into = "Gorefeast" },
	["Dagger:Melee"] = { Set = "Precision", Into = "Whisperfang" },
	["Dagger:Ranged"] = { Set = "Swift", Into = "Moonreaver" },
	["Mace:Melee"] = { Set = "Guard", Into = "Mountainheart" },
	["Scythe:Melee"] = { Set = "Blood", Into = "HarvestMoon" },
	["Spear:Melee"] = { Set = "Swift", Into = "Skypiercer" },
	["Bow:Ranged"] = { Set = "Volley", Into = "Starfall" },
	["Crossbow:Ranged"] = { Set = "Volley", Into = "Thundercoil" },
	["Gun:Ranged"] = { Set = "Precision", Into = "DragonsBreath" },
	["Staff:AoE"] = { Set = "Arcane", Into = "LastLight" },
	["Staff:Ranged"] = { Set = "Arcane", Into = "AstralStaff" },
	["Wand:Ranged"] = { Set = "Arcane", Into = "Voidheart" },
	["Tome:Ranged"] = { Set = "Arcane", Into = "CodexOfAsh" },
}

-- which held model a weapon uses (Assets/Gear/<family>): starters name it in
-- Family, the rest map here, and anything unlisted falls back by Type
local FAMILY_OF = {
	Sword = "Sword", Rapier = "Sword", Katana = "Sword", Claymore = "Sword", Spellblade = "Sword",
	FrostNova = "Sword", Greataxe = "Axe", Daggers = "Dagger", Boomerang = "Dagger", Chakram = "Dagger",
	Warhammer = "Mace", Flail = "Mace", Earthshaker = "Mace", Scythe = "Scythe", Bow = "Bow",
	Crossbow = "Crossbow", Flintlock = "Gun", HandCannon = "Gun", Staff = "Staff",
	StormCaller = "Staff", Inferno = "Staff", VoidPulse = "Wand",
}
local FAMILY_BY_TYPE = { Melee = "Sword", Ranged = "Bow", AoE = "Staff" }
function Weapons.familyOf(id: string?): string
	local w = id and Weapons[id]
	if type(w) ~= "table" then return "Sword" end
	return w.Family or FAMILY_OF[id :: string] or FAMILY_BY_TYPE[w.Type] or "Sword"
end

-- ===== weapon effects =====
-- Every weapon carries its family's signature effect on its hits; relics carry
-- a stronger version. Kinds (CombatService resolves them):
--   bleed   the target loses `power` of the hit over 3s
--   burn    the target loses `power` of the hit over 2.5s
--   chill   the target moves `power` slower for 2s
--   stun    `chance` to stop the target for `power` seconds
--   chain   lightning jumps to `power` more enemies for 45% of the hit
--   cleave  every third hit in a row deals `power` more and knocks harder
--   keen    `power` more crit chance with this weapon
--   hobble  the target moves `power` slower for 1.5s
export type Trait = { Id: string, Name: string, kind: string, power: number, chance: number?, Icon: string, Color: Color3 }
local TRAITS: { [string]: Trait } = {
	Bleed = { Id = "Bleed", Name = "Bleed", kind = "bleed", power = 0.6, Icon = "drop", Color = Color3.fromRGB(210, 50, 60) },
	Burn = { Id = "Burn", Name = "Burn", kind = "burn", power = 0.5, Icon = "flask", Color = Color3.fromRGB(255, 130, 50) },
	Chill = { Id = "Chill", Name = "Chill", kind = "chill", power = 0.4, Icon = "gem", Color = Color3.fromRGB(150, 220, 255) },
	Stagger = { Id = "Stagger", Name = "Stagger", kind = "stun", power = 0.8, chance = 0.2, Icon = "hammer", Color = Color3.fromRGB(240, 210, 110) },
	Chain = { Id = "Chain", Name = "Chain Lightning", kind = "chain", power = 2, Icon = "bolt", Color = Color3.fromRGB(140, 200, 255) },
	Cleave = { Id = "Cleave", Name = "Cleave", kind = "cleave", power = 0.6, Icon = "axe", Color = Color3.fromRGB(230, 110, 80) },
	Keen = { Id = "Keen", Name = "Keen Edge", kind = "keen", power = 0.08, Icon = "eye", Color = Color3.fromRGB(246, 206, 96) },
	Hobble = { Id = "Hobble", Name = "Hobble", kind = "hobble", power = 0.3, Icon = "arrow", Color = Color3.fromRGB(120, 220, 140) },
}
Weapons.TRAITS = TRAITS
local TRAIT_BY_FAMILY = {
	Sword = "Keen", Axe = "Cleave", Dagger = "Bleed", Mace = "Stagger", Spear = "Keen", Scythe = "Bleed",
	Bow = "Hobble", Crossbow = "Stagger", Gun = "Burn", Tome = "Burn", Wand = "Chain", Staff = "Chill",
}
-- weapons whose own nature beats their family's
local TRAIT_BY_ID = {
	Claymore = "Cleave", Katana = "Bleed", Spellblade = "Chain", FrostNova = "Chill", Boomerang = "Bleed",
	Chakram = "Bleed", StormCaller = "Chain", Inferno = "Burn", Thundercoil = "Chain", DragonsBreath = "Burn",
	CodexOfAsh = "Burn", LastLight = "Burn", Voidheart = "Chain", Moonreaver = "Bleed", Earthshaker = "Stagger",
	HandCannon = "Stagger", Skypiercer = "Chain", Starfall = "Burn",
}
local TRAIT_TEXT = {
	bleed = "Hits make enemies bleed for %d%% of the hit over 3s.",
	burn = "Hits set enemies alight for %d%% of the hit over 2.5s.",
	chill = "Hits chill enemies: %d%% slower for 2s.",
	stun = "Hits have a %d%% chance to stagger enemies for %.1fs.",
	chain = "Hits arc lightning to %d more enemies for 45%% damage.",
	cleave = "Every third hit in a row deals %d%% more and knocks enemies flying.",
	keen = "+%d%% critical hit chance.",
	hobble = "Hits slow enemies %d%% for 1.5s.",
}

-- the weapon's effect, with power (and chance) scaled up for relics
function Weapons.traitOf(id: string?): Trait?
	local w = id and Weapons[id]
	if type(w) ~= "table" then return nil end
	local key = TRAIT_BY_ID[id :: string] or TRAIT_BY_FAMILY[Weapons.familyOf(id)]
	local base = key and TRAITS[key]
	if not base then return nil end
	if not w.Relic then return base end
	local strong = table.clone(base)
	strong.power = base.kind == "chain" and base.power + 1 or base.power * 1.5
	if base.chance then strong.chance = base.chance * 1.5 end
	return strong
end

function Weapons.traitText(tr: Trait?): string
	if not tr then return "" end
	local f = TRAIT_TEXT[tr.kind] or ""
	if tr.kind == "stun" then return f:format(math.floor((tr.chance or 0) * 100 + 0.5), tr.power) end
	if tr.kind == "chain" then return f:format(tr.power) end
	return f:format(math.floor(tr.power * 100 + 0.5))
end

-- Weapons used to evolve into relics on completing a set. Relics are now
-- boss-only finds, so nothing evolves any more.
function Weapons.evolutionOf(_id: string?)
	return nil
end

-- ===== relic signatures =====
-- Each relic has an ability no other weapon has. Kinds (CombatService):
--   heavy     every `every`th hit deals `mult` times damage
--   execute   hits on foes under `below` health deal `mult` times damage
--   burst     every `every`th hit also blasts foes within `radius` for `mult`
--   lightning every `every`th hit calls lightning on the target for `mult`,
--             jumping to two more foes nearby
--   meteor    every `every`th hit drops a meteor on the target: `mult` in `radius`
--   nova      kills explode for `mult` of the killing hit within `radius`
export type Signature = { Name: string, Text: string, kind: string, every: number?, mult: number,
	radius: number?, below: number? }
local SIGNATURES: { [string]: Signature } = {
	Dawnbreaker = { Name = "Sunburst", kind = "burst", every = 5, mult = 1.5, radius = 14,
		Text = "Every 5th swing bursts with light, hitting everything around you for 150%." },
	Gorefeast = { Name = "Gorge", kind = "execute", below = 0.3, mult = 2.5,
		Text = "Hits on foes under 30% health deal 250%." },
	Whisperfang = { Name = "Shadow Kiss", kind = "heavy", every = 4, mult = 3,
		Text = "Every 4th strike lands for 300%." },
	Moonreaver = { Name = "Lunar Shards", kind = "nova", mult = 1.2, radius = 12,
		Text = "Kills shatter into moonlight, hitting foes nearby for 120% of the blow." },
	Mountainheart = { Name = "Quake", kind = "burst", every = 3, mult = 1.0, radius = 16,
		Text = "Every 3rd blow shakes the ground, hitting everything near you for 100%." },
	HarvestMoon = { Name = "Reap", kind = "execute", below = 0.25, mult = 4,
		Text = "Hits on foes under 25% health deal 400%." },
	Skypiercer = { Name = "Skybolt", kind = "lightning", every = 4, mult = 1.5,
		Text = "Every 4th thrust calls lightning for 150%, jumping to two more foes." },
	Starfall = { Name = "Falling Star", kind = "meteor", every = 6, mult = 2, radius = 10,
		Text = "Every 6th arrow brings a star down on the target: 200% around it." },
	Thundercoil = { Name = "Thunderclap", kind = "lightning", every = 3, mult = 1.2,
		Text = "Every 3rd bolt calls lightning for 120%, jumping to two more foes." },
	DragonsBreath = { Name = "Dragonfire", kind = "nova", mult = 1.5, radius = 12,
		Text = "Kills erupt in dragonfire for 150% of the blow." },
	LastLight = { Name = "Last Light", kind = "burst", every = 4, mult = 1.0, radius = 24,
		Text = "Every 4th cast flares, hitting everything in a wide ring for 100%." },
	AstralStaff = { Name = "Starcall", kind = "meteor", every = 5, mult = 2, radius = 12,
		Text = "Every 5th bolt calls a falling star: 200% around the target." },
	Voidheart = { Name = "Void Rend", kind = "heavy", every = 6, mult = 4,
		Text = "Every 6th bolt tears the Dusk open for 400%." },
	CodexOfAsh = { Name = "Ashfall", kind = "nova", mult = 1.3, radius = 12,
		Text = "Kills burst into ash and flame for 130% of the blow." },
}
function Weapons.signatureOf(id: string?): Signature?
	return id and SIGNATURES[id :: string] or nil
end

-- damage per second of a weapon's basic attack (before run modifiers)
function Weapons.dps(id: string?): number
	local w = id and Weapons[id]
	if type(w) ~= "table" or not w.Cooldown or w.Cooldown <= 0 then return 0 end
	return w.Damage / w.Cooldown
end

-- one-line stats for cards: "14 dmg · 0.45s · 31 DPS · Melee"
function Weapons.statLine(id: string?): string
	local w = id and Weapons[id]
	if type(w) ~= "table" then return "" end
	return ("%d dmg · %.2fs · %d DPS · %s"):format(w.Damage, w.Cooldown, math.floor(Weapons.dps(id) + 0.5), w.Type)
end

local RANK = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 }
function Weapons.rank(id: string?): number
	local w = id and Weapons[id]
	return (type(w) == "table" and RANK[w.Rarity]) or 1
end

-- ===== tiered family weapons =====
-- Every family gets a Common, Uncommon, Rare and Epic weapon so each class has
-- something to find in every floor band. Hand-made weapons keep their slot;
-- the gaps are filled from the family's starter, hitting harder each tier.
do
	local NOUN = { Sword = "Blade", Axe = "Axe", Dagger = "Dagger", Mace = "Mace", Spear = "Spear", Scythe = "Scythe",
		Bow = "Longbow", Crossbow = "Crossbow", Gun = "Pistol", Tome = "Grimoire", Wand = "Wand", Staff = "Staff" }
	local TIER = {
		{ rarity = "Common", prefix = "Iron", dmg = 1.35, cd = 1.0 },
		{ rarity = "Uncommon", prefix = "Fine", dmg = 1.75, cd = 0.97 },
		{ rarity = "Rare", prefix = "Runed", dmg = 2.3, cd = 0.94 },
		{ rarity = "Epic", prefix = "Masterwork", dmg = 3.0, cd = 0.9 },
	}
	local RANKS = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 }
	local starters, have = {}, {}
	for id, w in Weapons do
		if type(w) == "table" and w.Rarity then
			local f = Weapons.familyOf(id)
			if w.Starter then starters[f] = w
			elseif not w.Premium then
				have[f] = have[f] or {}
				have[f][w.Relic and 5 or (RANKS[w.Rarity] or 1)] = true
			end
		end
	end
	for f, base in starters do
		for r, t in TIER do
			if not (have[f] and have[f][r]) then
				local id = ("Gen_%s_%d"):format(f, r)
				local w = table.clone(base)
				w.Id = id
				w.Name = t.prefix .. " " .. (NOUN[f] or f)
				w.Rarity = t.rarity
				w.Starter = nil
				w.Damage = math.floor(base.Damage * t.dmg + 0.5)
				w.Cooldown = math.floor(base.Cooldown * t.cd * 100 + 0.5) / 100
				w.Description = ("A %s %s, better made than the one you started with."):format(t.rarity:lower(), (NOUN[f] or f):lower())
				Weapons[id] = w
			end
		end
	end
end

-- ===== class loot =====
-- Each hero only finds weapons it can use.
Weapons.CLASS_FAMILIES = {
	Warrior = { "Sword", "Mace" },
	Mage = { "Tome", "Wand", "Staff" },
	Ranger = { "Bow", "Crossbow" },
	Assassin = { "Dagger" },
	Frostweaver = { "Staff", "Wand" },
	Berserker = { "Axe", "Mace" },
	Duelist = { "Spear", "Sword" },
	Gunslinger = { "Gun", "Crossbow" },
	Reaper = { "Scythe" },
	Tempest = { "Wand", "Staff", "Tome" },
}
local RARITY_OF_RANK = { "Common", "Uncommon", "Rare", "Epic", "Legendary" }

-- the rarity a drop rolls on a floor: floors 1-10 Common, 11-20 Uncommon,
-- 21-30 Rare and so on; each band of ten adds 10% to the chance of one tier
-- better (0% in the first band). Bosses get double that chance.
function Weapons.dropRank(floor: number, isBoss: boolean?, rng): number
	local band = math.floor((math.max(floor, 1) - 1) / 10)
	local rank = math.min(4, band + 1) -- Legendary is relic-only (Weapons.relicDropId)
	local up = 0.10 * band * (isBoss and 2 or 1)
	local roll = rng and rng:Float(0, 1) or math.random()
	if rank < 4 and roll < up then rank += 1 end
	return rank
end

-- a weapon this class can use at about `rank`: exact rarity first, then the
-- nearest lower, then the nearest higher. Starters and Robux weapons never
-- drop; relics count as Legendary.
function Weapons.classDropId(classId: string, rank: number, rng): string?
	local fams = Weapons.CLASS_FAMILIES[classId]
	if not fams then return nil end
	local byRank: { [number]: { string } } = {}
	for id, w in Weapons do
		if type(w) == "table" and w.Rarity and not w.Starter and not w.Premium and not w.Relic
			and table.find(fams, Weapons.familyOf(id)) then
			local r = math.min(4, RANK[w.Rarity] or 1)
			byRank[r] = byRank[r] or {}
			table.insert(byRank[r], id)
		end
	end
	local order = { rank }
	for d = 1, 4 do
		if rank - d >= 1 then table.insert(order, rank - d) end
	end
	for d = 1, 3 do
		if rank + d <= 4 then table.insert(order, rank + d) end
	end
	for _, r in order do
		local list = byRank[r]
		if list and #list > 0 then
			table.sort(list)
			return list[rng and rng:Int(1, #list) or math.random(1, #list)]
		end
	end
	return nil
end
Weapons.RARITY_OF_RANK = RARITY_OF_RANK

-- a relic for this class the player hasn't found yet (`owned` is the class
-- armory), or nil when there is none left to find
function Weapons.relicDropId(classId: string, owned: { [string]: any }?): string?
	local fams = Weapons.CLASS_FAMILIES[classId]
	if not fams then return nil end
	local list = {}
	for id, w in Weapons do
		if type(w) == "table" and w.Relic and table.find(fams, Weapons.familyOf(id))
			and not (owned and owned[id]) then
			table.insert(list, id)
		end
	end
	if #list == 0 then return nil end
	table.sort(list)
	return list[math.random(1, #list)]
end

-- a random NON-starter weapon id, weighted by rarity (for loot drops)
local DROP_WEIGHT = { Common = 0, Uncommon = 40, Rare = 24, Epic = 10, Legendary = 3 }
function Weapons.randomDropId(rng, minRank: number?): string?
	local pool = {}
	for id, w in Weapons do
		if type(w) == "table" and w.Rarity and not w.Starter and not w.Relic and not w.Premium and (RANK[w.Rarity] or 1) >= (minRank or 1) then
			local n = DROP_WEIGHT[w.Rarity] or 8
			for _ = 1, n do table.insert(pool, id) end
		end
	end
	if #pool == 0 then return nil end
	local idx = rng and rng:Int(1, #pool) or math.random(1, #pool)
	return pool[idx]
end

-- relics name their signature in the description
for id, sig in SIGNATURES do
	local w = Weapons[id]
	if type(w) == "table" and not w.SignatureShown then
		w.SignatureShown = true
		w.Description = ("%s  %s: %s"):format(w.Description or "", sig.Name, sig.Text)
	end
end

return Weapons
