--!strict
-- VitalsFX
-- How the screen tells you you're hurt:
--  * a red edge that flashes whenever you lose health,
--  * a slow red pulse around the screen below 30% health (faster near death),
--  * on death the world drains of colour and the camera eases in.
-- Purely cosmetic and local to this player.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")

local VitalsFX = {}

local player = Players.LocalPlayer
local LOW = 0.3
local RED = Color3.fromRGB(190, 20, 30)

local edges: { Frame } = {}
local flashUntil, flashStart = 0, 0
local lowAmount = 0 -- 0..1, how far below LOW health is
local grade: ColorCorrectionEffect
local zoomed = false -- the death push-in is ours to undo

-- four edge strips that fade from red at the border to clear inward
local function buildEdges(gui: ScreenGui)
	local specs = {
		{ size = UDim2.new(1, 0, 0.22, 0), pos = UDim2.new(0, 0, 0, 0), rot = 90 },
		{ size = UDim2.new(1, 0, 0.22, 0), pos = UDim2.new(0, 0, 0.78, 0), rot = -90 },
		{ size = UDim2.new(0.16, 0, 1, 0), pos = UDim2.new(0, 0, 0, 0), rot = 0 },
		{ size = UDim2.new(0.16, 0, 1, 0), pos = UDim2.new(0.84, 0, 0, 0), rot = 180 },
	}
	for _, s in specs do
		local f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.BackgroundColor3 = RED
		f.BackgroundTransparency = 1
		f.Size = s.size
		f.Position = s.pos
		local g = Instance.new("UIGradient")
		g.Rotation = s.rot
		g.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.6, 0.75),
			NumberSequenceKeypoint.new(1, 1),
		})
		g.Parent = f
		f.Parent = gui
		table.insert(edges, f)
	end
end

local function watchCharacter(char: Model)
	local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
	if not hum then return end
	-- a fresh life: colour and camera come back
	grade.Enabled = false -- a full-screen pass: only paid for while dead
	grade.Saturation = 0
	grade.Brightness = 0
	grade.TintColor = Color3.new(1, 1, 1)
	local cam = workspace.CurrentCamera
	if cam and zoomed then cam.FieldOfView = 70 end
	zoomed = false
	local last = hum.Health
	hum.HealthChanged:Connect(function(h)
		-- (at most two a second, so a swarm can't make the screen strobe)
		if h < last - 0.5 and h > 0 and os.clock() - flashStart > 0.5 then
			flashStart = os.clock()
			flashUntil = flashStart + 0.3
		end
		last = h
	end)
	hum.Died:Connect(function()
		grade.Enabled = true
		TweenService:Create(grade, TweenInfo.new(1.4, Enum.EasingStyle.Sine), {
			Saturation = -0.9, Brightness = -0.08, TintColor = Color3.fromRGB(255, 225, 225),
		}):Play()
		local c = workspace.CurrentCamera
		if c then
			zoomed = true
			TweenService:Create(c, TweenInfo.new(1.6, Enum.EasingStyle.Sine), { FieldOfView = 58 }):Play()
		end
	end)
end

local shownAlpha = 0 -- what the edges show now (they're built clear)
local function step()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local frac = (hum and hum.MaxHealth > 0 and hum.Health > 0) and hum.Health / hum.MaxHealth or 1
	local target = frac < LOW and (1 - frac / LOW) or 0
	lowAmount += (target - lowAmount) * 0.1
	local now = os.clock()
	-- the pulse quickens as health runs out
	local beat = 0
	if lowAmount > 0.01 then
		local rate = 3 + 5 * lowAmount
		beat = (0.5 + 0.5 * math.sin(now * rate)) * (0.25 + 0.45 * lowAmount)
	end
	local hit = 0
	if now < flashUntil then hit = 0.7 * (1 - (now - flashStart) / (flashUntil - flashStart)) end
	local alpha = math.clamp(math.max(beat, hit), 0, 0.85)
	if alpha == shownAlpha then return end -- healthy: nothing to draw
	shownAlpha = alpha
	for _, f in edges do f.BackgroundTransparency = 1 - alpha end
end

function VitalsFX:Init()
	local gui = Instance.new("ScreenGui")
	gui.Name = "VitalsFX"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -1 -- under every menu
	gui.Parent = player:WaitForChild("PlayerGui")
	buildEdges(gui)
	grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "VitalsGrade"
	grade.Enabled = false
	grade.Parent = Lighting
	if player.Character then task.spawn(watchCharacter, player.Character) end
	player.CharacterAdded:Connect(watchCharacter)
	RunService.RenderStepped:Connect(step)
end

return VitalsFX
