--!strict
-- LightScenes
-- The two moods of the world: the castle's golden hour and the caves of each
-- biome (see Shared/Theme). Lighting is global on the server, so with several
-- players at different depths each client sets its own: the server only says
-- which scene to show (LightingController), and ClientMain calls this.
--
-- Look: dark but readable. Ambient is a low violet-neutral so stone shapes still
-- read; warm torch light and the biome's crystal glow do the colouring; fog and
-- a gentle grade give depth instead of crushing everything to black.

local Lighting = game:GetService("Lighting")
local Theme = require(script.Parent.Theme)
local Stairs = require(script.Parent.Stairs)

local LightScenes = {}

-- the shared colour grade, named by the server's LightingController. Other
-- scripts keep their own grades in Lighting, so never look for it by class.
LightScenes.GRADE = "DuskGrade"

local HUB = {
	-- golden hour over the cathedral: a low warm sun rakes the west front and
	-- the west windows; inside, ambient stays low so the stained glass,
	-- chandeliers and braziers do the colouring
	Ambient = Color3.fromRGB(80, 70, 84),
	OutdoorAmbient = Color3.fromRGB(150, 118, 112),
	Brightness = 2.6,
	ClockTime = 17.35,
	EnvDiffuse = 0.6,
	EnvSpecular = 0.8,
}

-- remembered here because the caves take it out of Lighting
local parked: Atmosphere? = nil
local function atmosphere(): Atmosphere?
	local a = Lighting:FindFirstChildOfClass("Atmosphere")
	if a then parked = a end
	return parked
end

local function setGrade(tint: Color3, brightness: number, contrast: number, saturation: number)
	local grade = Lighting:FindFirstChild(LightScenes.GRADE)
	if not grade or not grade:IsA("ColorCorrectionEffect") then return end
	grade.TintColor = tint
	grade.Brightness = brightness
	grade.Contrast = contrast
	grade.Saturation = saturation
end

-- sun rays and clouds belong to the open sky only
local function setSky(open: boolean)
	local rays = Lighting:FindFirstChildOfClass("SunRaysEffect")
	if rays then rays.Enabled = open end
	local clouds = workspace.Terrain:FindFirstChildOfClass("Clouds")
	if clouds then clouds.Enabled = open end
end

function LightScenes.hub()
	Lighting.Ambient = HUB.Ambient
	Lighting.OutdoorAmbient = HUB.OutdoorAmbient
	Lighting.Brightness = HUB.Brightness
	Lighting.ClockTime = HUB.ClockTime
	Lighting.EnvironmentDiffuseScale = HUB.EnvDiffuse
	Lighting.EnvironmentSpecularScale = HUB.EnvSpecular
	Lighting.FogStart = 0
	Lighting.FogEnd = 100000
	-- many lanterns overlap in here: any brighter and pale stone burns out to yellow
	Lighting.ExposureCompensation = -0.4
	local a = atmosphere()
	if a then
		a.Parent = Lighting
		a.Density = 0.34
		a.Offset = 0.18
		a.Color = Color3.fromRGB(214, 168, 150)
		a.Decay = Color3.fromRGB(96, 74, 110)
		a.Glare = 0.45
		a.Haze = 1.6
	end
	setGrade(Color3.fromRGB(255, 242, 228), 0, 0.08, -0.12)
	setSky(true)
	Lighting:SetAttribute("CarryLight", 0)
	Lighting:SetAttribute("CarryReach", nil)
end

-- a dark or a dim floor, over the biome's own light. Never black: shapes still
-- read past the hero's light, and more so on low graphics
local function dim(g: Stairs.Gloom, b: Theme.Biome, low: boolean)
	local look = Stairs.TUNE.Look
	local left = Stairs.share(g.dim, low and look.AmbientLow or look.Ambient)
	local black = Color3.new(0, 0, 0)
	Lighting.Ambient = black:Lerp(Lighting.Ambient, left)
	Lighting.OutdoorAmbient = black:Lerp(Lighting.OutdoorAmbient, left)
	Lighting.FogColor = b.FogColor:Lerp(look.Fog, g.dim)
	Lighting.FogStart = b.FogStart + (look.FogStart - b.FogStart) * g.dim
	Lighting.FogEnd = b.FogEnd + (look.FogEnd - b.FogEnd) * g.dim
	Lighting:SetAttribute("CarryBright", g.bright)
	Lighting:SetAttribute("CarryReach", g.reach)
end

-- floor selects the biome; defaults to the first biome. `gloom`: darker than usual
-- (Shared/Stairs); `low`: this device runs on low graphics
function LightScenes.cave(floor: number?, gloom: Stairs.Gloom?, low: boolean?)
	local b = Theme.biomeFor(floor or 1)
	Lighting.Ambient = b.Ambient
	Lighting.OutdoorAmbient = b.Ambient:Lerp(Color3.new(0, 0, 0), 0.3)
	Lighting.Brightness = 0
	Lighting.ClockTime = 0
	Lighting.EnvironmentDiffuseScale = 0.15
	Lighting.EnvironmentSpecularScale = 0.35
	Lighting.FogColor = b.FogColor
	Lighting.FogStart = b.FogStart
	Lighting.FogEnd = b.FogEnd
	-- caves use classic distance fog (an Atmosphere overrides it, and at night
	-- it turns the space a few studs away into a dark wall), so park it
	local a = atmosphere()
	if a then a.Parent = nil end
	-- unlit walls still read as stone, and what stands by a lamp keeps its colour
	Lighting.ExposureCompensation = -0.2
	setGrade(b.Tint, 0.02, 0.1, -0.14)
	setSky(false)
	-- in caves nobody has lit, the player carries a soft light (see
	-- EquipmentController, which watches this attribute)
	Lighting:SetAttribute("CarryLight", b.Wild)
	if gloom then dim(gloom, b, low == true) else Lighting:SetAttribute("CarryReach", nil) end
end

return LightScenes
