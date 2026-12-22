--!strict
-- Theme
-- One place for Duskfall's look. The world, the lighting and the UI all read
-- from here so they stay in the same key.
--
-- Direction: "dusk". Warm ember light (torches, gold, UI accents) against deep
-- violet-slate shadow. Each band of floors is a biome with ONE crystal accent
-- hue (plus a lighter tint of it), instead of a rainbow, so rooms read as a
-- place rather than a toy box. Biomes run from a worked, lantern-lit mine near
-- the surface down to caves nobody has mapped (see Biome.Wild).

local Theme = {}

-- Generated PBR materials stored in MaterialService (see README). If a variant
-- is missing, parts fall back to the plain base material.
-- Each has a few generated variations (Name, Name1, Name2, ...) to break up tiling.
Theme.Materials = {
	CaveWall = { Material = Enum.Material.Rock, Variant = "DuskCaveWall", Variations = 4 },
	CaveFloor = { Material = Enum.Material.Slate, Variant = "DuskCaveFloor", Variations = 4 },
}

-- variant name for the i-th variation (1 -> base name, 2 -> Name1, ...)
function Theme.variant(entry, i: number): string
	local n = ((i - 1) % entry.Variations)
	return n == 0 and entry.Variant or (entry.Variant .. n)
end

-- warm light shared by every biome (torches, braziers, gold)
Theme.Ember = {
	Flame = Color3.fromRGB(255, 150, 60),
	FlameHot = Color3.fromRGB(255, 205, 120),
	FlameDeep = Color3.fromRGB(230, 80, 30),
	Light = Color3.fromRGB(255, 160, 80),
}

export type Biome = {
	Name: string,
	-- 0 = worked and lived-in (timber, lanterns, rails), 1 = never explored
	Wild: number,
	StoneDark: Color3,
	StoneMid: Color3,
	StoneLight: Color3,
	Floor: Color3,
	Dirt: Color3,
	Crystal: Color3,      -- accent hue (glass shell)
	CrystalCore: Color3,  -- brighter inner glow
	CrystalLight: Color3, -- PointLight tint
	Ambient: Color3,
	FogColor: Color3,
	FogStart: number,
	FogEnd: number,
	Haze: Color3,
	Tint: Color3,
	-- stone surfaces. The generated PBR stone (Custom) ignores part colour, so
	-- only the first biome uses it; deeper biomes use built-in materials, which
	-- take the biome's stone colours and read as a different place.
	Custom: boolean?,
	WallMaterial: Enum.Material?,
	FloorMaterial: Enum.Material?,
}

