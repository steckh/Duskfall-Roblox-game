--!strict
-- CampUI (client)
-- Everything the player sees of the campfire: its menu, the camps to raid, the
-- dark while asleep, the panel and marker during a raid, and the moment of black
-- while a hero is moved to another camp. The server decides all of it
-- (Server/CampService and Server/CampRaids) and sends CampState; this asks for
-- things with CampAction.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Classes = require(ReplicatedStorage.Shared.Classes)
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local AudioController = require(script.Parent.AudioController)
local UIController = require(script.Parent.UIController)
local UIKit = require(script.Parent.UIKit)

local CampUI = {}

local COL = Theme.UI
local player = Players.LocalPlayer
local DARK_TIME = 1.8 -- of black when moved far: the new place needs a moment to light up
local TUTORIAL = 74   -- the training card's height and a gap, while it is up

local function act(op: string, n: number?)
	Net:Get(Net.Names.CampAction):FireServer(op, n)
end

-- ===== the campfire's menu ==================================================

local win: any
local content: Frame

local function close()
	if win then win:close(true) end
end

local function ready(title: string)
	if not win then
		win = UIKit.window({ parent = player:WaitForChild("PlayerGui"):WaitForChild("RogueUI"), name = "CampOverlay", title = title, w = 560, h = 372, z = 31 })
		content = UIKit.create("Frame", { Name = "Content", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = win.body }) :: Frame
	end
	win.title.Text = title
	UIKit.clear(content)
end

-- a choice: a wide button with a line about it below; why = the reason it is off
local function choice(y: number, name: string, text: string, kind: string, line: string, why: string?, onClick: () -> ()): TextButton
	local b = UIKit.button(content, text, kind, UDim2.new(1, 0, 0, 52), UDim2.fromOffset(0, y), onClick)
	b.Name = name
	if why then UIKit.setButton(b, { on = false }) end
	UIKit.text(content, why or line, "small", {
		TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(0, y + 54), Size = UDim2.new(1, 0, 0, 20),
	})
	return b
end

local function showPanel(d: any)
	ready("Campfire")
	local sleep = choice(0, "Sleep", d.again and "Finish your sleep" or "Sleep", "primary",
		d.danger and "Mends up to 40% of your health. Monsters may find you." or "Mends your health. It is quiet now.", d.noSleep, function()
			act("sleep")
			close()
		end)
	choice(84, "Raid", "Raid a camp", "quiet", "Steal an ember from another hero's fire.", d.noRaid, function()
		act("camps")
		UIKit.clear(content)
		UIKit.empty(content, "Looking for smoke in the dark...")
	end)
	local leave = UIKit.button(content, "Leave", "quiet", UDim2.new(1, 0, 0, UIKit.TOUCH), UDim2.new(0, 0, 1, -UIKit.TOUCH), close)
	leave.Name = "Leave"
	win.first = function() return d.noSleep and leave or sleep end
	win:open()
end

local TAGS: { [string]: { any } } = {
	live = { "Here now", COL.accent }, payback = { "Payback", COL.gold }, friend = { "Friend", COL.good },
	outlaw = { "Outlaw", COL.hp },
}

