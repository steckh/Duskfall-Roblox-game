--!strict
-- BossBar (client)
-- When a boss is near, shows its name and health across the top of the screen,
-- with a trailing "chip" bar so big hits read. A boss's first appearance gets a
-- title card, its enrage turns the bar to ember, and its death a "Vanquished".
-- Everything comes from the boss model (IsBoss / Enraged / Dead attributes and
-- its Humanoid), so the server needs no extra remotes.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Theme = require(ReplicatedStorage.Shared.Theme)
local UIKit = require(script.Parent.UIKit)

local BossBar = {}

local COL = Theme.UI
local RANGE = 160 -- studs: how close a boss must be to take the bar
local LOOK_EVERY = 0.15 -- seconds between looks for a boss: it goes through every foe
local ENRAGED = Color3.fromRGB(240, 110, 50)

local player = Players.LocalPlayer
local gui: ScreenGui
local frame: Frame
local nameLabel: TextLabel
local tagLabel: TextLabel
local fill: Frame
local chip: Frame
local card: Frame
local cardTitle: TextLabel
local cardSub: TextLabel

local current: Model? = nil
local chipRatio = 1
local lookAt = 0 -- when to look for a boss again
-- what the bar shows now, so a still bar isn't written every frame
local shownFill, shownChip = -1, -1
local shownEnraged: boolean? = nil
local emptying: Tween? = nil
local seen: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(className)
	for k, v in props do (inst :: any)[k] = v end
	if parent then inst.Parent = parent end
	return inst
end

local function build()
	gui = make("ScreenGui", {
		Name = "BossUI", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 5, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, player:WaitForChild("PlayerGui"))
	UIKit.fit(gui)

	frame = make("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(520, 60), Position = UDim2.new(0.5, 0, 0, 12), Visible = false,
	}, gui)
	nameLabel = make("TextLabel", {
		Text = "", Font = Theme.Fonts.Title, TextSize = 30, TextColor3 = COL.text,
		TextStrokeTransparency = 0.6, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 26),
	}, frame)
	local track = make("Frame", {
		BackgroundColor3 = COL.bg, BackgroundTransparency = 0.15, BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 14), Position = UDim2.new(0, 0, 0, 30),
	}, frame)
	UIKit.layer(track, "trough", { ZIndex = 3, Position = UDim2.fromOffset(-5, -5), Size = UDim2.new(1, 10, 1, 10) })
	make("UICorner", { CornerRadius = UDim.new(0, 4) }, track)
	chip = make("Frame", {
		BackgroundColor3 = Color3.fromRGB(240, 220, 190), BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 1, 0),
	}, track)
	make("UICorner", { CornerRadius = UDim.new(0, 4) }, chip)
	fill = make("Frame", {
		BackgroundColor3 = COL.hp, BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0), ZIndex = 2,
	}, track)
	make("UICorner", { CornerRadius = UDim.new(0, 4) }, fill)
	tagLabel = make("TextLabel", {
		Text = "", Font = Theme.Fonts.Bold, TextSize = 14, TextColor3 = COL.accent,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), Position = UDim2.new(0, 0, 0, 50),
	}, frame)

	card = make("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(700, 90), Position = UDim2.fromScale(0.5, 0.27), Visible = false,
	}, gui)
	cardTitle = make("TextLabel", {
		Text = "", Font = Theme.Fonts.Title, TextSize = 52, TextColor3 = COL.text,
		TextStrokeTransparency = 0.5, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 58),
	}, card)
	cardSub = make("TextLabel", {
		Text = "", Font = Theme.Fonts.Header, TextSize = 18, TextColor3 = COL.accent,
		TextStrokeTransparency = 0.6, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 28), Position = UDim2.new(0, 0, 0, 60),
	}, card)
	-- between the vitals and the map buttons, which stand closer on a phone
	UIKit.onResize("boss", function()
		frame.Size = UDim2.fromOffset(math.min(520, UIKit.canvas().X - 560), 60)
	end)
end

