--!strict
-- CastleFolk
-- The people who live in the castle besides the Smith: bodies from
-- ReplicatedStorage.Assets.People (tools/bake_hero.lua) at their places in the
-- hall, each with something in hand. What they say is Shared/CastleTalk, shown
-- by Client/HubBanter; Client/HubLife lets them breathe and turn their heads.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CastleFolk = {}

type Person = { id: string, title: string, at: Vector3, face: Vector3, opens: string?, body: string? }

-- places on the hall's floor, from its middle; `face` is where they look, and
-- `body` a hero's outfit for someone who has no body of their own
local FOLK: { Person } = {
	{ id = "Archivist", title = "📖 Archivist — press E", at = Vector3.new(-61, 0, 6), face = Vector3.new(-30, 0, -8), opens = "codex" },
	{ id = "Delver", title = "Old Delver", at = Vector3.new(25, 0, -13), face = Vector3.new(4, 0, -60), body = "Gunslinger" },
	{ id = "YardMaster", title = "⚔ Yard Master — press E", at = Vector3.new(61, 0, 10), face = Vector3.new(30, 0, -8), opens = "mastery" },
}

local function asset(folder: string, name: string): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local f = assets and assets:FindFirstChild(folder)
	return f and f:FindFirstChild(name)
end

-- hang a prop on a body part; `size` is its longest side
local function carry(npc: Model, to: string, folder: string, name: string, size: number, offset: CFrame)
	local host = npc:FindFirstChild(to) :: BasePart?
	local found = asset(folder, name)
	if not host or not found then return end
	local thing = found:Clone()
	local parts: { BasePart } = {}
	if thing:IsA("BasePart") then table.insert(parts, thing) end
	for _, d in thing:GetDescendants() do
		if d:IsA("BasePart") then table.insert(parts, d) elseif d:IsA("JointInstance") or d:IsA("WeldConstraint") then d:Destroy() end
	end
	local m: Model
	if thing:IsA("Model") then m = thing else
		m = Instance.new("Model")
		thing.Parent = m
	end
	local _, box = m:GetBoundingBox()
	m:ScaleTo(m:GetScale() * size / math.max(box.X, box.Y, box.Z))
	local hold = host:FindFirstChild("Upright") :: Attachment?
	m:PivotTo(host.CFrame * (hold and hold.CFrame or CFrame.identity) * offset)
	for _, p in parts do
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.Massless = false, false, false, false, true
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1, w.Parent = host, p, p
	end
	m.Name = "Held"
	m.Parent = npc
end
CastleFolk.carry = carry -- (the strangers of the dungeon carry things too)

local HANDS: { [string]: (Model) -> () } = {
	Archivist = function(npc) carry(npc, "LeftHand", "Gear", "Tome", 0.95, CFrame.new(-0.1, -0.1, -0.35)) end,
	Delver = function(npc) carry(npc, "RightHand", "Props", "Lantern", 1.3, CFrame.new(0, -0.7, -0.1)) end,
	YardMaster = function(npc) carry(npc, "RightHand", "Gear", "Sword", 3.4, CFrame.new(0, -1.5, 0) * CFrame.Angles(math.rad(180), 0, 0)) end,
}

local function place(hub: Instance, origin: Vector3, who: Person)
	local body = asset("People", who.id) or (who.body and asset("Heroes", who.body))
	if not body or hub:FindFirstChild(who.id) then return end
	local npc = body:Clone() :: Model
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart
	local head = npc:FindFirstChild("Head") :: BasePart
	root.PivotOffset = CFrame.identity -- (the generated bodies have theirs at the feet)
	-- on the real floor
	local stand = origin + who.at
	local hit = workspace:Raycast(stand + Vector3.new(0, 10, 0), Vector3.new(0, -24, 0))
	if hit then stand = hit.Position end
	local feet = (npc:GetAttribute("Feet") :: number?) or -3
	local at = stand - Vector3.new(0, feet, 0)
	local look = origin + who.face
	npc:PivotTo(CFrame.lookAt(at, Vector3.new(look.X, at.Y, look.Z)))
	root.Anchored = true
	HANDS[who.id](npc)

	local bb = Instance.new("BillboardGui")
	bb.Size, bb.StudsOffset, bb.MaxDistance = UDim2.fromOffset(240, 50), Vector3.new(0, 1.5, 0), 70
	bb.Adornee, bb.Parent = head, head
	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency, lbl.Size = 1, UDim2.fromScale(1, 1)
	lbl.Font, lbl.TextSize, lbl.TextColor3, lbl.TextStrokeTransparency = Enum.Font.Fondamento, 24, Color3.fromRGB(255, 205, 130), 0.3
	lbl.Text, lbl.Parent = who.title, bb

	-- a little light on the face: the aisles are dim
	local lamp = Instance.new("Attachment")
	lamp.Name, lamp.Position, lamp.Parent = "FaceLight", Vector3.new(0, 2.6, -3.2), root
	local glow = Instance.new("PointLight")
	glow.Color, glow.Brightness, glow.Range, glow.Shadows, glow.Parent = Color3.fromRGB(255, 214, 170), 0.9, 9, false, lamp

	if who.opens then root:SetAttribute("HubInteract", who.opens) end
	npc:SetAttribute("Talks", who.id)
	npc.Name = who.id
	npc.Parent = hub
	CollectionService:AddTag(npc, "CastleFolk")
end

-- `origin` is the middle of the hall, at floor level
function CastleFolk.build(origin: Vector3)
	local hub = workspace:FindFirstChild("Hub")
	if not hub then return end
	for _, who in FOLK do
		local ok, err = pcall(place, hub, origin, who)
		if not ok then warn("[CastleFolk] " .. who.id .. " not placed: " .. tostring(err)) end
	end
end

return CastleFolk