local BIOMES: { Biome } = {
	{
		-- the top of the dungeon: an old mine, shored with timber and still lit
		Name = "The Old Workings",
		Wild = 0,
		Custom = true,
		StoneDark = Color3.fromRGB(48, 42, 38),
		StoneMid = Color3.fromRGB(72, 64, 58),
		StoneLight = Color3.fromRGB(100, 90, 80),
		Floor = Color3.fromRGB(80, 72, 64),
		Dirt = Color3.fromRGB(88, 70, 52),
		Crystal = Color3.fromRGB(146, 98, 44),
		CrystalCore = Color3.fromRGB(230, 168, 86),
		CrystalLight = Color3.fromRGB(255, 214, 160),
		Ambient = Color3.fromRGB(118, 104, 92),
		FogColor = Color3.fromRGB(34, 26, 20),
		FogStart = 60,
		FogEnd = 300,
		Haze = Color3.fromRGB(96, 74, 56),
		Tint = Color3.fromRGB(255, 244, 232),
	},
	{
		-- the same works, given up: broken shoring, dead lanterns
		Name = "Forsaken Delvings",
		Wild = 0.35,
		WallMaterial = Enum.Material.Slate, FloorMaterial = Enum.Material.Cobblestone,
		StoneDark = Color3.fromRGB(56, 54, 62),
		StoneMid = Color3.fromRGB(84, 80, 90),
		StoneLight = Color3.fromRGB(112, 106, 116),
		Floor = Color3.fromRGB(86, 80, 82),
		Dirt = Color3.fromRGB(74, 60, 50),
		Crystal = Color3.fromRGB(150, 118, 180),
		CrystalCore = Color3.fromRGB(220, 200, 250),
		CrystalLight = Color3.fromRGB(180, 150, 220),
		Ambient = Color3.fromRGB(102, 94, 102),
		FogColor = Color3.fromRGB(26, 20, 28),
		FogStart = 55,
		FogEnd = 280,
		Haze = Color3.fromRGB(72, 60, 80),
		Tint = Color3.fromRGB(250, 240, 248),
	},
	{
		Name = "Amethyst Hollows",
		Wild = 0.7,
		WallMaterial = Enum.Material.Rock, FloorMaterial = Enum.Material.Slate,
		StoneDark = Color3.fromRGB(58, 44, 78),
		StoneMid = Color3.fromRGB(84, 66, 108),
		StoneLight = Color3.fromRGB(116, 96, 140),
		Floor = Color3.fromRGB(78, 66, 90),
		Dirt = Color3.fromRGB(70, 56, 46),
		Crystal = Color3.fromRGB(118, 70, 196),
		CrystalCore = Color3.fromRGB(196, 150, 255),
		CrystalLight = Color3.fromRGB(150, 104, 230),
		Ambient = Color3.fromRGB(94, 86, 106),
		FogColor = Color3.fromRGB(24, 18, 34),
		FogStart = 50,
		FogEnd = 260,
		Haze = Color3.fromRGB(70, 52, 96),
		Tint = Color3.fromRGB(246, 236, 255),
	},
	{
		Name = "Frostvein Depths",
		Wild = 0.85,
		WallMaterial = Enum.Material.Glacier, FloorMaterial = Enum.Material.Slate,
		StoneDark = Color3.fromRGB(70, 96, 124),
		StoneMid = Color3.fromRGB(104, 136, 166),
		StoneLight = Color3.fromRGB(150, 182, 208),
		Floor = Color3.fromRGB(96, 112, 130),
		Dirt = Color3.fromRGB(60, 58, 58),
		Crystal = Color3.fromRGB(84, 150, 206),
		CrystalCore = Color3.fromRGB(205, 240, 255),
		CrystalLight = Color3.fromRGB(140, 205, 255),
		Ambient = Color3.fromRGB(84, 94, 110),
		FogColor = Color3.fromRGB(16, 24, 34),
		FogStart = 50,
		FogEnd = 250,
		Haze = Color3.fromRGB(52, 78, 104),
		Tint = Color3.fromRGB(236, 246, 255),
	},
	{
		Name = "Emberdeep",
		Wild = 1,
		WallMaterial = Enum.Material.Basalt, FloorMaterial = Enum.Material.CrackedLava,
		StoneDark = Color3.fromRGB(42, 30, 28),
		StoneMid = Color3.fromRGB(66, 44, 38),
		StoneLight = Color3.fromRGB(96, 62, 48),
		Floor = Color3.fromRGB(70, 48, 40),
		Dirt = Color3.fromRGB(76, 52, 38),
		Crystal = Color3.fromRGB(196, 84, 40),
		CrystalCore = Color3.fromRGB(255, 200, 120),
		CrystalLight = Color3.fromRGB(255, 130, 60),
		Ambient = Color3.fromRGB(106, 88, 80),
		FogColor = Color3.fromRGB(30, 16, 14),
		FogStart = 45,
		FogEnd = 240,
		Haze = Color3.fromRGB(100, 52, 36),
		Tint = Color3.fromRGB(255, 240, 228),
	},
}

-- The stone textures are dark by themselves, so stone this deep a colour only
-- showed under lamps strong enough to burn out the hero and the props. Lift the
-- stone instead (the frost biome is pale enough already).
for _, b in BIOMES do
	local l = b.StoneLight
	local lift = math.clamp(0.72 / math.max(l.R, l.G, l.B), 1, 1.55)
	for _, k in { "StoneDark", "StoneMid", "StoneLight", "Floor", "Dirt" } do
		local c = (b :: any)[k] :: Color3;
		(b :: any)[k] = Color3.new(math.min(c.R * lift, 1), math.min(c.G * lift, 1), math.min(c.B * lift, 1))
	end
end

local FLOORS_PER_BIOME = 6 -- five biomes across the 30-floor descent

-- biome for a floor number (1-based). The list runs from the surface down, so
-- the dungeon gets less explored with depth; past the last band it stays there.
function Theme.biomeFor(floor: number): Biome
	local idx = math.floor((math.max(floor, 1) - 1) / FLOORS_PER_BIOME) + 1
	return BIOMES[math.min(idx, #BIOMES)]
end

-- UI palette: ink panels, warm parchment text, ember/gold accents
Theme.UI = {
	bg = Color3.fromRGB(14, 12, 18),
	panel = Color3.fromRGB(24, 21, 30),
	panel2 = Color3.fromRGB(36, 31, 44),
	stroke = Color3.fromRGB(92, 74, 58),
	accent = Color3.fromRGB(240, 168, 82),   -- ember
	gold = Color3.fromRGB(242, 200, 104),
	echo = Color3.fromRGB(176, 140, 240),
	hp = Color3.fromRGB(206, 62, 62),
	mp = Color3.fromRGB(86, 120, 220),
	xp = Color3.fromRGB(232, 176, 84),
	text = Color3.fromRGB(240, 230, 214),
	dim = Color3.fromRGB(160, 148, 136),
	good = Color3.fromRGB(128, 200, 120),
	bad = Color3.fromRGB(222, 86, 76),
	locked = Color3.fromRGB(84, 78, 88),
}

Theme.Fonts = {
	Title = Enum.Font.GrenzeGotisch,   -- the DUSKFALL wordmark only
	Header = Enum.Font.Merriweather,   -- panel titles
	Bold = Enum.Font.BuilderSansBold,  -- numbers, buttons
	Regular = Enum.Font.BuilderSans,   -- body text
}

return Theme
