--!strict
-- Lanterns
-- The Lamplighter's weapons: a lantern on a short chain, swung round from a
-- handle. Ten of them, two for each rarity, the first being what the hero starts
-- with. Shared/Arsenal takes them in with its own (the rows are written the
-- same way), Shared/LanternLooks says what they look like.
--
-- Unlike the Arsenal's rows these are not Extra: they are all the lanterns there
-- are, so no plain ones are made up to fill the gaps (see Shared/Weapons).

local rgb = Color3.fromRGB

local Lanterns: { [string]: any } = {
	StableLantern = {
		Name = "Stable Lantern", Type = "Melee", Family = "Lantern", Rarity = "Common", Starter = true,
		Damage = 8, Range = 11, Cooldown = 0.70, Knockback = 18, ConeAngle = 80, Color = rgb(150, 118, 78),
		Description = "It hung by a stable door for thirty years. The chain is newer.",
		Aura = { Name = "Small Comfort", kind = "aegis", Icon = "shield", Fx = "Mote", Color = rgb(255, 196, 110), Color2 = rgb(255, 240, 206),
			every = 14, share = 0.25, Text = "Every {every}s the flame steadies: {share%} of the next hit you take is given back." },
	},
	FerryLamp = {
		Name = "Ferryman's Lamp", Type = "Melee", Family = "Lantern", Rarity = "Common",
		Damage = 19, Range = 11, Cooldown = 0.80, Knockback = 24, ConeAngle = 84, Color = rgb(86, 116, 122),
		Description = "One swing to call the boat. Another, and it answers.",
		Aura = { Name = "Answer From the Bank", kind = "echo", Icon = "twin", Fx = "Ripple", Color = rgb(110, 176, 186), Color2 = rgb(255, 232, 180),
			count = 8, share = 0.4, Text = "Every {count#} hit is answered from the far bank for {share%} of it." },
	},
	OrchardSmudge = {
		Name = "Orchard Smudge Pot", Type = "Melee", Family = "Lantern", Rarity = "Uncommon", Trait = "Burn",
		Damage = 22, Range = 11, Cooldown = 0.74, Knockback = 28, ConeAngle = 80, Color = rgb(96, 82, 70),
		Description = "Burned all night among the pear trees to keep the frost off.",
		Aura = { Name = "Frost Watch", kind = "patch", Icon = "flask", Fx = "Dust", Color = rgb(214, 126, 62), Color2 = rgb(120, 112, 108),
			radius = 8, time = 4, share = 0.17, slow = 0.2, Text = "Foes you kill leave hot smoke for {time}s: {share%} of your DPS a second to those in it, and they are {slow%} slower." },
	},
	HiveLamp = {
		Name = "Beekeeper's Lamp", Type = "Melee", Family = "Lantern", Rarity = "Uncommon",
		Damage = 16, Range = 11, Cooldown = 0.58, Knockback = 16, ConeAngle = 78, Color = rgb(222, 172, 74),
		Description = "They moved in one summer and never minded the light.",
		Aura = { Name = "Busy Air", kind = "swarm", Icon = "drop", Fx = "Orbit", Color = rgb(246, 190, 60), Color2 = rgb(255, 244, 186),
			radius = 11, count = 4, bonus = 0.038, Text = "The bees like company: {bonus%} more damage for each foe within {radius} studs, up to {count}." },
	},
	BlownGlobe = {
		Name = "Glassblower's Globe", Type = "Melee", Family = "Lantern", Rarity = "Rare", Trait = "Burn",
		Damage = 25, Range = 11, Cooldown = 0.70, Knockback = 24, ConeAngle = 80, Color = rgb(255, 150, 86),
		Description = "Still soft in the middle. It was never left to cool.",
		Aura = { Name = "White Heat", kind = "star", Icon = "star", Fx = "Flare", Color = rgb(255, 146, 70), Color2 = rgb(255, 250, 236),
			every = 4, share = 0.5, Text = "Every {every}s the glass glows white, and your next hit lands for {share%} of your DPS on top." },
	},
	MothCage = {
		Name = "The Moth Cage", Type = "Melee", Family = "Lantern", Rarity = "Rare",
		Damage = 37, Range = 12, Cooldown = 0.90, Knockback = 20, ConeAngle = 86, Color = rgb(176, 160, 196),
		Description = "The door is open. They stay all the same.",
		Aura = { Name = "Drawn to It", kind = "undertow", Icon = "eye", Fx = "Feather", Color = rgb(190, 168, 226), Color2 = rgb(250, 240, 214),
			radius = 11, every = 2.5, share = 0.7, Text = "Critical hits draw foes within {radius} studs to the target like moths, for {share%} of your DPS. Every {every}s at most." },
	},
	WreckersLight = {
		Name = "Wrecker's Light", Type = "Melee", Family = "Lantern", Rarity = "Epic",
		Damage = 44, Range = 12, Cooldown = 0.88, Knockback = 34, ConeAngle = 84, Color = rgb(72, 150, 122),
		Description = "It showed ships the way to the harbour. There was no harbour.",
		Aura = { Name = "False Harbour", kind = "rift", Icon = "orb", Fx = "Bubble", Color = rgb(58, 206, 156), Color2 = rgb(216, 255, 232),
			radius = 12, every = 4, share = 0.42, Text = "Every {every}s your next hit calls them in: foes within {radius} studs run aground on it for {share%} of your DPS." },
	},
	GraveVigil = {
		Name = "Grave Vigil", Type = "Melee", Family = "Lantern", Rarity = "Epic",
		Damage = 29, Range = 12, Cooldown = 0.66, Knockback = 24, ConeAngle = 80, Color = rgb(126, 150, 206),
		Description = "Someone promised to keep it lit. Someone still does.",
		Aura = { Name = "One Night Less", kind = "clock", Icon = "hourglass", Fx = "Halo", Color = rgb(120, 156, 246), Color2 = rgb(232, 240, 255),
			time = 1.5, Text = "Each foe laid to rest takes {time}s off every ability you are waiting for." },
	},
	NoonIndoors = {
		Name = "Noon Indoors", Type = "Melee", Family = "Lantern", Rarity = "Legendary",
		Damage = 46, Range = 12, Cooldown = 0.64, Knockback = 30, ConeAngle = 82, Color = rgb(255, 214, 96),
		Description = "A piece of midday in a brass ring, for people who live below ground.",
		Aura = { Name = "High Sun", kind = "scorch", Icon = "burst", Fx = "Tongue", Color = rgb(255, 186, 52), Color2 = rgb(255, 252, 220),
			radius = 12, share = 0.17, Text = "It is midday within {radius} studs of you, and foes there burn for {share%} of your DPS a second." },
	},
	LastHouse = {
		Name = "The Last House Lit", Type = "Melee", Family = "Lantern", Rarity = "Legendary",
		Damage = 58, Range = 13, Cooldown = 0.80, Knockback = 38, ConeAngle = 86, Color = rgb(206, 126, 84),
		Description = "The whole street went dark but one. You can hear them laying the table.",
		Aura = { Name = "Come In, Come In", kind = "siphon", Icon = "heart", Fx = "Bloom", Color = rgb(255, 170, 104), Color2 = rgb(255, 240, 200),
			share = 0.036, Text = "Each kill warms you through: {share%} of your max health." },
	},
}

return Lanterns
