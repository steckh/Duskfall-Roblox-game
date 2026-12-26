--!strict
-- TrophyService
-- The trophy shelf (Shared/Trophies): puts one up in the castle and in every
-- lair, takes the Echoes for a new trophy, and keeps each hero's trophies on
-- their player as an attribute. What stands on the shelf is drawn by each
-- client (Client/TrophyShelf), since every hero has their own.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local Trophies = require(ReplicatedStorage.Shared.Trophies)

local TrophyService = {}
local services: any

local STONE = { Material = Enum.Material.Slate, Color = Color3.fromRGB(74, 70, 80) }
local OAK = { Material = Enum.Material.Wood, Color = Color3.fromRGB(74, 52, 32) }
local GOLD = { Material = Enum.Material.Metal, Color = Color3.fromRGB(212, 172, 86) }
local GOLD_TEXT = Color3.fromRGB(255, 205, 130)

-- in the castle: behind the arriving hero, clear of the carpet
local CASTLE = CFrame.new(14.5, 0, -17) * CFrame.Angles(0, math.rad(180), 0)
local SPAWN_HEIGHT = 4 -- Hub.points.spawn hangs this far above the floor

-- A shelf standing at `cf` (on the floor, facing -Z). Returns its station part.
function TrophyService.place(parent: Instance, cf: CFrame): BasePart
	local m = Instance.new("Model")
	m.Name = "TrophyShelf"
	local size, step = Trophies.SIZE, Trophies.STEP
	local function part(name: string, s: Vector3, at: CFrame, style: any, solid: boolean): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		p.CanCollide, p.CanQuery, p.CanTouch = solid, solid, false
		p.CastShadow = solid
		p.Size, p.CFrame = s, cf * at
		p.Material, p.Color = style.Material, style.Color
		p.Parent = m
		return p
	end
	local low = part("Low", Vector3.new(size.X, step.X - 0.3, size.Z), CFrame.new(0, (step.X - 0.3) / 2, 0), STONE, true)
	part("LowTop", Vector3.new(size.X + 0.5, 0.3, size.Z + 0.4), CFrame.new(0, step.X - 0.15, 0), OAK, true)
	part("High", Vector3.new(size.X - 1, step.Y - step.X - 0.3, 1.8), CFrame.new(0, (step.Y + step.X - 0.3) / 2, 0.9), STONE, true)
	part("HighTop", Vector3.new(size.X - 0.5, 0.3, 2), CFrame.new(0, step.Y - 0.15, 0.9), OAK, true)
	part("LowTrim", Vector3.new(size.X + 0.1, 0.22, 0.12), CFrame.new(0, step.X - 0.62, -size.Z / 2), GOLD, false)
	part("HighTrim", Vector3.new(size.X - 0.9, 0.22, 0.12), CFrame.new(0, step.Y - 0.62, 0), GOLD, false)
	for _, x in { -1, 1 } do
		part("Post", Vector3.new(0.9, step.Y + 0.6, 0.9), CFrame.new(x * (size.X / 2 + 0.2), (step.Y + 0.6) / 2, 1.2), OAK, true)
		part("Knob", Vector3.new(1.1, 0.4, 1.1), CFrame.new(x * (size.X / 2 + 0.2), step.Y + 0.8, 1.2), GOLD, false)
	end
	for i in Trophies.ORDER do
		part("Foot", Vector3.new(1.7, 0.16, 1.5), Trophies.spot(i) * CFrame.new(0, 0.08, 0), STONE, false)
	end
	local light = Instance.new("PointLight")
	light.Color, light.Range, light.Brightness, light.Shadows = Color3.fromRGB(255, 214, 160), 13, 0.9, false
	local lamp = part("ShelfLight", Vector3.new(0.2, 0.2, 0.2), CFrame.new(0, 6.6, -4), GOLD, false)
	lamp.Transparency = 1
	light.Parent = lamp

	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(200, 44)
	bb.StudsOffsetWorldSpace = Vector3.new(0, 7.4, 0)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 80
	bb.Adornee = low
	local words = Instance.new("TextLabel")
	words.BackgroundTransparency = 1
	words.Size = UDim2.fromScale(1, 1)
	words.Font = Enum.Font.Fondamento
	words.TextSize = 22
	words.TextColor3 = GOLD_TEXT
	words.TextStrokeTransparency = 0.35
	words.Text = "Trophies — press E"
	words.Parent = bb
	bb.Parent = low

	low:SetAttribute("HubInteract", "trophies")
	low:SetAttribute("Stand", cf) -- the clients put the trophies up from here
	CollectionService:AddTag(low, Trophies.TAG)
	m.Parent = parent
	return low
end

local function killsOf(player: Player, id: string): number
	local codex = services.DataService:Codex(player)
	return codex and tonumber(codex.Foes[id]) or 0
end

-- the player's own trophies, for every client to read
function TrophyService:Show(player: Player, profile: any)
	local packed = Trophies.pack(profile.Trophies)
	if player:GetAttribute(Trophies.ATTRIBUTE) ~= packed then player:SetAttribute(Trophies.ATTRIBUTE, packed) end
end

-- order the next trophy of a boss
function TrophyService:Buy(player: Player, id: any)
	if not Trophies.isBoss(id) or services.RunManager:GetRunState(player) then return end
	local profile = services.DataService:Get(player)
	if not profile then return end
	local function say(text: string, rarity: string)
		Net:Get(Net.Names.Notify):FireClient(player, { text = text, rarity = rarity })
	end
	local book = type(profile.Trophies) == "table" and profile.Trophies or {}
	local grade, why = Trophies.nextFor(tonumber(book[id]) or 0, killsOf(player, id))
	if not grade then
		say((why :: string) .. ".", "Common")
		return
	end
	local def = Trophies.GRADES[grade]
	if (profile.Echoes or 0) < def.Cost then
		say("Not enough Echoes.", "Common")
		return
	end
	profile.Echoes -= def.Cost
	book[id] = grade
	profile.Trophies = book
	if services.Analytics then services.Analytics:Echoes(player, -def.Cost, "Decoration", ("Trophy_%s_%d"):format(id, grade)) end
	say(("<b>%s</b>, %s, stands on your shelf."):format(Enemies[id].Name, def.Did), grade == 3 and "Legendary" or grade == 2 and "Rare" or "Uncommon")
	services.PlayerManager:SyncProfile(player)
	services.DataService:Save(player)
end

function TrophyService:Init(s: any)
	services = s
	local hub = workspace:FindFirstChild("Hub")
	if hub and not hub:FindFirstChild("TrophyShelf") then
		local spawn = services.Hub.points.spawn
		TrophyService.place(hub, CFrame.new(spawn.X, spawn.Y - SPAWN_HEIGHT, spawn.Z) * CASTLE)
	end
end

return TrophyService
