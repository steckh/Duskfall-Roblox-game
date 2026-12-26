--!strict
-- Cosmetics
-- Looks only: nothing here changes a stat. Four kinds:
--   Slash  the colour of your swing arcs
--   Aura   particles that drift around your hero
--   Trail  a streak behind you as you move
--   Shine  a lit edge on the weapon in your hands, opened by Shared/Mastery and
--          worn on the kinds of weapon that have reached its rank
-- Each item is free, bought with Echoes, unlocked by a depth milestone, or
-- (for a few premium looks) owned through a Roblox Game Pass. Pass IDs live in
-- Shared/Monetization.lua (CosmeticPass, SupporterPass); until an ID is filled
-- in, that item shows as "coming soon" and cannot be bought.
--
-- Every price is shown up front and every purchase is a specific item: there
-- are no random paid items (Roblox's PolicyService rules on paid random items
-- do not apply).

local Cosmetics = {}

Cosmetics.KINDS = { "Slash", "Shine", "Aura", "Trail" }
Cosmetics.KIND_NAME = { Slash = "Slash Colours", Shine = "Weapon Shines", Aura = "Auras", Trail = "Trails" }

export type Item = {
	Id: string,
	Kind: string,
	Name: string,
	Blurb: string,
	Colors: { Color3 }, -- one colour, or several for a gradient
	Echoes: number?, -- price in Echoes
	Floor: number?, -- unlocked by reaching this floor
	Rank: number?, -- unlocked by this rank with any kind of weapon (Shared/Mastery)
	Pass: boolean?, -- owned through its own Game Pass
	Supporter: boolean?, -- comes with the Supporter pass
	Free: boolean?,
	-- aura look
	Rate: number?,
	Speed: number?,
	Rise: number?,
	Texture: string?,
}

