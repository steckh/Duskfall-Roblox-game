--!strict
-- CombatFeedback
-- Floating damage numbers, hit flashes, dodge popups, and crit screen-shake-lite.
-- Driven entirely by the CombatFeedback remote from the server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Util = require(ReplicatedStorage.Shared.Util)
local Perf = require(script.Parent.PerfController)

local player = Players.LocalPlayer
local CombatFeedback = {}
local ctx

-- numbers are reused: a crowded fight shows dozens a second
type Floater = { part: Part, gui: BillboardGui, label: TextLabel }
local spare: { Floater } = {}
local MAX_SPARE = 40
local showing = 0
local MAX_LOW = 24 -- on low devices, plain hits past this many on screen show no number

local function newFloater(): Floater
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.new(0.1, 0.1, 0.1)

	local billboard = Instance.new("BillboardGui")
	billboard.AlwaysOnTop = true
	billboard.Parent = part

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 1, 0)
	label.Font = Enum.Font.BuilderSansExtraBold
	label.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	label.Parent = billboard
	return { part = part, gui = billboard, label = label }
end

local function crowded(): boolean
	return showing >= MAX_LOW and Perf.low()
end

local function floatingNumber(worldPos: Vector3, text: string, color: Color3, big: boolean)
	if player:GetAttribute("OptNumbers") == false then return end
	local f = table.remove(spare)
	if not f or not f.part.Parent then f = newFloater() end
	local item = f :: Floater
	local part, billboard, label = item.part, item.gui, item.label
	part.Position = worldPos + Vector3.new(math.random(-15, 15) / 10, 3, math.random(-15, 15) / 10)
	billboard.Size = UDim2.new(0, big and 120 or 80, 0, big and 50 or 34)
	label.TextSize = big and 30 or 22
	label.TextColor3 = color
	label.TextTransparency = 0
	label.TextStrokeTransparency = 0.3
	label.Text = text
	billboard.Enabled = true
	if not part.Parent then part.Parent = Workspace end
	showing += 1

	-- rise and fade
	local rise = TweenService:Create(part, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = part.Position + Vector3.new(0, 4, 0),
	})
	local fade = TweenService:Create(label, TweenInfo.new(0.8), {
		TextTransparency = 1, TextStrokeTransparency = 1,
	})
	rise:Play()
	fade:Play()
	task.delay(0.85, function()
		showing -= 1
		rise:Cancel()
		fade:Cancel()
		if #spare >= MAX_SPARE then part:Destroy() return end
		billboard.Enabled = false
		table.insert(spare, item)
	end)
end

-- weapon-effect ticks, by effect
local DOT = { bleed = Color3.fromRGB(235, 70, 80), burn = Color3.fromRGB(255, 150, 60), chain = Color3.fromRGB(150, 210, 255),
	poison = Color3.fromRGB(160, 225, 80), aura = Color3.fromRGB(230, 220, 255) }

-- camera kick: a tiny decaying offset applied after the camera updates
local kick = Vector3.zero
local function cameraKick(strength: number)
	if game:GetService("Players").LocalPlayer:GetAttribute("OptShake") == false then return end
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local r = cam.CFrame.RightVector * (math.random() * 2 - 1) + cam.CFrame.UpVector * (math.random() * 2 - 1)
	kick = r.Unit * strength
end

-- Never more than two a second, however fast the blows land: a strobing screen
-- hides the fight and is unsafe for some eyes.
local FLASH_GAP = 0.5
local nextFlash = 0
local function flashScreen(color: Color3, transparency: number)
	if not ctx.flashFrame or os.clock() < nextFlash then return end
	nextFlash = os.clock() + FLASH_GAP
	ctx.flashFrame.BackgroundColor3 = color
	ctx.flashFrame.BackgroundTransparency = transparency
	TweenService:Create(ctx.flashFrame, TweenInfo.new(0.35), { BackgroundTransparency = 1 }):Play()
end

function CombatFeedback:Handle(d)
	if d.kind == "damage" and d.dot then
		-- weapon-effect ticks: small, in the effect's colour, no hitstop
		if d.position and not crowded() then
			floatingNumber(d.position + Vector3.new(math.random() * 2 - 1, -0.6, 0), Util.abbreviate(d.amount), DOT[d.dot] or Color3.fromRGB(200, 200, 200), false)
		end
	elseif d.kind == "damage" and d.blocked then
		-- a shield, ice or the ground took it: say so, with whatever got through
		if d.position then
			local text = d.amount >= 1 and d.blocked .. " " .. Util.abbreviate(d.amount) or d.blocked
			floatingNumber(d.position, text, Color3.fromRGB(170, 190, 215), false)
		end
	elseif d.kind == "damage" then
		local color = d.crit and Color3.fromRGB(255, 196, 92) or Color3.fromRGB(250, 242, 228)
		if d.crit or not crowded() then
			floatingNumber(d.position, Util.abbreviate(d.amount), color, d.crit == true)
		end
		-- hitstop and a small kick sell the impact (Hollow Knight, Hades)
		if ctx.hitstop then ctx.hitstop(d.crit and 0.085 or 0.045) end
		cameraKick(d.crit and 0.35 or 0.12)
	elseif d.kind == "evade" then
		if d.position then
			floatingNumber(d.position, "EVADE", Color3.fromRGB(170, 230, 255), false)
		end
	elseif d.kind == "hurt" then
		flashScreen(Color3.fromRGB(180, 30, 30), 0.86) -- a tint: the edges (VitalsFX) say the rest
		cameraKick(0.45)
	elseif d.kind == "dodge" then
		if d.position then
			floatingNumber(d.position, "DODGE", Color3.fromRGB(150, 220, 255), false)
		end
	elseif d.kind == "ward" then
		if d.position then
			floatingNumber(d.position, d.text or "WARDED", Color3.fromRGB(190, 220, 255), false)
		end
	elseif d.kind == "critflash" then
		flashScreen(Color3.fromRGB(255, 220, 90), 0.92)
	elseif d.kind == "pickup" then
		if d.position then
			-- a little ring of light where it was collected
			local col = d.orbKind == "gold" and Color3.fromRGB(255, 210, 90) or Color3.fromRGB(110, 240, 150)
			local ring = Instance.new("Part")
			ring.Anchored = true; ring.CanCollide = false; ring.CanQuery = false; ring.CanTouch = false
			ring.Shape = Enum.PartType.Cylinder; ring.Material = Enum.Material.Neon; ring.Color = col
			ring.Size = Vector3.new(0.1, 1, 1); ring.CastShadow = false
			ring.CFrame = CFrame.new(d.position) * CFrame.Angles(0, 0, math.rad(90))
			ring.Transparency = 0.2
			ring.Parent = Workspace
			TweenService:Create(ring, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Size = Vector3.new(0.1, 4, 4), Transparency = 1 }):Play()
			game:GetService("Debris"):AddItem(ring, 0.4)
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
	game:GetService("RunService"):BindToRenderStep("DuskfallCameraKick", Enum.RenderPriority.Camera.Value + 1, function(dt)
		if kick.Magnitude < 0.005 then return end
		local cam = Workspace.CurrentCamera
		cam.CFrame += kick
		kick *= math.exp(-dt * 28)
	end)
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
