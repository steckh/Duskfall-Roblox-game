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
	-- a film of glowing water over every floor (Server/Water)
	Water: boolean?,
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
	{
		-- past the Nightmare: the oldest part of the mine, given up to the water
		Name = "The Drowned Works",
		Wild = 0.4,
		Water = true,
		WallMaterial = Enum.Material.Slate, FloorMaterial = Enum.Material.Cobblestone,
		StoneDark = Color3.fromRGB(30, 50, 54),
		StoneMid = Color3.fromRGB(48, 76, 80),
		StoneLight = Color3.fromRGB(80, 112, 112),
		Floor = Color3.fromRGB(56, 80, 82),
		Dirt = Color3.fromRGB(58, 60, 50),
		Crystal = Color3.fromRGB(28, 148, 150),
		CrystalCore = Color3.fromRGB(170, 255, 236),
		CrystalLight = Color3.fromRGB(96, 226, 214),
		Ambient = Color3.fromRGB(78, 100, 102),
		FogColor = Color3.fromRGB(8, 24, 28),
		FogStart = 45,
		FogEnd = 235,
		Haze = Color3.fromRGB(40, 86, 90),
		Tint = Color3.fromRGB(232, 250, 246),
	},
}

-- the glowing water of the Drowned Works; the picture is tools/fx/textures.js caustics
Theme.Water = {
	Texture = "rbxassetid://88842027694919",
	Color = Color3.fromRGB(20, 92, 100),
	Light = Color3.fromRGB(150, 255, 236),
	Glow = Color3.fromRGB(70, 210, 220),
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

local FLOORS_PER_BIOME = 6 -- five biomes across the 30-floor descent, one past it

-- biome for a floor number (1-based). The list runs from the surface down, so
-- the dungeon gets less explored with depth; past the last band it stays there.
function Theme.biomeFor(floor: number): Biome
	local idx = math.floor((math.max(floor, 1) - 1) / FLOORS_PER_BIOME) + 1
	return BIOMES[math.min(idx, #BIOMES)]
end

-- UI palette: ink panels, warm parchment text, ember/gold accents
Theme.UI = {
	bg = Color3.fromRGB(15, 12, 11),
	panel = Color3.fromRGB(30, 26, 24),
	panel2 = Color3.fromRGB(46, 40, 36),
	stroke = Color3.fromRGB(112, 92, 72),
	accent = Color3.fromRGB(240, 168, 82),   -- ember
	gold = Color3.fromRGB(242, 200, 104),
	echo = Color3.fromRGB(176, 140, 240),
	hp = Color3.fromRGB(206, 62, 62),
	mp = Color3.fromRGB(86, 120, 220),
	xp = Color3.fromRGB(232, 176, 84),
	text = Color3.fromRGB(245, 235, 217),
	dim = Color3.fromRGB(184, 170, 152),
	good = Color3.fromRGB(128, 200, 120),
	bad = Color3.fromRGB(222, 86, 76),
	locked = Color3.fromRGB(96, 88, 82),
}

Theme.Fonts = {
	Title = Enum.Font.GrenzeGotisch,   -- the DUSKFALL wordmark, titles cut into iron
	Header = Enum.Font.Merriweather,   -- names and buttons
	Bold = Enum.Font.BuilderSansBold,  -- numbers
	Regular = Enum.Font.BuilderSans,   -- body text
}

-- The menus' stone, iron and parchment, drawn by tools/ui_art/draw.js.
-- { image, slice centre, slice scale }: corners keep their size, the middle
-- repeats; those without one stretch whole. Grey ones (niche, plate, socket,
-- medal) are tinted where used.
Theme.Art = {
	stone = { "rbxassetid://137988656307455" },
	glow = { "rbxassetid://120212772193593" },
	medal = { "rbxassetid://106260935538489" },
	frame = { "rbxassetid://108265557113233", Rect.new(110, 110, 210, 210), 0.55 },
	plaque = { "rbxassetid://130463733899121", Rect.new(70, 50, 314, 60), 0.5 },
	niche = { "rbxassetid://87794337818182", Rect.new(40, 40, 152, 152), 0.5 },
	nichelit = { "rbxassetid://106472115534915", Rect.new(40, 40, 152, 152), 0.5 },
	slab = { "rbxassetid://84058453420903", Rect.new(44, 44, 148, 148), 0.5 },
	plate = { "rbxassetid://92845484047862", Rect.new(44, 40, 212, 80), 0.5 },
	socket = { "rbxassetid://128575010391009", Rect.new(50, 50, 110, 110), 0.5 },
	parchment = { "rbxassetid://81516003959710" },
	trough = { "rbxassetid://85990223759643", Rect.new(30, 28, 162, 36), 0.5 },
}

return Theme
