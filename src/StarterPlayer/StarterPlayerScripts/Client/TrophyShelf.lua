--!strict
-- TrophyShelf (client)
-- Puts the trophies on every shelf (server: TrophyService): this player's own,
-- or those of whoever they picked in the trophy window. The likenesses are the
-- bosses' own models made small, so nothing extra has to load.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Trophies = require(ReplicatedStorage.Shared.Trophies)

local TrophyShelf = {}
local player = Players.LocalPlayer

local TALL, WIDE = 2.6, 2.05 -- as big as fits its place, in studs
local STONE = Color3.fromRGB(104, 102, 112)
local GOLD = Color3.fromRGB(196, 134, 36)

local shelves: { [BasePart]: Folder } = {}
local whose: Player = player
TrophyShelf.Changed = Instance.new("BindableEvent")

-- a boss's model as a trophy of this grade, its feet at the origin; nil if the
-- place has no model of it
function TrophyShelf.figure(id: string, grade: number): BasePart?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Enemies")
	local model = folder and folder:FindFirstChild(id)
	local mesh = model and (model:IsA("BasePart") and model or model:FindFirstChildWhichIsA("MeshPart", true)) :: MeshPart?
	if not mesh then return nil end
	local p = mesh:Clone()
	for _, c in p:GetChildren() do
		if not (c:IsA("SurfaceAppearance") and grade == 2) then c:Destroy() end
	end
	local s = mesh.Size
	p.Size = s * math.min(TALL / s.Y, WIDE / s.X, 1.7 / s.Z)
	p.Name = "Trophy_" .. id
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Transparency = 0
	if grade ~= 2 then
		p.TextureID = ""
		p.MaterialVariant = ""
		p.Material = grade == 3 and Enum.Material.Metal or Enum.Material.Slate
		p.Color = grade == 3 and GOLD or STONE
		p.Reflectance = grade == 3 and 0.12 or 0
	end
	p.CFrame = CFrame.new(0, p.Size.Y / 2, 0)
	return p
end

local function draw(low: BasePart)
	local folder = shelves[low]
	local stand = low:GetAttribute("Stand")
	if not folder or typeof(stand) ~= "CFrame" then return end
	folder:ClearAllChildren()
	local book = Trophies.unpack(whose:GetAttribute(Trophies.ATTRIBUTE))
	for i, id in Trophies.ORDER do
		local grade = book[id] or 0
		if grade == 0 then continue end
		local p = TrophyShelf.figure(id, grade)
		if not p then continue end
		p.CFrame = stand * Trophies.spot(i) * CFrame.new(0, 0.16, 0) * p.CFrame
		p.Parent = folder
	end
end

local function drawAll()
	for low in shelves do draw(low) end
	TrophyShelf.Changed:Fire()
end

function TrophyShelf.Whose(): Player return whose end

-- the players whose trophies can be looked at: yourself first
function TrophyShelf.Heroes(): { Player }
	local list = { player }
	for _, p in Players:GetPlayers() do
		if p ~= player and p:GetAttribute(Trophies.ATTRIBUTE) then table.insert(list, p) end
	end
	return list
end

function TrophyShelf.LookAt(p: Player)
	if p == whose or not p.Parent then return end
	whose = p
	drawAll()
end

function TrophyShelf:Init()
	local function add(low: Instance)
		if not low:IsA("BasePart") or shelves[low] then return end
		local folder = Instance.new("Folder")
		folder.Name = "Trophies"
		folder.Parent = workspace
		shelves[low] = folder
		draw(low)
	end
	CollectionService:GetInstanceAddedSignal(Trophies.TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(Trophies.TAG):Connect(function(low)
		local folder = shelves[low :: BasePart]
		if folder then folder:Destroy() end
		shelves[low :: BasePart] = nil
	end)
	for _, low in CollectionService:GetTagged(Trophies.TAG) do add(low) end
	local function watch(p: Player)
		p:GetAttributeChangedSignal(Trophies.ATTRIBUTE):Connect(function()
			if p == whose then drawAll() end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do watch(p) end
	Players.PlayerRemoving:Connect(function(p)
		if p == whose then whose = player; drawAll() end
	end)
end

return TrophyShelf
