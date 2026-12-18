--!strict
-- LightingController
-- Owns the whole Lighting stack (sky, atmosphere, bloom, colour grading) and
-- switches it between the Hub mood and the cave mood of the current floor's
-- biome (see Shared/Theme). Lighting is global, so the cave mood follows the
-- floor most recently entered.
--
-- Look: dark but readable. Ambient is a low violet-neutral so stone shapes still
-- read; warm torch light and the biome's crystal glow do the colouring; fog and
-- a gentle grade give depth instead of crushing everything to black.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Theme = require(ReplicatedStorage.Shared.Theme)

local LightingController = {}
local services

local atmosphere: Atmosphere
local grade: ColorCorrectionEffect
local bloom: BloomEffect
local sunRays: SunRaysEffect
local clouds: Clouds?

local HUB = {
	-- golden hour over the cathedral: a low warm sun rakes the west front and
	-- the west windows; inside, ambient stays low so the stained glass,
	-- chandeliers and braziers do the colouring
	Ambient = Color3.fromRGB(74, 64, 76),
	OutdoorAmbient = Color3.fromRGB(150, 118, 112),
	Brightness = 2.6,
	ClockTime = 17.35,
	EnvDiffuse = 0.6,
	EnvSpecular = 0.8,
}

-- get exactly one instance of `className` under Lighting, removing duplicates
local function single(className: string): Instance
	local found: Instance? = nil
	for _, child in Lighting:GetChildren() do
		if child.ClassName == className then
			if found then child:Destroy() else found = child end
		end
	end
	if not found then
		found = Instance.new(className)
		found.Parent = Lighting
	end
	return found :: Instance
end

function LightingController:Init(s)
	services = s

	-- the place had several competing Skies plus sun rays / depth of field left
	-- over from experiments; keep one sky and drop effects that fight the caves
	single("Sky")
	for _, child in Lighting:GetChildren() do
		if child:IsA("DepthOfFieldEffect") then
			child:Destroy()
		end
	end
	sunRays = single("SunRaysEffect") :: SunRaysEffect
	sunRays.Intensity = 0.06
	sunRays.Spread = 0.7
	clouds = workspace.Terrain:FindFirstChildOfClass("Clouds")
	if not clouds then
		clouds = Instance.new("Clouds")
		clouds.Parent = workspace.Terrain
	end
	local c = clouds :: Clouds
	c.Cover = 0.58
	c.Density = 0.55
	c.Color = Color3.fromRGB(255, 214, 196)
	atmosphere = single("Atmosphere") :: Atmosphere
	grade = single("ColorCorrectionEffect") :: ColorCorrectionEffect
	bloom = single("BloomEffect") :: BloomEffect

	-- soft glow on neon cores and flames without blowing out the screen
	bloom.Intensity = 0.55
	bloom.Size = 28
	bloom.Threshold = 1.4

	LightingController:ApplyHub()
end

function LightingController:ApplyHub()
	Lighting.Ambient = HUB.Ambient
	Lighting.OutdoorAmbient = HUB.OutdoorAmbient
	Lighting.Brightness = HUB.Brightness
	Lighting.ClockTime = HUB.ClockTime
	Lighting.EnvironmentDiffuseScale = HUB.EnvDiffuse
	Lighting.EnvironmentSpecularScale = HUB.EnvSpecular
	Lighting.FogStart = 0
	Lighting.FogEnd = 100000
	Lighting.ExposureCompensation = 0
	atmosphere.Parent = Lighting
	atmosphere.Density = 0.34
	atmosphere.Offset = 0.18
	atmosphere.Color = Color3.fromRGB(214, 168, 150)
	atmosphere.Decay = Color3.fromRGB(96, 74, 110)
	atmosphere.Glare = 0.45
	atmosphere.Haze = 1.6
	grade.TintColor = Color3.fromRGB(255, 242, 228)
	grade.Brightness = 0.02
	grade.Contrast = 0.12
	grade.Saturation = 0.04
	sunRays.Enabled = true
	if clouds then clouds.Enabled = true end
	Lighting:SetAttribute("CarryLight", 0)
end

-- floor selects the biome; defaults to the first biome
function LightingController:ApplyCave(floor: number?)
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
	atmosphere.Parent = nil
	-- enough that unlit walls still read as stone instead of void
	Lighting.ExposureCompensation = 0.4
	grade.TintColor = b.Tint
	grade.Brightness = 0.03
	grade.Contrast = 0.16
	grade.Saturation = -0.08
	-- in caves nobody has lit, the player carries a soft light (client side)
	sunRays.Enabled = false
	if clouds then clouds.Enabled = false end
	Lighting:SetAttribute("CarryLight", b.Wild)
end

return LightingController
