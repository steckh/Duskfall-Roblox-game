--!strict
-- Tutorial
-- A hero's first descent comes with a coach: one short instruction at a time
-- at the top of the screen, each finished by doing it (walk, strike,
-- roll, use the skill, clear a room, take the stairs down). The words follow
-- the player's device, so a phone player reads "tap Strike", not "LMB".
-- Finishing (or skipping) tells the server, which keeps it on the profile.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(ReplicatedStorage.Shared.Util)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local UIKit = require(script.Parent.UIKit)
local UISkin = require(script.Parent.UISkin)

local player = Players.LocalPlayer
local Tutorial = {}
local ctx

local COL = Theme.UI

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

-- each step: words (rebuilt on device change) and a check run every frame
type Step = { text: () -> string, done: (any) -> boolean }

local counts = { Attack = 0, Dodge = 0, Ability = 0 }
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
		text = function() return "Strike: " .. (device() == Enum.PreferredInput.KeyboardAndMouse and "click the <b>left mouse button</b>" or press("Attack")) .. ". " .. (device() == Enum.PreferredInput.Touch and "Hold it" or "Hold it down") .. " to keep swinging." end,
		done = function() return counts.Attack >= 3 end,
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
		text = function() return "Walk into a room and defeat every foe to open its doors." end,
		done = function()
			local left = ctx.enemiesRemaining or 0
			if left > 0 then sawFoes = true end
			return (sawFoes and left == 0) or (ctx.floor or 1) > startFloor
		end,
	},
	{
		text = function() return "Clear every room to open the <b>way down</b>, then descend." end,
		done = function() return (ctx.floor or 1) > startFloor end,
	},
}

local gui: ScreenGui
local panel: Frame
local stepLabel: TextLabel
local textLabel: TextLabel
local skipButton: TextButton
local active = false
local index = 0
local reached = 1 -- the next descent goes on from this step
local called = false -- the castle's card is up: the way to the first run
local finished = false
local wanted = false -- the profile says this hero hasn't done it yet

local function build()
	gui = UIKit.create("ScreenGui", {
		Name = "Tutorial", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 4, Enabled = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	UIKit.fit(gui)
	panel = UIKit.card(gui, {
		Name = "Step", BackgroundColor3 = COL.panel, BackgroundTransparency = 0.2, AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(500, 68),
	})
	stepLabel = UIKit.text(panel, "", "tag", { TextColor3 = COL.gold, Position = UDim2.fromOffset(14, 6), Size = UDim2.new(1, -90, 0, 18) })
	textLabel = UIKit.text(panel, "", "body", { TextWrapped = true, RichText = true, Position = UDim2.fromOffset(14, 26), Size = UDim2.new(1, -90, 0, 38) })
	local skip = UIKit.button(panel, "Skip", "quiet", UDim2.fromOffset(60, UIKit.TOUCH), UDim2.new(1, -70, 0.5, -UIKit.TOUCH / 2), function() Tutorial:Finish(true) end)
	skip.Name = "Skip"
	skipButton = skip
	-- on a small screen the words shrink to fit the card
	textLabel.TextScaled = true
	local fit = UIKit.create("UITextSizeConstraint", { MaxTextSize = 16, MinTextSize = 9, Parent = textLabel })
	skip.Selectable = false -- a gamepad fights here, it doesn't browse
	-- between the vitals and the map buttons; under Roblox's own on a phone
	UIKit.onResize("tutorial", function()
		local down = UIKit.topbar()
		fit.MaxTextSize = math.floor(16 * UIKit.scale())
		panel.Size = UDim2.fromOffset(math.min(500, UIKit.canvas().X - 540), 68)
		panel.Position = UDim2.new(0.5, 0, 0, UIKit.compact() and down + 2 or 12)
	end)
	gui.Parent = player:WaitForChild("PlayerGui")
end

local function render()
	if not active then return end
	stepLabel.Text = string.format("Training  %d / %d", index, #STEPS)
	textLabel.Text = STEPS[index].text()
end

local function flash()
	panel.ImageColor3 = COL.gold
	TweenService:Create(panel, TweenInfo.new(0.5), { ImageColor3 = Color3.new(1, 1, 1) }):Play()
end

local function begin()
	active = true
	index = reached
	called = false
	skipButton.Visible = true
	counts = { Attack = 0, Dodge = 0, Ability = 0 }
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

-- before the first run nothing in the castle says where it starts: this does
local function callDown()
	local p = ctx.profile
	local show = p ~= nil and (p.totalRuns or 0) < 1
		and not (UISkin.MenuOpen() or UIKit.anyOpen() or (ctx.intro ~= nil and ctx.intro:IsPlaying()))
	if show and not called then
		stepLabel.Text = "Your first descent"
		textLabel.Text = "Walk down the <b>great stair</b> in the middle of the castle."
	end
	if show ~= called then
		called = show
		skipButton.Visible = not show
		gui.Enabled = show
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
function Tutorial:BoonWord(): string?
	if not wanted or finished or explainedBoons then return nil end
	explainedBoons = true
	return (("You get one every %d levels. %d of the same colour complete a set."):format(GameConfig.LevelsPerBoon, Upgrades.SET_SIZE))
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
		local inRun = ctx.state.inRun == true and not ctx.state.yard -- (the practice yard has no stair to find)
		if not active then
			if inRun then begin() elseif not ctx.state.yard then callDown() end
			return
		end
		-- leaving the run (death, return to the hub) pauses training: the next
		-- descent picks it up from the same step
		if not inRun then
			active = false
			gui.Enabled = false
			return
		end
		gui.Enabled = not UIKit.anyOpen() -- a boon or a menu has the screen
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
				reached = index
				flash()
				render()
			end
		end
	end)
end

return Tutorial