local function drawCamps(d: any)
	ready("Raid a camp")
	local rows = UIKit.scroll(content, UDim2.new(), UDim2.new(1, 0, 1, -UIKit.TOUCH - 8), UIKit.list(6))
	local first: TextButton? = nil
	for i, c in d.camps do
		local class = (Classes :: any)[c.class]
		local tag = c.tag and TAGS[c.tag]
		local who = c.heroes > 1 and ("Party of %d"):format(c.heroes) or class and class.Name or "Hero"
		local row = UIKit.row(rows, {
			name = "Camp" .. i, order = i, h = 64, title = c.name, rightWidth = 124, right = "",
			sub = ("%s%s  ·  floor %d"):format(tag and tag[1] .. "  ·  " or "", who, c.floor), subColor = tag and tag[2] or nil,
		})
		local b = UIKit.button(row, "Raid", "primary", UDim2.fromOffset(112, UIKit.TOUCH), UDim2.new(1, -120, 0.5, -UIKit.TOUCH / 2), function()
			act("raid", i)
			close()
		end)
		b.Name = "Raid" .. i
		first = first or b
	end
	if #d.camps == 0 then UIKit.empty(rows, d.why or "No camp near your depth can be raided now. Try again later.") end
	local leave = UIKit.button(content, "Leave", "quiet", UDim2.new(1, 0, 0, UIKit.TOUCH), UDim2.new(0, 0, 1, -UIKit.TOUCH), close)
	leave.Name = "Leave"
	win.first = function() return first or leave end
end
local function showCamps(d: any)
	-- closed while the server was still looking: they changed their mind
	if not win or not win.isOpen then return end
	win:redraw(function() drawCamps(d) end)
end

-- ===== the dark: asleep, or on the way to another camp ======================

local dark: Frame
local bed: Frame
local bedLine: TextLabel
local bedFill: Frame
local sleeping: any = nil -- marks the sleep that is on
local moving = 0          -- counts moves, so an older fade can't lift a newer one

local function dim(to: number, time: number)
	TweenService:Create(dark, TweenInfo.new(time, Enum.EasingStyle.Sine), { BackgroundTransparency = to }):Play()
end

local function endSleep()
	if not sleeping then return end
	sleeping = nil
	bed.Visible = false
	dim(1, 0.5)
end