-- big centred title that fades in, holds, and fades out
local function showCard(title: string, sub: string, color: Color3)
	cardTitle.Text = title
	cardTitle.TextColor3 = color
	cardSub.Text = sub
	card.Visible = true
	for _, l in { cardTitle, cardSub } do
		l.TextTransparency = 1
		l.TextStrokeTransparency = 1
		TweenService:Create(l, TweenInfo.new(0.5), { TextTransparency = 0, TextStrokeTransparency = 0.6 }):Play()
	end
	task.delay(2.2, function()
		for _, l in { cardTitle, cardSub } do
			TweenService:Create(l, TweenInfo.new(0.8), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
		task.delay(0.85, function() card.Visible = false end)
	end)
end

local function nearestBoss(): Model?
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return nil end
	local best, bestD = nil, RANGE
	for _, m in CollectionService:GetTagged("Enemy") do
		if not m:IsA("Model") or m:GetAttribute("IsBoss") ~= true or m:GetAttribute("Dead") then continue end
		local r = m.PrimaryPart
		if r then
			local d = (r.Position - root.Position).Magnitude
			if d < bestD then best, bestD = m, d end
		end
	end
	return best
end

local function onDeath(boss: Model)
	showCard("Vanquished", boss.Name, COL.gold)
	local t = TweenService:Create(fill, TweenInfo.new(0.3), { Size = UDim2.new(0, 0, 1, 0) })
	emptying = t
	t:Play()
	task.delay(1.2, function()
		if current == nil then frame.Visible = false end
	end)
end

-- has the hero left the boss's fight (home while friends fight on)?
local function leftBehind(boss: Model): boolean
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return false end
	local r = boss.PrimaryPart
	return r == nil or (r.Position - root.Position).Magnitude > RANGE * 2
end

local function step(dt: number)
	-- this gui stands above the menus' one: get out of their way
	local clear = not UIKit.anyOpen()
	if gui.Enabled ~= clear then gui.Enabled = clear end
	-- keep the bar on the boss it shows until that boss dies
	if current and (not current.Parent or current:GetAttribute("Dead")) then
		local dead = current
		current = nil
		-- (cleared away with its run: nobody vanquished it)
		if dead:GetAttribute("Dead") and not leftBehind(dead) then onDeath(dead) else frame.Visible = false end
	elseif current and leftBehind(current) then
		current = nil
		frame.Visible = false
	end
	if not current and os.clock() >= lookAt then
		lookAt = os.clock() + LOOK_EVERY
		local b = nearestBoss()
		if b then
			current = b
			chipRatio = 1
			-- the bar still holds the last boss's end: write all of it anew
			if emptying then emptying:Cancel(); emptying = nil end
			shownFill, shownChip, shownEnraged = -1, -1, nil
			frame.Visible = true
			nameLabel.Text = b.Name
			if not seen[b] then
				seen[b] = true
				local floor = b:GetAttribute("Floor")
				showCard(b.Name, floor and ("Guardian of Floor " .. tostring(floor)) or "", COL.text)
			end
		end
	end
	local boss = current
	if not boss then return end
	local hum = boss:FindFirstChildOfClass("Humanoid")
	if not hum or hum.MaxHealth <= 0 then return end
	local ratio = math.clamp(hum.Health / hum.MaxHealth, 0, 1)
	if ratio ~= shownFill then
		shownFill = ratio
		fill.Size = UDim2.new(ratio, 0, 1, 0)
	end
	-- the chip trails the fill, catching up after a short pause
	if chipRatio > ratio then
		chipRatio = math.max(ratio, chipRatio - dt * 0.35)
	else
		chipRatio = ratio
	end
	if chipRatio ~= shownChip then
		shownChip = chipRatio
		chip.Size = UDim2.new(chipRatio, 0, 1, 0)
	end
	local enraged = boss:GetAttribute("Enraged") == true
	if enraged ~= shownEnraged then
		shownEnraged = enraged
		fill.BackgroundColor3 = enraged and ENRAGED or COL.hp
		tagLabel.Text = enraged and "Enraged" or ""
	end
end

function BossBar:Init()
	build()
	RunService.RenderStepped:Connect(step)
end

return BossBar
