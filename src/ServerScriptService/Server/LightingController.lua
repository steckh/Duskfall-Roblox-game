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

local HUB = {
	-- the hall is enclosed, so ambient carries it; braziers add the warmth
	Ambient = Color3.fromRGB(104, 92, 98),
	OutdoorAmbient = Color3.fromRGB(128, 112, 118),
	Brightness = 2,
	ClockTime = 17.4, -- late golden hour
	EnvDiffuse = 0.5,
	EnvSpecular = 0.6,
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
		if child:IsA("SunRaysEffect") or child:IsA("DepthOfFieldEffect") then
			child:Destroy()
		end
	end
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
	atmosphere.Density = 0.32
	atmosphere.Offset = 0.1
	atmosphere.Color = Color3.fromRGB(198, 160, 150)
	atmosphere.Decay = Color3.fromRGB(92, 70, 96)
	atmosphere.Glare = 0.3
	atmosphere.Haze = 1.2
	grade.TintColor = Color3.fromRGB(255, 244, 232)
	grade.Brightness = 0
	grade.Contrast = 0.08
	grade.Saturation = -0.05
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
	Lighting:SetAttribute("CarryLight", b.Wild)
end

return LightingController
