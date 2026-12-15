--!strict
-- LightingController
-- Switches global Lighting between a bright neutral "Hub" mood and a dark, cool
-- teal "Cave" mood for runs. Because Lighting is global, we apply cave mood when
-- a run starts and restore hub mood when the player returns to the hub, so the
-- menu never goes pitch black. Kept readable (not too dark) on purpose.

local Lighting = game:GetService("Lighting")

local LightingController = {}
local services

local atmosphere: Atmosphere
local colorCorrection: ColorCorrectionEffect

local HUB = {
	Ambient = Color3.fromRGB(70, 75, 90),
	OutdoorAmbient = Color3.fromRGB(120, 125, 140),
	Brightness = 2,
	FogEnd = 100000,
	ClockTime = 14,
}

local CAVE = {
	-- dark but readable; cool teal ambient so enemies stay visible
	Ambient = Color3.fromRGB(40, 55, 65),
	OutdoorAmbient = Color3.fromRGB(35, 50, 60),
	Brightness = 1,
	ClockTime = 0,
}

function LightingController:Init(s)
	services = s

	-- ensure an Atmosphere + ColorCorrection exist for the cave fog/tint
	atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atmosphere.Parent = Lighting
	colorCorrection = Lighting:FindFirstChildOfClass("ColorCorrectionEffect") or Instance.new("ColorCorrectionEffect")
	colorCorrection.Parent = Lighting

	LightingController:ApplyHub()
end

function LightingController:ApplyHub()
	Lighting.Ambient = HUB.Ambient
	Lighting.OutdoorAmbient = HUB.OutdoorAmbient
	Lighting.Brightness = HUB.Brightness
	Lighting.ClockTime = HUB.ClockTime
	Lighting.FogEnd = 100000
	if atmosphere then
		atmosphere.Density = 0.3
		atmosphere.Color = Color3.fromRGB(200, 210, 225)
		atmosphere.Haze = 0
	end
	if colorCorrection then
		colorCorrection.TintColor = Color3.fromRGB(255, 255, 255)
		colorCorrection.Brightness = 0
		colorCorrection.Contrast = 0
		colorCorrection.Saturation = 0
	end
end

function LightingController:ApplyCave()
	Lighting.Ambient = CAVE.Ambient
	Lighting.OutdoorAmbient = CAVE.OutdoorAmbient
	Lighting.Brightness = CAVE.Brightness
	Lighting.ClockTime = CAVE.ClockTime
	Lighting.FogEnd = 220
	Lighting.FogStart = 40
	Lighting.FogColor = Color3.fromRGB(20, 35, 45)
	if atmosphere then
		atmosphere.Density = 0.42
		atmosphere.Color = Color3.fromRGB(60, 110, 130)   -- teal haze
		atmosphere.Decay = Color3.fromRGB(20, 40, 55)
		atmosphere.Haze = 1.5
		atmosphere.Glare = 0.2
	end
	if colorCorrection then
		colorCorrection.TintColor = Color3.fromRGB(190, 225, 245)  -- cool tint
		colorCorrection.Brightness = 0.02
		colorCorrection.Contrast = 0.12
		colorCorrection.Saturation = 0.1
	end
end

return LightingController
