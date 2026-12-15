--!strict
-- CombatFeedback
-- Floating damage numbers, hit flashes, dodge popups, and crit screen-shake-lite.
-- Driven entirely by the CombatFeedback remote from the server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Util = require(ReplicatedStorage.Shared.Util)

local player = Players.LocalPlayer
local CombatFeedback = {}
local ctx

local function floatingNumber(worldPos: Vector3, text: string, color: Color3, big: boolean)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.Transparency = 1
	part.Size = Vector3.new(0.1, 0.1, 0.1)
	part.Position = worldPos + Vector3.new(math.random(-15, 15) / 10, 3, math.random(-15, 15) / 10)
	part.Parent = Workspace

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.new(0, big and 120 or 80, 0, big and 50 or 34)
	billboard.AlwaysOnTop = true
	billboard.Parent = part

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 1, 0)
	label.Font = Enum.Font.BuilderSansExtraBold
	label.TextSize = big and 30 or 22
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.3
	label.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	label.Text = text
	label.Parent = billboard

	-- rise and fade
	local rise = TweenService:Create(part, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = part.Position + Vector3.new(0, 4, 0),
	})
	local fade = TweenService:Create(label, TweenInfo.new(0.8), {
		TextTransparency = 1, TextStrokeTransparency = 1,
	})
	rise:Play()
	fade:Play()
	task.delay(0.85, function() part:Destroy() end)
end

local function flashScreen(color: Color3, transparency: number)
	if not ctx.flashFrame then return end
	ctx.flashFrame.BackgroundColor3 = color
	ctx.flashFrame.BackgroundTransparency = transparency
	TweenService:Create(ctx.flashFrame, TweenInfo.new(0.35), { BackgroundTransparency = 1 }):Play()
end

function CombatFeedback:Handle(d)
	if d.kind == "damage" then
		local color = d.crit and Color3.fromRGB(255, 196, 92) or Color3.fromRGB(250, 242, 228)
		floatingNumber(d.position, Util.abbreviate(d.amount), color, d.crit == true)
	elseif d.kind == "hurt" then
		flashScreen(Color3.fromRGB(180, 30, 30), 0.55)
	elseif d.kind == "dodge" then
		if d.position then
			floatingNumber(d.position, "DODGE", Color3.fromRGB(150, 220, 255), false)
		end
	elseif d.kind == "critflash" then
		flashScreen(Color3.fromRGB(255, 220, 90), 0.75)
	elseif d.kind == "block" then
		if d.position then
			floatingNumber(d.position, "BLOCK", Color3.fromRGB(150, 210, 255), false)
		end
		flashScreen(Color3.fromRGB(120, 180, 255), 0.8)
	elseif d.kind == "pickup" then
		if d.position then
			if d.orbKind == "gold" then
				floatingNumber(d.position, "+" .. Util.abbreviate(d.amount), Color3.fromRGB(255, 205, 90), false)
			else
				floatingNumber(d.position, "+" .. tostring(d.amount) .. "% HP", Color3.fromRGB(90, 230, 130), false)
			end
		end
	end
end

function CombatFeedback:Init(c)
	ctx = c
	-- a thin full-screen frame used for hit flashes
	local gui = player:WaitForChild("PlayerGui"):FindFirstChild("RogueUI")
	if gui then
		local flash = Instance.new("Frame")
		flash.Name = "HitFlash"
		flash.BackgroundColor3 = Color3.fromRGB(180, 30, 30)
		flash.BackgroundTransparency = 1
		flash.Size = UDim2.new(1, 0, 1, 0)
		flash.BorderSizePixel = 0
		flash.ZIndex = 40
		flash.Active = false
		flash.Parent = gui
		ctx.flashFrame = flash
	end
end

return CombatFeedback