local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local list: { Item } = {
	-- slash colours
	{ Id = "SlashEmber", Kind = "Slash", Name = "Ember", Blurb = "The forge-orange every hero starts with.",
		Colors = { Color3.fromRGB(240, 150, 70) }, Free = true },
	{ Id = "SlashFrost", Kind = "Slash", Name = "Frost", Blurb = "Cold blue steel.",
		Colors = { Color3.fromRGB(120, 210, 255) }, Echoes = 400 },
	{ Id = "SlashVerdant", Kind = "Slash", Name = "Verdant", Blurb = "Green as moss in the old workings.",
		Colors = { Color3.fromRGB(110, 230, 120) }, Echoes = 400 },
	{ Id = "SlashAmethyst", Kind = "Slash", Name = "Amethyst", Blurb = "Cut from the Hollows' singing crystal.",
		Colors = { Color3.fromRGB(190, 110, 255) }, Echoes = 700 },
	{ Id = "SlashBloodmoon", Kind = "Slash", Name = "Bloodmoon", Blurb = "For heroes who went deep and came back.",
		Colors = { Color3.fromRGB(230, 40, 60) }, Floor = 15 },
	{ Id = "SlashGilded", Kind = "Slash", Name = "Gilded", Blurb = "Gold leaf on every swing.",
		Colors = { Color3.fromRGB(255, 214, 110), Color3.fromRGB(255, 160, 40) }, Pass = true },
	{ Id = "SlashPrism", Kind = "Slash", Name = "Prism", Blurb = "Every colour the lanterns ever held.",
		Colors = { Color3.fromRGB(255, 90, 90), Color3.fromRGB(255, 220, 90), Color3.fromRGB(90, 255, 150),
			Color3.fromRGB(90, 170, 255), Color3.fromRGB(200, 110, 255) }, Pass = true },
	{ Id = "SlashVoid", Kind = "Slash", Name = "Duskfire", Blurb = "Violet flame from below. For Supporters.",
		Colors = { Color3.fromRGB(120, 60, 255), Color3.fromRGB(255, 80, 200) }, Supporter = true },
	{ Id = "SlashSoulfire", Kind = "Slash", Name = "Soulfire", Blurb = "Pale blue flame, the colour of the Soul Tree.",
		Colors = { Color3.fromRGB(220, 250, 255), Color3.fromRGB(90, 200, 255) }, Pass = true },
	{ Id = "SlashAbyss", Kind = "Slash", Name = "Abyssal", Blurb = "Black at the heart, crimson at the edge.",
		Colors = { Color3.fromRGB(30, 10, 30), Color3.fromRGB(220, 30, 60) }, Pass = true },

	-- weapon shines
	{ Id = "ShineNone", Kind = "Shine", Name = "None", Blurb = "Bare steel.", Colors = { Color3.fromRGB(120, 120, 120) }, Free = true },
	{ Id = "ShineWhetted", Kind = "Shine", Name = "Whetted", Blurb = "An edge that catches any light there is.",
		Colors = { Color3.fromRGB(206, 224, 246) }, Rank = 1 },
	{ Id = "ShineMoss", Kind = "Shine", Name = "Verdigris", Blurb = "Old copper green, worked into the grain.",
		Colors = { Color3.fromRGB(96, 206, 150) }, Rank = 1 },
	{ Id = "ShineKindled", Kind = "Shine", Name = "Kindled", Blurb = "Never quite cooled since the forge.",
		Colors = { Color3.fromRGB(255, 124, 44) }, Rank = 2, Rate = 3 },
	{ Id = "ShineRimed", Kind = "Shine", Name = "Rimed", Blurb = "Frost that keeps to the edge.",
		Colors = { Color3.fromRGB(110, 206, 255) }, Rank = 2, Rate = 3 },
	{ Id = "ShineMasterwork", Kind = "Shine", Name = "Masterwork", Blurb = "Gold, for a hand that has earned it.",
		Colors = { Color3.fromRGB(255, 206, 96), Color3.fromRGB(255, 246, 214) }, Rank = 3, Rate = 6 },
	{ Id = "ShineDuskglass", Kind = "Shine", Name = "Duskglass", Blurb = "Violet, and darker the longer you look.",
		Colors = { Color3.fromRGB(176, 92, 255), Color3.fromRGB(255, 150, 240) }, Rank = 3, Rate = 6 },

	-- auras
	{ Id = "AuraNone", Kind = "Aura", Name = "None", Blurb = "No aura.", Colors = { Color3.fromRGB(120, 120, 120) }, Free = true },
	{ Id = "AuraFireflies", Kind = "Aura", Name = "Fireflies", Blurb = "A few lights that follow you down.",
		Colors = { Color3.fromRGB(255, 230, 120) }, Echoes = 600, Rate = 5, Speed = 0.6, Rise = 0.4, Texture = SPARK },
	{ Id = "AuraSnow", Kind = "Aura", Name = "Snowfall", Blurb = "Your own small winter.",
		Colors = { Color3.fromRGB(235, 245, 255) }, Echoes = 600, Rate = 10, Speed = 0.4, Rise = -1.5, Texture = SPARK },
	{ Id = "AuraEmbers", Kind = "Aura", Name = "Embers", Blurb = "Sparks rising off hot iron.",
		Colors = { Color3.fromRGB(255, 160, 60), Color3.fromRGB(255, 70, 20) }, Echoes = 900, Rate = 12, Speed = 1, Rise = 3, Texture = SPARK },
	{ Id = "AuraRunes", Kind = "Aura", Name = "Arcane Motes", Blurb = "Motes of the old lantern-magic.",
		Colors = { Color3.fromRGB(140, 200, 255), Color3.fromRGB(200, 140, 255) }, Floor = 10, Rate = 8, Speed = 1.2, Rise = 1, Texture = SPARK },
	{ Id = "AuraShadow", Kind = "Aura", Name = "Shadow Wisps", Blurb = "The Dusk clings to you, and likes it.",
		Colors = { Color3.fromRGB(70, 40, 110), Color3.fromRGB(20, 10, 30) }, Pass = true, Rate = 14, Speed = 0.8, Rise = 1.5, Texture = SMOKE },
	{ Id = "AuraHalo", Kind = "Aura", Name = "Lanternlight", Blurb = "A warm glow. For Supporters.",
		Colors = { Color3.fromRGB(255, 220, 140) }, Supporter = true, Rate = 9, Speed = 0.5, Rise = 2, Texture = SPARK },
	{ Id = "AuraCrown", Kind = "Aura", Name = "Ember Crown", Blurb = "A ring of fire that never quite settles.",
		Colors = { Color3.fromRGB(255, 230, 120), Color3.fromRGB(255, 90, 30) }, Pass = true, Rate = 22, Speed = 2, Rise = 4, Texture = SPARK },
	{ Id = "AuraSouls", Kind = "Aura", Name = "Soul Motes", Blurb = "The lights of the Soul Tree follow you down.",
		Colors = { Color3.fromRGB(200, 245, 255), Color3.fromRGB(110, 200, 255) }, Pass = true, Rate = 10, Speed = 0.7, Rise = 0.8, Texture = SPARK },

	-- trails
	{ Id = "TrailNone", Kind = "Trail", Name = "None", Blurb = "No trail.", Colors = { Color3.fromRGB(120, 120, 120) }, Free = true },
	{ Id = "TrailDust", Kind = "Trail", Name = "Mine Dust", Blurb = "A faint wake of old dust.",
		Colors = { Color3.fromRGB(200, 170, 130) }, Echoes = 500 },
	{ Id = "TrailFrost", Kind = "Trail", Name = "Frost Wake", Blurb = "Rime where you walked.",
		Colors = { Color3.fromRGB(170, 230, 255), Color3.fromRGB(255, 255, 255) }, Echoes = 800 },
	{ Id = "TrailEmber", Kind = "Trail", Name = "Ember Wake", Blurb = "You leave the floor smouldering.",
		Colors = { Color3.fromRGB(255, 190, 80), Color3.fromRGB(255, 60, 20) }, Floor = 20 },
	{ Id = "TrailStar", Kind = "Trail", Name = "Starlight", Blurb = "A ribbon of the sky you left behind.",
		Colors = { Color3.fromRGB(120, 160, 255), Color3.fromRGB(255, 255, 255), Color3.fromRGB(200, 140, 255) }, Pass = true },
	{ Id = "TrailRainbow", Kind = "Trail", Name = "Prism Wake", Blurb = "Every colour at once.",
		Colors = { Color3.fromRGB(255, 90, 90), Color3.fromRGB(255, 220, 90), Color3.fromRGB(90, 255, 150),
			Color3.fromRGB(90, 170, 255), Color3.fromRGB(200, 110, 255) }, Pass = true },
	{ Id = "TrailComet", Kind = "Trail", Name = "Comet", Blurb = "White-hot at your heels, burning out behind.",
		Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 200, 90), Color3.fromRGB(255, 70, 30) }, Pass = true },
	{ Id = "TrailShadow", Kind = "Trail", Name = "Shadowstep", Blurb = "A smear of darkness wherever you've been.",
		Colors = { Color3.fromRGB(170, 110, 255), Color3.fromRGB(80, 40, 140), Color3.fromRGB(20, 12, 32) }, Pass = true },
}

Cosmetics.ITEMS = {} :: { [string]: Item }
Cosmetics.ORDER = {} :: { [string]: { string } }
Cosmetics.DEFAULT = { Slash = "SlashEmber", Shine = "ShineNone", Aura = "AuraNone", Trail = "TrailNone" }
for _, kind in Cosmetics.KINDS do Cosmetics.ORDER[kind] = {} end
for _, it in list do
	Cosmetics.ITEMS[it.Id] = it
	table.insert(Cosmetics.ORDER[it.Kind], it.Id)
end

function Cosmetics.sequence(it: Item): ColorSequence
	local c = it.Colors
	if #c == 1 then return ColorSequence.new(c[1]) end
	local keys = {}
	for i, col in c do
		table.insert(keys, ColorSequenceKeypoint.new((i - 1) / (#c - 1), col))
	end
	return ColorSequence.new(keys)
end

return Cosmetics
