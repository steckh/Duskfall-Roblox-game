--!strict
-- NewsBoard
-- The notice board near the castle's spawn, and the hint a returning hero gets
-- when Shared/News has something they haven't been told about. The board is a
-- station like the others (Hub:HandleInteract): using it opens the News page
-- (Client/NewsUI), which the castle menu opens as well.
--
-- profile.NewsSeen = the Number of the last update they were told about, made on
-- first use.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local News = require(ReplicatedStorage.Shared.News)

local NewsBoard = {}
local services: any

local HINT_AFTER = 9 -- seconds after joining: past the loading screen and the daily reward's notice

-- ===== the board =====
-- To the right of the arriving hero, on the side of the Heroes stand; the
-- leaderboard is across the carpet. From Hub's plan, in studs from the spawn
-- (0, -100): the carpet reaches 7 to each side, the bases of the piers start
-- at 32, a candelabra stands at (-30, -2) and a knight, 7 wide, at (-28.5, 22).
-- The board is 11 wide with its roof. At (-25, 10) it keeps about 3 studs from
-- the knight and 7 from the middle of the candelabra, and the straight way from
-- the spawn to the Heroes stand passes 6 studs clear of its near end.
local AT = Vector3.new(-25, 0, 10)
local SPAWN_HEIGHT = 4 -- Hub.points.spawn hangs this far above the floor

local OAK = { Material = Enum.Material.Wood, Color = Color3.fromRGB(74, 52, 32) }
local PLANKS = { Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(96, 68, 38) }
local GOLD = { Material = Enum.Material.Metal, Color = Color3.fromRGB(212, 172, 86) }
local SLATE = { Material = Enum.Material.Slate, Color = Color3.fromRGB(92, 100, 120) }
local STONE = { Material = Enum.Material.Slate, Color = Color3.fromRGB(66, 62, 70) }

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, style: any, solid: boolean): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.CanCollide, p.CanQuery, p.CanTouch = solid, solid, false
	p.Size = size
	p.CFrame = cf
	p.Material = style.Material
	p.Color = style.Color
	p.Parent = parent
	return p
end

local function label(parent: Instance, text: string, font: Enum.Font, size: number, color: Color3, y: number, h: number)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromOffset(12, y)
	l.Size = UDim2.new(1, -24, 0, h)
	l.Font = font
	l.TextSize = size
	l.TextColor3 = color
	l.TextWrapped = true
	l.Text = text
	l.Parent = parent
end

-- The castle itself is saved in the place, so this is put up at every server
-- start, like the Smith. Nine parts and no light of its own.
local function build()
	local hub = workspace:FindFirstChild("Hub")
	if not hub or hub:FindFirstChild("NewsBoard") then return end
	local spawn = services.Hub.points.spawn
	local floor = Vector3.new(spawn.X, spawn.Y - SPAWN_HEIGHT, spawn.Z)
	-- its face, the frame's -Z, looks at the spawn
	local f = CFrame.lookAt(floor + AT, floor)
	local m = Instance.new("Model")
	m.Name = "NewsBoard"
	for _, x in { -4.6, 4.6 } do
		part(m, "Foot", Vector3.new(1.6, 0.8, 1.6), f * CFrame.new(x, 0.4, 0), STONE, true)
		part(m, "Post", Vector3.new(0.7, 8.9, 0.7), f * CFrame.new(x, 4.45, 0), OAK, true)
	end
	local board = part(m, "Board", Vector3.new(8.5, 5.6, 0.4), f * CFrame.new(0, 5.2, 0), PLANKS, true)
	for _, y in { 2.2, 8.2 } do
		part(m, "Rail", Vector3.new(8.5, 0.4, 0.6), f * CFrame.new(0, y, 0), GOLD, false)
	end
	for _, s in { -1, 1 } do
		part(m, "Roof", Vector3.new(5.6, 0.35, 2.2), f * CFrame.new(s * 2.5, 9.6, 0) * CFrame.Angles(0, 0, -s * math.rad(20)), SLATE, false)
	end
	board:SetAttribute("HubInteract", "news")

	-- one sheet of parchment with the newest headline
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.4
	gui.MaxDistance = 120
	local sheet = Instance.new("Frame")
	sheet.BackgroundColor3 = Color3.fromRGB(214, 192, 152)
	sheet.BorderSizePixel = 0
	sheet.AnchorPoint = Vector2.new(0.5, 0.5)
	sheet.Position = UDim2.fromScale(0.5, 0.5)
	sheet.Size = UDim2.new(1, -36, 1, -28)
	sheet.Rotation = -1
	sheet.Parent = gui
	local ink = Color3.fromRGB(44, 26, 15)
	label(sheet, "What's New", Enum.Font.Fondamento, 46, Color3.fromRGB(124, 40, 20), 8, 52)
	local newest = News.latest()
	if newest then
		label(sheet, newest.Title, Enum.Font.Fondamento, 32, ink, 66, 76)
		label(sheet, newest.Date, Enum.Font.Fondamento, 22, Color3.fromRGB(80, 54, 32), 150, 28)
	end
	gui.Parent = board

	-- the sign over it (the client rewrites "press E" for each device)
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(200, 44)
	bb.StudsOffset = Vector3.new(0, 6.8, 0)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 80
	bb.Adornee = board
	local words = Instance.new("TextLabel")
	words.BackgroundTransparency = 1
	words.Size = UDim2.fromScale(1, 1)
	words.Font = Enum.Font.Fondamento
	words.TextSize = 22
	words.TextColor3 = Color3.fromRGB(255, 205, 130)
	words.TextStrokeTransparency = 0.35
	words.Text = "What's New — press E"
	words.Parent = bb
	bb.Parent = board
	m.Parent = hub
end

-- ===== the hint =====

-- the update to tell this hero about, or nil. A hero who hasn't finished a run
-- has the intro and the tutorial to follow: what is out now is not news to them.
function NewsBoard.untold(profile: any): number?
	local newest = News.latest()
	if not newest then return nil end
	local seen = profile.NewsSeen
	if type(seen) == "number" and seen >= newest.Number then return nil end
	if (tonumber(profile.TotalRuns) or 0) < 1 then
		profile.NewsSeen = newest.Number
		return nil
	end
	return newest.Number
end

local function join(player: Player)
	while player.Parent == Players and not services.DataService:Get(player) do task.wait(0.5) end
	local profile = services.DataService:Get(player)
	if not profile or not NewsBoard.untold(profile) then return end
	task.wait(HINT_AFTER)
	-- put straight back into a run they had left: it can wait till they are out
	while player.Parent == Players and services.RunManager:GetRunState(player) do task.wait(5) end
	profile = services.DataService:Get(player)
	local number = profile and NewsBoard.untold(profile)
	if player.Parent ~= Players or not number then return end
	-- told once, whether they go and read it or not
	profile.NewsSeen = number
	player:SetAttribute("NewsHint", number) -- NewsUI shows it
end

function NewsBoard:Init(s)
	services = s
	-- (a castle without its notice board still has to open)
	local ok, err = pcall(build)
	if not ok then warn("[NewsBoard] " .. tostring(err)) end
	Players.PlayerAdded:Connect(join)
	for _, p in Players:GetPlayers() do task.spawn(join, p) end
end

return NewsBoard
