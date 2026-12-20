--!strict
-- Tutorial
-- A hero's first descent comes with a coach: one short instruction at a time
-- at the top of the screen, each finished by doing it (walk, strike, block,
-- roll, use the skill, clear a room, take the stairs down). The words follow
-- the player's device, so a phone player reads "tap Strike", not "LMB".
-- Finishing (or skipping) tells the server, which keeps it on the profile.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(ReplicatedStorage.Shared.Util)

local player = Players.LocalPlayer
local Tutorial = {}
local ctx

local INK = Color3.fromRGB(240, 228, 205)
local DIM = Color3.fromRGB(170, 160, 150)
local GOLD = Color3.fromRGB(230, 184, 92)
local PANEL = Color3.fromRGB(22, 18, 28)

local function device(): Enum.PreferredInput
	return ctx.preferredInput and ctx.preferredInput() or Enum.PreferredInput.KeyboardAndMouse
end

local function n()
	return ctx.controlNames and ctx.controlNames() or {}
end

local function press(verb: string): string
	local d = device()
	local key = n()[verb] or verb
	if d == Enum.PreferredInput.Touch then return "tap <b>" .. key .. "</b>" end
	return "press <b>" .. key .. "</b>"
end

local function hold(verb: string): string
	local key = n()[verb] or verb
	return "hold <b>" .. key .. "</b>"
end

-- each step: words (rebuilt on device change) and a check run every frame
type Step = { text: () -> string, done: (any) -> boolean }

local counts = { Attack = 0, Block = 0, Dodge = 0, Ability = 0 }
local moved = 0
local lastPos: Vector3? = nil
local sawFoes = false
local startFloor = 1

local STEPS: { Step } = {
	{
		text = function()
			local d = device()
			if d == Enum.PreferredInput.Touch then return "Drag the <b>thumbstick</b> to walk." end
			if d == Enum.PreferredInput.Gamepad then return "Walk with the <b>left stick</b>." end
			return "Walk with <b>W A S D</b>."
		end,
		done = function() return moved >= 14 end,
	},
	{
		text = function() return "Strike: " .. press("Attack") .. ". " .. (device() == Enum.PreferredInput.Touch and "Hold it" or "Hold it down") .. " to keep swinging." end,
		done = function() return counts.Attack >= 3 end,
	},
	{
		text = function() return "Raise your shield: " .. hold("Block") .. ". It stops blows from the front." end,
		done = function() return counts.Block >= 1 end,
	},
	{
		text = function() return "Roll through danger: " .. press("Dodge") .. ". You can't be hit mid-roll." end,
		done = function() return counts.Dodge >= 1 end,
	},
	{
		text = function() return "Unleash your class skill: " .. press("Ability") .. ". It has a cooldown." end,
		done = function() return counts.Ability >= 1 end,
	},
	{
		text = function() return "Walk into a room and defeat every foe. The doors open once it's clear." end,
		done = function()
			local left = ctx.enemiesRemaining or 0
			if left > 0 then sawFoes = true end
			return (sawFoes and left == 0) or (ctx.floor or 1) > startFloor
		end,
	},
	{
		text = function() return "Find the <b>exit</b> (gold on the map) and descend. Every floor goes deeper." end,
		done = function() return (ctx.floor or 1) > startFloor end,
	},
}

