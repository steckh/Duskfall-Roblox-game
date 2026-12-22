--!strict
-- LeaderboardService
-- The all-time board in the castle: every hero's deepest floor goes into one
-- OrderedDataStore, and a stone board beside the spawn shows the top ten
-- (each depth lobby gets a copy too, via PlaceAt).
-- Scores are sent when a profile's BestFloor rises (PlayerManager:SyncProfile
-- calls Note). Everything is pcall-guarded: with no DataStore access the board
-- simply says it is quiet.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local GameConfig = require(game:GetService("ReplicatedStorage").Shared.GameConfig)

local LeaderboardService = {}
local services

local STORE_NAME = "BestFloor_v1"
local REFRESH = 90
local ROWS = 10
-- beside the castle spawn, turned to face it
local BOARD_POS = Vector3.new(24, 57, -96)

local store: OrderedDataStore? = nil
local sent: { [number]: number } = {}
local names: { [number]: string } = {}
-- every board placed (the castle's, and one in each depth lobby), refreshed together
type Board = { rows: { TextLabel }, status: TextLabel }
local boards: { Board } = {}
local lastPage: { any }? = nil

local function nameOf(userId: number): string
	if names[userId] then return names[userId] end
	local p = Players:GetPlayerByUserId(userId)
	local name = p and p.DisplayName or nil
	if not name then
		local ok, n = pcall(function() return Players:GetNameFromUserIdAsync(userId) end)
		name = ok and n or ("Hero " .. userId)
	end
	names[userId] = name :: string
	return name :: string
end

local function part(props): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do (p :: any)[k] = v end
	return p
end

local paint: (Board) -> ()

-- a stone board whose front (the CFrame's -Z) shows the top ten; `face` is its centre
local function build(face: CFrame, parent: Instance)
	local model = Instance.new("Model")
	model.Name = "Leaderboard"
	local rowLabels: { TextLabel } = {}
	local slab = part({
		Name = "Board", Size = Vector3.new(11, 13, 0.8), CFrame = face,
		Material = Enum.Material.Slate, Color = Color3.fromRGB(46, 42, 52),
	})
	slab.Parent = model
	part({ Name = "Frame", Size = Vector3.new(12, 0.8, 1.2), CFrame = face * CFrame.new(0, 6.7, 0),
		Material = Enum.Material.Metal, Color = Color3.fromRGB(150, 118, 70) }).Parent = model
	part({ Name = "Plinth", Size = Vector3.new(12, 1.2, 2.4), CFrame = face * CFrame.new(0, -7, 0),
		Material = Enum.Material.Slate, Color = Color3.fromRGB(70, 64, 74) }).Parent = model
	for _, x in { -5.4, 5.4 } do
		part({ Name = "Post", Size = Vector3.new(0.8, 14, 0.8), CFrame = face * CFrame.new(x, 0, -0.3),
			Material = Enum.Material.Metal, Color = Color3.fromRGB(150, 118, 70) }).Parent = model
	end
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 200, 140); light.Range = 14; light.Brightness = 1.2
	light.Parent = slab

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.2
	gui.MaxDistance = 120
	gui.Parent = slab
	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Size = UDim2.new(1, 0, 0, 60)
	title.Position = UDim2.new(0, 0, 0, 16)
	title.Font = Enum.Font.Fondamento
	title.TextSize = 46
	title.TextColor3 = Color3.fromRGB(255, 205, 130)
	title.Text = "Deepest Descents"
	title.Parent = gui
	local status = Instance.new("TextLabel")
	status.BackgroundTransparency = 1
	status.Size = UDim2.new(1, 0, 0, 30)
	status.Position = UDim2.new(0, 0, 0, 74)
	status.Font = Enum.Font.Gotham
	status.TextSize = 20
	status.TextColor3 = Color3.fromRGB(170, 160, 180)
	status.Text = "The board is quiet."
	status.Parent = gui
	for i = 1, ROWS do
		local row = Instance.new("TextLabel")
		row.BackgroundTransparency = 1
		row.Size = UDim2.new(1, -60, 0, 38)
		row.Position = UDim2.new(0, 30, 0, 110 + (i - 1) * 38)
		row.Font = Enum.Font.GothamMedium
		row.TextSize = 24
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.RichText = true
		row.TextColor3 = i == 1 and Color3.fromRGB(255, 215, 110) or i <= 3 and Color3.fromRGB(220, 220, 235) or Color3.fromRGB(180, 176, 190)
		row.Text = ""
		row.Parent = gui
		rowLabels[i] = row
	end
	model.Parent = parent
	local b: Board = { rows = rowLabels, status = status }
	table.insert(boards, b)
	paint(b)
end

paint = function(b: Board)
	local page = lastPage
	if not page then return end
	for i = 1, ROWS do
		local e = page[i]
		if e then
			local uid = tonumber(e.key) or 0
			b.rows[i].Text = ("%d.  %s  <font color=\"#E6B85C\">floor %d</font>"):format(i, nameOf(uid), e.value)
		else
			b.rows[i].Text = ""
		end
	end
	b.status.Text = #page > 0 and "All heroes, all time" or "No one has descended yet."
end

-- another board, e.g. in a depth lobby (SanctuaryService); it shows the
-- same top ten as the castle's and refreshes with it
function LeaderboardService:PlaceAt(face: CFrame, parent: Instance)
	pcall(build, face, parent)
end

local function refresh()
	if not store then return end
	local ok, page = pcall(function()
		return (store :: OrderedDataStore):GetSortedAsync(false, ROWS):GetCurrentPage()
	end)
	if not ok or type(page) ~= "table" then return end
	lastPage = page
	for _, b in boards do
		if b.status.Parent then pcall(paint, b) end
	end
end

-- a profile's best floor; sent only when it beats what this server last sent
function LeaderboardService:Note(player: Player, bestFloor: number)
	if not store or bestFloor <= 0 or (sent[player.UserId] or 0) >= bestFloor then return end
	sent[player.UserId] = bestFloor
	task.spawn(function()
		pcall(function()
			(store :: OrderedDataStore):UpdateAsync(tostring(player.UserId), function(old)
				if type(old) == "number" and old >= bestFloor then return nil end
				return bestFloor
			end)
		end)
	end)
end

function LeaderboardService:Init(s)
	services = s
	local ok, st = pcall(function() return DataStoreService:GetOrderedDataStore(GameConfig.StorePrefix .. STORE_NAME) end)
	store = ok and st or nil
	pcall(build, CFrame.lookAt(BOARD_POS, BOARD_POS + Vector3.new(-1, 0, 0)), workspace)
	Players.PlayerRemoving:Connect(function(p) sent[p.UserId] = nil end)
	task.spawn(function()
		while true do
			pcall(refresh)
			task.wait(REFRESH)
		end
	end)
	return true
end

return LeaderboardService
