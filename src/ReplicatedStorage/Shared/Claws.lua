--!strict
-- Claws
-- The Hollow's weapons: a pair of claws strapped over the fists. Ten pairs, two
-- for each rarity, the first being what the hero starts with. Shared/Arsenal
-- takes them in with its own (the rows are written the same way), Shared/
-- ClawLooks says what they look like.
--
-- Like the lanterns they are not Extra: these are all the claws there are, so no
-- plain ones are made up to fill the gaps (see Shared/Weapons).

local rgb = Color3.fromRGB

local Claws: { [string]: any } = {
	CellarHooks = {
		Name = "Cellar Hooks", Type = "Melee", Family = "Claw", Rarity = "Common", Starter = true,
		Damage = 6, Range = 8, Cooldown = 0.44, Knockback = 10, ConeAngle = 62, Color = rgb(150, 142, 132),
		Description = "Meat hooks and a length of harness. It was what there was.",
		Aura = { Name = "Off the Rail", kind = "roll", Icon = "dash", Fx = "Grit", Color = rgb(160, 120, 104), Color2 = rgb(226, 214, 200),
			time = 1.5, bonus = 0.12, Text = "For {time}s after a roll your hits deal {bonus%} more." },
	},
	FarriersRakes = {
		Name = "Farrier's Rakes", Type = "Melee", Family = "Claw", Rarity = "Common",
		Damage = 9, Range = 8, Cooldown = 0.42, Knockback = 11, ConeAngle = 62, Color = rgb(120, 116, 122),
		Description = "Hoof nails, hammered flat by someone patient.",
		Aura = { Name = "Hammer Time", kind = "tempo", Icon = "hammer", Fx = "Cinders", Color = rgb(226, 120, 70), Color2 = rgb(255, 226, 180),
			count = 8, bonus = 0.017, time = 2, Text = "Each swing in a row deals {bonus%} more, up to {count} times. Getting hurt or pausing {time}s ends it." },
	},
	OwlFeet = {
		Name = "Owl Feet", Type = "Melee", Family = "Claw", Rarity = "Uncommon", Trait = "Hobble",
		Damage = 13, Range = 8, Cooldown = 0.46, Knockback = 10, ConeAngle = 60, Color = rgb(186, 160, 122),
		Description = "You won't hear them. That is the whole idea.",
		Aura = { Name = "Out of the Rafters", kind = "opener", Icon = "wing", Fx = "Feather", Color = rgb(206, 172, 120), Color2 = rgb(252, 244, 226),
			share = 0.55, Text = "The first hit on a foe at full health lands for {share%} of your DPS on top." },
	},
	BriarGloves = {
		Name = "Briar Gloves", Type = "Melee", Family = "Claw", Rarity = "Uncommon",
		Damage = 10, Range = 8, Cooldown = 0.36, Knockback = 8, ConeAngle = 62, Color = rgb(104, 132, 82),
		Description = "Grown, not made. Cut them back in autumn.",
		Aura = { Name = "Keep Out", kind = "thorns", Icon = "thorns", Fx = "Petal", Color = rgb(116, 176, 88), Color2 = rgb(250, 206, 220),
			radius = 10, share = 0.14, every = 1, Text = "When you are hurt, briars lash every foe within {radius} studs for {share%} of your DPS." },
	},
	SeamRipper = {
		Name = "Seam Ripper", Type = "Melee", Family = "Claw", Rarity = "Rare",
		Damage = 19, Range = 9, Cooldown = 0.50, Knockback = 14, ConeAngle = 60, Color = rgb(188, 196, 214),
		Description = "A tailor's tools. Everything comes apart along a line.",
		Aura = { Name = "Loose Thread", kind = "sunder", Icon = "claw", Fx = "Needle", Color = rgb(196, 206, 236), Color2 = rgb(255, 150, 160),
			count = 6, bonus = 0.038, time = 4, Text = "Each hit makes a foe take {bonus%} more from you, up to {count} times. It wears off after {time}s." },
	},
	MagpieHands = {
		Name = "Magpie Hands", Type = "Melee", Family = "Claw", Rarity = "Rare",
		Damage = 14, Range = 8, Cooldown = 0.38, Knockback = 9, ConeAngle = 62, Color = rgb(70, 96, 132),
		Description = "They come back with things you didn't ask for.",
		Aura = { Name = "Something Shiny", kind = "clock", Icon = "hourglass", Fx = "Chime", Color = rgb(98, 150, 206), Color2 = rgb(244, 250, 255),
			time = 0.9, Text = "Each kill brings back {time}s of every ability you are waiting for." },
	},
	Gravediggers = {
		Name = "Gravediggers", Type = "Melee", Family = "Claw", Rarity = "Epic", Trait = "Stagger",
		Damage = 27, Range = 9, Cooldown = 0.54, Knockback = 22, ConeAngle = 64, Color = rgb(96, 88, 80),
		Description = "Worn down from the inside. They were digging up.",
		Aura = { Name = "Turned Earth", kind = "corpse", Icon = "skull", Fx = "Ink", Color = rgb(116, 134, 92), Color2 = rgb(214, 206, 176),
			radius = 9, share = 0.5, Text = "Foes you kill burst out of the ground they fell on, hitting others within {radius} studs for {share%} of your DPS." },
	},
	FourMarks = {
		Name = "Four Marks", Type = "Melee", Family = "Claw", Rarity = "Epic",
		Damage = 19, Range = 9, Cooldown = 0.40, Knockback = 12, ConeAngle = 62, Color = rgb(120, 96, 176),
		Description = "Two hands. Four sets of marks. Best not to count.",
		Aura = { Name = "The Other Pair", kind = "ghost", Icon = "twin", Fx = "Mist", Color = rgb(134, 100, 216), Color2 = rgb(226, 214, 255),
			every = 2.5, count = 2, share = 0.3, radius = 12, Text = "Every {every}s a second pair of claws rakes up to {count} foes near you for {share%} of your DPS." },
	},
	KingOfRats = {
		Name = "King of Rats", Type = "Melee", Family = "Claw", Rarity = "Legendary",
		Damage = 28, Range = 9, Cooldown = 0.38, Knockback = 12, ConeAngle = 66, Color = rgb(178, 138, 74),
		Description = "Nine of them, knotted at the tail, and for once all pulling the same way.",
		Aura = { Name = "Long Live the King", kind = "swarm", Icon = "crown", Fx = "Dust", Color = rgb(222, 168, 72), Color2 = rgb(255, 236, 190),
			radius = 11, count = 5, bonus = 0.09, Text = "The more the merrier: {bonus%} more damage for each foe within {radius} studs, up to {count}." },
	},
	FirstWolf = {
		Name = "The First Wolf", Type = "Melee", Family = "Claw", Rarity = "Legendary",
		Damage = 39, Range = 10, Cooldown = 0.52, Knockback = 20, ConeAngle = 64, Color = rgb(206, 220, 240),
		Description = "Every story about the woods is about this one.",
		Aura = { Name = "Still Hungry", kind = "siphon", Icon = "heartdrop", Fx = "Vortex", Color = rgb(150, 186, 246), Color2 = rgb(246, 250, 255),
			share = 0.02, Text = "Each kill feeds you {share%} of your max health." },
	},
}

return Claws
