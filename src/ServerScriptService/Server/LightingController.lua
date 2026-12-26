--!strict
-- LightingController
-- Sets up the Lighting stack once (sky, atmosphere, bloom, colour grading) with
-- the castle's look as the base, then tells each player's client which scene to
-- show as they move between the castle and the caves. The scenes themselves
-- are in Shared/LightScenes.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)
local LightScenes = require(ReplicatedStorage.Shared.LightScenes)
local Stairs = require(ReplicatedStorage.Shared.Stairs)

local LightingController = {}
local services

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
	local sunRays = single("SunRaysEffect") :: SunRaysEffect
	sunRays.Intensity = 0.06
	sunRays.Spread = 0.7
	local c = workspace.Terrain:FindFirstChildOfClass("Clouds") or Instance.new("Clouds")
	c.Parent = workspace.Terrain
	c.Cover = 0.58
	c.Density = 0.55
	c.Color = Color3.fromRGB(255, 214, 196)
	single("Atmosphere")
	-- named, so clients can tell it from the grades their own scripts add
	single("ColorCorrectionEffect").Name = LightScenes.GRADE
	local bloom = single("BloomEffect") :: BloomEffect

	-- soft glow on neon cores and flames without blowing out the screen
	bloom.Intensity = 0.35
	bloom.Size = 28
	bloom.Threshold = 2
	-- effects lying loose in the Workspace are drawn too, over these
	for _, child in workspace:GetChildren() do
		if child:IsA("PostEffect") then child.Enabled = false end
	end

	LightScenes.hub()
end

-- the light is each player's own: these only tell that player's client which
-- scene to show (Shared/LightScenes), so nobody else's screen changes
function LightingController:ApplyHub(player: Player)
	Net:Get(Net.Names.LightScene):FireClient(player, { kind = "hub" })
end

-- floor selects the biome; defaults to the first biome. `host`: the run state of
-- those whose floor it is, when a raid takes the hero to another group's
function LightingController:ApplyCave(player: Player, floor: number?, host: any?)
	local run = services.RunManager:GetRunState(player)
	local dark = false
	if host then dark = Stairs.isDark(host) else dark = services.RunManager:OnDarkFloor(player) end
	local snuffed = run ~= nil and run.Pacts ~= nil and run.Pacts.Snuffed == true
	Net:Get(Net.Names.LightScene):FireClient(player, { kind = "cave", floor = floor or 1, gloom = Stairs.gloom(dark, snuffed) })
end

-- the lights of a hall go out in the middle of a fight; ApplyCave brings them back
function LightingController:Douse(player: Player, floor: number)
	local g: any = Stairs.gloom(true, false)
	g.dim = 0.8
	Net:Get(Net.Names.LightScene):FireClient(player, { kind = "cave", floor = floor, gloom = g })
end

return LightingController