local gui: ScreenGui
local panel: Frame
local stepLabel: TextLabel
local textLabel: TextLabel
local active = false
local index = 0
local finished = false
local wanted = false -- the profile says this hero hasn't done it yet

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "Tutorial"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.Enabled = false
	gui.Parent = player:WaitForChild("PlayerGui")
	local scale = Instance.new("UIScale")
	scale.Parent = gui
	local function rescale()
		local vp = workspace.CurrentCamera.ViewportSize
		scale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.6, 1.25)
	end
	rescale()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)

	panel = Instance.new("Frame")
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Position = UDim2.new(0.5, 0, 0, 12)
	panel.Size = UDim2.fromOffset(520, 66)
	panel.BackgroundColor3 = PANEL
	panel.BackgroundTransparency = 0.12
	panel.Parent = gui
	local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 10); c.Parent = panel
	local s = Instance.new("UIStroke"); s.Color = GOLD; s.Thickness = 1.5; s.Transparency = 0.25; s.Parent = panel

	stepLabel = Instance.new("TextLabel")
	stepLabel.BackgroundTransparency = 1
	stepLabel.Position = UDim2.fromOffset(16, 8)
	stepLabel.Size = UDim2.new(1, -110, 0, 16)
	stepLabel.Font = Enum.Font.GothamBold
	stepLabel.TextSize = 12
	stepLabel.TextColor3 = GOLD
	stepLabel.TextXAlignment = Enum.TextXAlignment.Left
	stepLabel.Parent = panel

	textLabel = Instance.new("TextLabel")
	textLabel.BackgroundTransparency = 1
	textLabel.Position = UDim2.fromOffset(16, 26)
	textLabel.Size = UDim2.new(1, -32, 0, 32)
	textLabel.Font = Enum.Font.Gotham
	textLabel.TextSize = 17
	textLabel.RichText = true
	textLabel.TextWrapped = true
	textLabel.TextColor3 = INK
	textLabel.TextXAlignment = Enum.TextXAlignment.Left
	textLabel.TextYAlignment = Enum.TextYAlignment.Top
	textLabel.Parent = panel

	local skip = Instance.new("TextButton")
	skip.AnchorPoint = Vector2.new(1, 0)
	skip.Position = UDim2.new(1, -10, 0, 6)
	skip.Size = UDim2.fromOffset(92, 22)
	skip.BackgroundTransparency = 1
	skip.Font = Enum.Font.Gotham
	skip.TextSize = 13
	skip.TextColor3 = DIM
	skip.Text = "Skip training"
	skip.Parent = panel
	skip.Activated:Connect(function() Tutorial:Finish(true) end)
end

local function render()
	if not active then return end
	stepLabel.Text = string.format("TRAINING  %d / %d", index, #STEPS)
	textLabel.Text = STEPS[index].text()
end

local function flash()
	panel.BackgroundColor3 = Color3.fromRGB(60, 48, 24)
	TweenService:Create(panel, TweenInfo.new(0.5), { BackgroundColor3 = PANEL }):Play()
end

local function begin()
	active = true
	index = 1
	counts = { Attack = 0, Block = 0, Dodge = 0, Ability = 0 }
	moved = 0
	lastPos = nil
	sawFoes = false
	startFloor = ctx.floor or 1
	gui.Enabled = true
	render()
end

function Tutorial:Finish(skipped: boolean?)
	if finished then return end
	finished = true
	active = false
	gui.Enabled = false
	Net:Get(Net.Names.MarkTutorialDone):FireServer()
	if not skipped and ctx.toast then
		ctx.toast("Training complete. The deep is yours.")
	end
end

-- the profile said whether this hero still needs training
function Tutorial:SetProfile(profile)
	wanted = profile.tutorialDone ~= true
	if not wanted and active then
		active = false
		gui.Enabled = false
	end
end

-- the first level-up gets a word on boons too
local explainedBoons = false
function Tutorial:OnUpgradeChoices()
	if not wanted or finished or explainedBoons then return end
	explainedBoons = true
	if ctx.toast then
		ctx.toast("Level up! Pick a boon. Collect all four boons of a colour to complete its set.")
	end
end

function Tutorial:Init(c)
	ctx = c
	build()
	local prevOnAction = ctx.onAction
	ctx.onAction = function(name: string)
		if prevOnAction then prevOnAction(name) end
		if counts[name] then counts[name] += 1 end
	end
	local prevDevice = ctx.onDeviceChanged
	ctx.onDeviceChanged = function()
		if prevDevice then prevDevice() end
		render()
	end
	RunService.Heartbeat:Connect(function()
		if finished or not wanted then return end
		local inRun = ctx.state.inRun == true
		if not active then
			if inRun then begin() end
			return
		end
		-- leaving the run (death, return to the hub) pauses training: the next
		-- descent picks it up from the top
		if not inRun then
			active = false
			gui.Enabled = false
			return
		end
		local char = player.Character
		local root = char and Util.getRoot(char)
		if root then
			local p = root.Position
			if lastPos then
				local d = Vector3.new(p.X - lastPos.X, 0, p.Z - lastPos.Z).Magnitude
				if d < 8 then moved += d end -- ignore teleports between floors
			end
			lastPos = p
		end
		if STEPS[index].done(nil) then
			if index >= #STEPS then
				Tutorial:Finish(false)
			else
				index += 1
				flash()
				render()
			end
		end
	end)
end

return Tutorial