local function startSleep(d: any)
	close()
	local mine = {}
	sleeping = mine
	bedLine.Text = d.danger and "Asleep. Monsters may find you." or "Asleep."
	bedFill.Size = UDim2.fromScale(0, 1)
	bed.Visible = true
	dim(0.3, 1.2)
	local time = math.max(0.5, tonumber(d.time) or 10)
	local from = os.clock()
	task.spawn(function()
		while sleeping == mine do
			local t = os.clock() - from
			bedFill.Size = UDim2.fromScale(math.clamp(t / time, 0, 1), 1)
			local char = player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			-- (a moment's grace: the stick may still be held from walking here)
			if t > 0.6 and hum and hum.MoveDirection.Magnitude > 0.2 then
				act("wake")
				task.wait(0.3)
			end
			-- the word that it is over got lost
			if t > time + 4 then endSleep() end
			task.wait(0.1)
		end
	end)
end

-- the server holds us still until we say there is ground under us
local function moved(d: any)
	moving += 1
	local mine = moving
	close()
	endSleep()
	if d.far then
		-- (the tween stops a fade that is still running)
		TweenService:Create(dark, TweenInfo.new(0), { BackgroundTransparency = 0 }):Play()
		dark.BackgroundTransparency = 0
	end
	task.spawn(function()
		local from = os.clock()
		local params = RaycastParams.new()
		for _ = 1, 60 do
			local char = player.Character
			local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				params.FilterDescendantsInstances = { char :: Instance }
				if workspace:Raycast(root.Position, Vector3.new(0, -16, 0), params) then break end
			end
			task.wait(0.1)
		end
		if moving ~= mine then return end
		Net:Get(Net.Names.FloorReady):FireServer()
		if not d.far then return end
		task.wait(math.max(0, DARK_TIME - (os.clock() - from)))
		if moving == mine then dim(1, 0.6) end
	end)
end

-- ===== the panel during a raid ==============================================

local panel: any
local title: TextLabel
local clock: TextLabel
local line: TextLabel
local fill: Frame
local track: Frame
local defend: TextButton
local shown: string? = nil

local function sentence(d: any): string
	if d.id == "monsters" then return d.foes == 1 and "1 foe left" or ("%d foes left"):format(d.foes or 0) end
	if d.id == "defend" then
		if d.out then return "You are down. You will be up in a moment." end
		if d.taken then return "They have your ember. Stop them!" end
		return (d.frac or 0) > 0 and "They are at your ember!" or "Keep them from your fire."
	end
	if d.out then return "You are down. Your friends fight on." end
	if d.taken then return "Get back to where you came in." end
	if d.blocked then return "A foe is too close to the fire." end
	if (d.frac or 0) > 0 then return "Stay by the fire." end
	return d.id == "saved" and ("Reach the fire, or beat the guards: %d"):format(d.foes or 0) or "Reach their fire."
end

local function place()
	local down = UIKit.topbar()
	local y = UIKit.compact() and down + 2 or 12
	local gui = player:FindFirstChildOfClass("PlayerGui")
	local training = gui and gui:FindFirstChild("Tutorial")
	if training and training:IsA("ScreenGui") and training.Enabled then y += TUTORIAL end
	panel.Position = UDim2.new(0.5, 0, 0, y)
	panel.Size = UDim2.fromOffset(math.min(330, UIKit.canvas().X - 540), track.Visible and 66 or 54)
end

local marker: Frame
local markerWords: TextLabel
local markAt: Vector3? = nil

local function hide()
	shown = nil
	markAt = nil
	panel.Visible = false
	defend.Visible = false
end

local function show(d: any)
	local color = d.id == "defend" and COL.bad or d.id == "monsters" and COL.bad or COL.accent
	title.Text = d.id == "monsters" and "Monsters at the camp" or d.id == "defend" and ("Raided by %s"):format(d.name or "a hero")
		or ("%s's camp"):format(d.name or "A hero")
	title.TextColor3 = color
	line.Text = sentence(d)
	clock.Text = ("%d:%02d"):format((d.left or 0) // 60, (d.left or 0) % 60)
	clock.TextColor3 = (d.left or 0) <= 10 and COL.bad or COL.text
	track.Visible = d.id ~= "monsters"
	fill.Size = UDim2.fromScale(d.taken and 1 or math.clamp(d.frac or 0, 0, 1), 1)
	fill.BackgroundColor3 = color
	defend.Visible = d.id == "defend" and d.far == true and not d.out
	markAt = d.at
	markerWords.Text = d.id == "defend" and "Your fire" or d.taken and "Way back" or "Ember"
	if shown ~= d.id then
		shown = d.id
		place()
		panel.Visible = true
	end
end

-- The marker sits on the spot, or at the edge of the screen toward it.
local function drawMarker()
	local at, camera = markAt, workspace.CurrentCamera
	if not at or not camera then
		marker.Visible = false
		return
	end
	local view = camera.ViewportSize
	local p = camera:WorldToViewportPoint(at + Vector3.new(0, 6, 0))
	local mid = view / 2
	local off = Vector2.new(p.X, p.Y) - mid
	if p.Z < 0 then off = -off end -- behind us: the picture is turned round
	local reach = mid - Vector2.new(70, 90)
	local over = math.max(math.abs(off.X) / reach.X, math.abs(off.Y) / reach.Y)
	if over > 1 or p.Z < 0 then off = off / math.max(over, 0.001) end
	-- the thumbs' buttons fill a phone's lower corners
	if UserInputService.TouchEnabled and math.abs(off.X) > mid.X * 0.3 then off = Vector2.new(off.X, math.min(off.Y, 0)) end
	marker.Position = UDim2.fromOffset(mid.X + off.X, mid.Y + off.Y)
	marker.Visible = true
end

-- ===== set up ===============================================================

local function screen(name: string, order: number): ScreenGui
	return UIKit.create("ScreenGui", {
		Name = name, ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = order, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Parent = player:WaitForChild("PlayerGui"),
	}) :: ScreenGui
end

local HANDLERS: { [string]: (any) -> () } = {
	panel = showPanel,
	camps = showCamps,
	sleep = startSleep,
	awake = function(d)
		endSleep()
		if d.why == "rested" then AudioController:Play("Chime") end
	end,
	event = show,
	over = function(d)
		if (d.id == "monsters") == (shown == "monsters") then hide() end
	end,
	moved = moved,
	-- (there is no horn among the game's sounds: a slowed roar over a slam)
	horn = function()
		AudioController:Play("Roar", nil, 1, 0.55)
		AudioController:Play("Slam", nil, 0.6)
	end,
}

function CampUI:Init()
	local under = screen("CampDark", -5) -- under the HUD, over the world
	dark = UIKit.create("Frame", {
		Name = "Dark", BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), Parent = under,
	}) :: Frame
	-- in pixels, as the camera answers in them: this one is not scaled
	marker = UIKit.create("Frame", {
		Name = "Marker", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(92, 26), BackgroundColor3 = COL.bg,
		BackgroundTransparency = 0.25, BorderSizePixel = 0, Visible = false, Parent = under,
	}, { UIKit.corner(8), UIKit.create("UIStroke", { Color = COL.accent, Thickness = 1.5 }) }) :: Frame
	markerWords = UIKit.text(marker, "", "strong", { TextXAlignment = Enum.TextXAlignment.Center, TextSize = 14, Size = UDim2.fromScale(1, 1) })
	RunService.RenderStepped:Connect(drawMarker)

	local hud = UIController:HudFrame()
	panel = UIKit.slab({ Name = "CampPanel", AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(330, 66), Visible = false })
	title = UIKit.text(panel, "", "head", { Position = UDim2.fromOffset(14, 6), Size = UDim2.new(1, -76, 0, 22) })
	clock = UIKit.text(panel, "", "head", {
		Font = Theme.Fonts.Bold, TextSize = 20, TextXAlignment = Enum.TextXAlignment.Right,
		Position = UDim2.new(1, -64, 0, 6), Size = UDim2.fromOffset(50, 22),
	})
	line = UIKit.text(panel, "", "body", { Position = UDim2.fromOffset(14, 28), Size = UDim2.new(1, -28, 0, 20) })
	fill = UIKit.bar(panel, UDim2.fromOffset(14, 52), UDim2.new(1, -28, 0, 6), COL.accent, 0)
	track = fill.Parent :: Frame
	defend = UIKit.button(panel, "Defend", "primary", UDim2.fromOffset(170, 52), UDim2.new(0.5, -85, 1, 6), function() act("defend") end)
	defend.Name = "Defend"
	defend.Visible = false
	panel.Parent = hud -- so it hides with the rest of the HUD
	UIKit.onResize("camp", place)

	bed = UIKit.create("Frame", {
		Name = "CampBed", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -86),
		Size = UDim2.fromOffset(260, 96), Visible = false, Parent = hud,
	}) :: Frame
	bedLine = UIKit.text(bed, "", "body", { TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(1, 0, 0, 22) })
	bedFill = UIKit.bar(bed, UDim2.fromOffset(30, 28), UDim2.new(1, -60, 0, 8), COL.good, 0)
	local up = UIKit.button(bed, "Get up", "quiet", UDim2.new(1, -80, 0, UIKit.TOUCH), UDim2.fromOffset(40, 46), function() act("wake") end)
	up.Name = "GetUp"

	Net:Get(Net.Names.CampState).OnClientEvent:Connect(function(d)
		local handler = type(d) == "table" and HANDLERS[d.kind]
		if not handler then return end
		local ok, err = pcall(handler, d)
		if not ok then warn("[CampUI] " .. tostring(err)) end
	end)
	-- the server says when things are over; these are for a word that got lost
	for _, name in { Net.Names.FloorChanged, Net.Names.RunEnded, Net.Names.OpenHub, Net.Names.SanctuaryInfo } do
		Net:Get(name).OnClientEvent:Connect(function()
			moving += 1
			close()
			endSleep()
			hide()
			dim(1, 0.3)
		end)
	end
end

return CampUI
