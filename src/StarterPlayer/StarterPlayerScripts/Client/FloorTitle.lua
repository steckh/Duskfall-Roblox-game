--!strict
-- FloorTitle
-- The floor's number and name over black, fading into the room. It also hides
-- the moment after a long jump (castle to dungeon) in which Roblox has not lit
-- the new place yet and everything is drawn black.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Theme = require(ReplicatedStorage.Shared.Theme)
local UIKit = require(script.Parent.UIKit)

local FloorTitle = {}

local FAR = 500          -- studs: more than this and the light starts from nothing
local HOLD_FAR = 2.6     -- seconds of black after such a jump
local HOLD_NEAR = 0.9
local FADE = 0.7
local SOON_MAX = 12      -- no floor came: don't leave the player in the dark

local gui: ScreenGui
local black: Frame
local number: TextLabel
local name: TextLabel
local turn = 0
local lastAt: Vector3? = nil

local function heroAt(): Vector3?
	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root and root.Position
end

function FloorTitle:Init()
	gui = Instance.new("ScreenGui")
	gui.Name = "FloorTitle"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -10 -- under the HUD and every window
	gui.Enabled = false
	black = Instance.new("Frame")
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BorderSizePixel = 0
	black.Size = UDim2.fromScale(1, 1)
	black.Parent = gui
	number = UIKit.text(black, "", "title", { TextSize = 54, TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, 0, 0, 64) })
	name = UIKit.text(black, "", "small", { TextSize = 20, TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.new(0, 0, 0.5, 6), Size = UDim2.new(1, 0, 0, 28) })
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	-- where the hero stands, looked at now and then: by the time the server
	-- names the new floor, the hero may be on it already
	task.spawn(function()
		while true do
			if not gui.Enabled then lastAt = heroAt() end
			task.wait(0.5)
		end
	end)
end

local function cover(floor: number, dark: boolean?): number
	turn += 1
	number.Text = ("Floor %d"):format(floor)
	name.Text = dark and "Dark floor  ·  " .. Theme.biomeFor(floor).Name or Theme.biomeFor(floor).Name
	name.TextColor3 = dark and Theme.UI.echo or Theme.UI.dim
	black.BackgroundTransparency = 0
	number.TextTransparency = 0
	name.TextTransparency = 0
	gui.Enabled = true
	return turn
end

-- the way down was taken, and the floor is being built: Show follows
function FloorTitle:Soon(floor: number, dark: boolean?)
	local mine = cover(floor, dark)
	task.delay(SOON_MAX, function()
		if turn == mine then FloorTitle:Hide() end
	end)
end

function FloorTitle:Show(floor: number, dark: boolean?)
	local mine = cover(floor, dark)
	local from = lastAt
	task.spawn(function()
		task.wait(HOLD_NEAR)
		if turn ~= mine then return end
		local at = heroAt()
		if not from or not at or (at - from).Magnitude > FAR then task.wait(HOLD_FAR - HOLD_NEAR) end
		if turn ~= mine then return end
		local info = TweenInfo.new(FADE, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		TweenService:Create(black, info, { BackgroundTransparency = 1 }):Play()
		-- the words stay a moment longer than the dark
		task.wait(FADE)
		if turn ~= mine then return end
		TweenService:Create(number, info, { TextTransparency = 1 }):Play()
		TweenService:Create(name, info, { TextTransparency = 1 }):Play()
		task.wait(FADE)
		if turn == mine then gui.Enabled = false end
	end)
end

-- the run is over: nothing of it stays on screen
function FloorTitle:Hide()
	turn += 1
	gui.Enabled = false
end

return FloorTitle
