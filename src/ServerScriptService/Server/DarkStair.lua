--!strict
-- DarkStair
-- The dark way down in the world (rules and numbers: Shared/Stairs): a black
-- archway beside the lit stair of the floors that have two. RoomController shows
-- it with its room, opens it with the lit one, and asks here whether a hero who
-- pressed Use stands at it. Floors without one are not touched.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Stairs = require(ReplicatedStorage.Shared.Stairs)

local DarkStair = {}

local TUNE = Stairs.TUNE
local FLAT = Vector3.new(1, 0, 1)

local STONE = Color3.fromRGB(36, 31, 46)
local SHUT = Color3.fromRGB(54, 60, 72) -- the same stone that seals the lit stair
local VEIL = Color3.fromRGB(8, 6, 14)
local EDGE = Color3.fromRGB(104, 72, 178)

-- what the room is cleared of, where the archway stands
local IN_THE_WAY = { Stalactite = true, Stalagmite = true, Boulder = true, Crystal = true, CrystalCore = true, CrystalTip = true,
	CrystalBase = true, CrystalBlocker = true, CrystalLight = true }

-- nothing to bump into, like the lit stair: a boss's fight goes right through
local function part(parent: Instance, name: string, size: Vector3, at: Vector3, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Position = at
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

-- two lines, sized in studs so that the signs of the two stairs never overlap
local function sign(parent: BasePart, width: number, title: string, line: string, color: Color3)
	local bb = Instance.new("BillboardGui")
	bb.Name = "StairSign"
	bb.Size = UDim2.fromScale(width, 3.2)
	bb.StudsOffset = Vector3.new(0, 1, 3)
	bb.MaxDistance = 80
	bb.LightInfluence = 0
	for i, text in { title, line } do
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position = UDim2.fromScale(0, i == 1 and 0 or 0.55)
		l.Size = UDim2.fromScale(1, i == 1 and 0.55 or 0.45)
		l.Font = i == 1 and Enum.Font.GothamBlack or Enum.Font.GothamMedium
		l.TextScaled = true
		l.TextColor3 = i == 1 and color or Color3.fromRGB(235, 228, 215)
		l.TextStrokeTransparency = 0.3
		l.Text = text
		l.Parent = bb
	end
	bb.Parent = parent
end

local function build(mid: Vector3): any
	local model = Instance.new("Model")
	model.Name = "DarkStair"
	local gate = part(model, "DarkGate", Vector3.new(10, 16, 0.4), mid, SHUT, Enum.Material.Rock)
	for _, x in { -6.1, 6.1 } do
		part(model, "DarkFrame", Vector3.new(2.4, 16.4, 2.8), mid + Vector3.new(x, 0.2, 0), STONE, Enum.Material.Slate)
		part(model, "DarkFrame", Vector3.new(3.6, 2, 4), mid + Vector3.new(x, -7, 0), STONE, Enum.Material.Slate)
		-- a thin cold line down each side: it can be found in the dark, but lights nothing
		part(model, "DarkEdge", Vector3.new(0.2, 15.6, 3), mid + Vector3.new(x * 0.8, 0, 0), EDGE, Enum.Material.Neon)
	end
	part(model, "DarkFrame", Vector3.new(16.4, 2.4, 3.2), mid + Vector3.new(0, 9.6, 0), STONE, Enum.Material.Slate)
	local wisps = Instance.new("ParticleEmitter")
	wisps.Name = "Wisps"
	wisps.Texture = "rbxasset://textures/particles/smoke_main.dds"
	wisps.Color = ColorSequence.new(Color3.fromRGB(96, 70, 160), Color3.fromRGB(20, 14, 34))
	wisps.LightEmission = 0.2
	wisps.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 2.6) })
	wisps.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 1) })
	wisps.Lifetime = NumberRange.new(1.8, 2.8)
	wisps.Speed = NumberRange.new(0.5, 1.4)
	wisps.SpreadAngle = Vector2.new(40, 40)
	wisps.Rate = 5
	wisps.Enabled = false
	wisps.Parent = gate
	return { model = model, gate = gate, at = mid, wisps = wisps, open = false }
end

local function exitOf(floorData: any): any
	return floorData.rooms[floorData.exitRoomId]
end

-- A floor is built and nobody walks it yet: does its exit have two ways down?
-- The archway stays out of the world until its room is entered.
function DarkStair:Place(floorData: any, floor: number, seed: number)
	local room = exitOf(floorData)
	if not room or not room.exitDoor or not Stairs.offered(floor, seed) then return end
	-- on the side without a doorway, if there is one
	local doors = room.doorCenters or {}
	local side = doors.E and not doors.W and -1 or 1
	local stair = build(room.exitDoor.Position + Vector3.new(side * TUNE.Beside, 0, 0))
	room.darkStair = stair
	for _, d in floorData.model:GetChildren() do
		if IN_THE_WAY[d.Name] and d:IsA("BasePart") and ((d.Position - stair.at) * FLAT).Magnitude < 11 then d:Destroy() end
	end
end

-- the exit room is found: the archway stands there, shut with stone
function DarkStair:Reveal(floorData: any)
	local room = exitOf(floorData)
	local stair = room and room.darkStair
	if stair and not stair.model.Parent then stair.model.Parent = floorData.model end
end

-- every room is clear: both ways open, and each says what it is
function DarkStair:Open(floorData: any)
	local room = exitOf(floorData)
	local stair = room and room.darkStair
	if not stair or stair.open then return end
	DarkStair:Reveal(floorData)
	stair.open = true
	stair.gate.Color = VEIL
	stair.gate.Material = Enum.Material.SmoothPlastic
	stair.gate.Transparency = 0.04
	stair.wisps.Enabled = true
	-- (made now, not before: clients look for "[E]" in a sign as it appears)
	sign(stair.gate, 19, "[E] The Dark Stair", "Dark and harder. Better gear, more treasure.", Stairs.COLOR)
	local lit = part(stair.model, "LitSign", Vector3.one, room.exitDoor.Position, STONE, Enum.Material.Slate)
	lit.Transparency = 1
	sign(lit, 13, "[E] The Lit Stair", "The next floor, as usual.", Color3.fromRGB(255, 214, 150))
end

-- which of this room's two stairs does a hero at `from` stand at, if any?
function DarkStair:At(room: any, from: Vector3): string?
	local function near(at: Vector3): boolean
		return ((from - at) * FLAT).Magnitude <= TUNE.Reach and math.abs(from.Y - at.Y) < 14
	end
	local stair = room.darkStair
	if stair and near(stair.at) then return Stairs.DARK end
	return stair and near(room.exitDoor.Position) and Stairs.LIT or nil
end

-- Turn a floor's own lamps down before it is shown. The campfire keeps its light,
-- and so do the way out and whatever a special room shows when it is entered.
function DarkStair.dimLamps(model: Model, dim: number)
	local bright = Stairs.share(dim, TUNE.Look.Lamps)
	local reach = Stairs.share(dim, TUNE.Look.LampReach)
	for _, d in model:GetDescendants() do
		if not d:IsA("PointLight") then continue end
		local on = d.Parent
		if not on or on.Name == "ExitDoor" or on.Name == "CampLight" or on:GetAttribute("SpecialPiece") then continue end
		d.Brightness *= bright
		d.Range *= reach
	end
end

return DarkStair
