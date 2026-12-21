--!strict
-- LoadingScreen (ReplicatedFirst)
-- Replaces Roblox's default loading screen with Duskfall's own: the title over
-- a dusk gradient, a turning rune and a tip, held until the game has loaded
-- and the castle has streamed in (or 15 seconds have passed), then faded out.

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local TIPS = {
	"Roll through an attack: you can't be hit mid-roll.",
	"Collect four boons of one colour to complete its set.",
	"Every tenth floor has a camp. Rest there, or save the run for later.",
	"Elites carry an affix. Read the name before you close in.",
	"Echoes stay with you after a run. Spend them in the castle.",
	"Watch for the orange outline: that foe is about to strike.",
	"Heart crystals are rare. Pick them up when you need them.",
}

local gui = Instance.new("ScreenGui")
gui.Name = "DuskfallLoading"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 100

local bg = Instance.new("Frame")
bg.Size = UDim2.fromScale(1, 1)
bg.BackgroundColor3 = Color3.fromRGB(14, 10, 20)
bg.BorderSizePixel = 0
bg.Parent = gui
local grad = Instance.new("UIGradient")
grad.Rotation = 90
grad.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(40, 22, 48)),
	ColorSequenceKeypoint.new(0.6, Color3.fromRGB(18, 12, 26)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(8, 6, 12)),
})
grad.Parent = bg

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.AnchorPoint = Vector2.new(0.5, 0.5)
title.Position = UDim2.fromScale(0.5, 0.4)
title.Size = UDim2.new(0.8, 0, 0.14, 0)
title.Font = Enum.Font.Fondamento
title.TextScaled = true
title.Text = "DUSKFALL"
title.TextColor3 = Color3.fromRGB(255, 205, 130)
title.TextStrokeTransparency = 0.6
title.Parent = bg

local rune = Instance.new("TextLabel")
rune.BackgroundTransparency = 1
rune.AnchorPoint = Vector2.new(0.5, 0.5)
rune.Position = UDim2.fromScale(0.5, 0.58)
rune.Size = UDim2.fromOffset(48, 48)
rune.Font = Enum.Font.GothamBold
rune.TextScaled = true
rune.Text = "✦"
rune.TextColor3 = Color3.fromRGB(190, 150, 255)
rune.Parent = bg

local tip = Instance.new("TextLabel")
tip.BackgroundTransparency = 1
tip.AnchorPoint = Vector2.new(0.5, 1)
tip.Position = UDim2.new(0.5, 0, 1, -40)
tip.Size = UDim2.new(0.8, 0, 0, 28)
tip.Font = Enum.Font.Gotham
tip.TextSize = 18
tip.TextWrapped = true
tip.TextColor3 = Color3.fromRGB(170, 160, 185)
tip.Text = TIPS[math.random(1, #TIPS)]
tip.Parent = bg

gui.Parent = player:WaitForChild("PlayerGui")
ReplicatedFirst:RemoveDefaultLoadingScreen()

local spin = RunService.RenderStepped:Connect(function(dt)
	rune.Rotation = (rune.Rotation + dt * 120) % 360
end)

local t0 = os.clock()
if not game:IsLoaded() then game.Loaded:Wait() end
while not workspace:FindFirstChild("Hub") and os.clock() - t0 < 15 do task.wait(0.2) end
-- a moment for the castle around the spawn to stream in
task.wait(math.max(0, 1.2 - (os.clock() - t0)))

local fade = TweenInfo.new(0.6)
for _, o in { title, rune, tip } do
	TweenService:Create(o, fade, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
end
TweenService:Create(bg, fade, { BackgroundTransparency = 1 }):Play()
task.wait(0.65)
spin:Disconnect()
gui:Destroy()
