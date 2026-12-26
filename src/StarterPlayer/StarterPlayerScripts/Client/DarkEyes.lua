--!strict
-- DarkEyes (client)
-- Where the floor is dim (Shared/Stairs), every foe's eyes shine, so the dark
-- never hides who is there, and they flare up while it winds up a blow. They are
-- flat pictures that need no light, so they look the same on low graphics, where
-- far lamps and outlines may not be drawn. A foe that hides on purpose (under the
-- ground, as a chest, asleep) shows none.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LightScenes = require(ReplicatedStorage.Shared.LightScenes)
local Net = require(ReplicatedStorage.Shared.Net)
local PerfController = require(script.Parent.PerfController)

local DarkEyes = {}

local SEEN_FROM = 130 -- studs: a whole room
-- near by the hero's own light shows the whole body: only the eyes of a foe about
-- to strike still shine there
local NEAR, FAR = 16, 34
local WARN = Color3.fromRGB(255, 120, 60) -- as a foe's outline while it winds up (EnemyAnimator)
local BOSS_WINDUP = 0.45
local HIDDEN = { "Dead", "Buried", "Hiding", "Fading" }

type Eyes = { gui: BillboardGui, dots: { Frame }, size: UDim2, color: Color3, seq: number, faint: number, warn: boolean?, conn: RBXScriptConnection? }
local eyes: { [Model]: Eyes } = {}
local on = false
local scene: any = nil -- the last light the server asked for

local function read(model: Model, e: Eyes)
	local hidden = model:GetAttribute("Goal") == "asleep"
	for _, name in HIDDEN do hidden = hidden or model:GetAttribute(name) == true end
	e.gui.Enabled = not hidden
	-- one that is hard to see, or a false copy, has faint ones
	local faint = (model:GetAttribute("Veiled") or model:GetAttribute("Copy")) and 0.5 or 0
	e.faint = faint
	local seq = (model:GetAttribute("AttackSeq") :: number?) or 0
	if seq == e.seq then return end
	e.seq = seq
	e.gui.Size = UDim2.fromScale(e.size.X.Scale * 1.6, e.size.Y.Scale * 1.6)
	e.warn = true
	for _, dot in e.dots do dot.BackgroundColor3 = WARN; dot.BackgroundTransparency = e.faint end
	local windup = model:GetAttribute("IsBoss") and BOSS_WINDUP or GameConfig.FoeWindup((model:GetAttribute("Floor") :: number?) or 1)
	task.delay(windup, function()
		if e.seq ~= seq then return end
		e.warn = false
		e.gui.Size = e.size
		for _, dot in e.dots do dot.BackgroundColor3 = e.color end
	end)
end

local function open(model: Model)
	local root = model:WaitForChild("HumanoidRootPart", 5) :: BasePart?
	if not root or not on or eyes[model] or not model:IsDescendantOf(workspace) then return end
	local tint = (model:GetAttribute("Tint") :: Color3?) or root.Color
	local color = tint:Lerp(Color3.new(1, 1, 1), 0.55)
	local wide = math.clamp(math.max(root.Size.X, root.Size.Z) * 0.4, 0.9, 3.5)
	local gui = Instance.new("BillboardGui")
	gui.Name = "DarkEyes"
	gui.Size = UDim2.fromScale(wide, wide * 0.3)
	-- in front of the body, whichever way it is seen from
	gui.StudsOffset = Vector3.new(0, root.Size.Y * 0.28, math.max(root.Size.X, root.Size.Z) * 0.5 + 0.6)
	gui.LightInfluence = 0
	gui.MaxDistance = SEEN_FROM
	local dots = {}
	for i = 0, 1 do
		local dot = Instance.new("Frame")
		dot.BackgroundColor3 = color
		dot.BorderSizePixel = 0
		dot.Position = UDim2.fromScale(i * 0.7, 0)
		dot.Size = UDim2.fromScale(0.3, 1)
		local round = Instance.new("UICorner")
		round.CornerRadius = UDim.new(0.5, 0)
		round.Parent = dot
		dot.Parent = gui
		table.insert(dots, dot)
	end
	gui.Parent = root
	local e: Eyes = { gui = gui, dots = dots, size = gui.Size, color = color, seq = (model:GetAttribute("AttackSeq") :: number?) or 0, faint = 0 }
	eyes[model] = e
	e.conn = model.AttributeChanged:Connect(function() read(model, e) end)
	read(model, e)
end

local function shut(model: Model)
	local e = eyes[model]
	if not e then return end
	eyes[model] = nil
	if e.conn then e.conn:Disconnect() end
	e.gui:Destroy()
end

local function fade()
	while on do
		local cam = workspace.CurrentCamera
		local char = Players.LocalPlayer.Character
		local at = char and char.PrimaryPart and char.PrimaryPart.Position or cam.CFrame.Position
		for m, e in eyes do
			local root = m.PrimaryPart
			if not root then continue end
			local k = e.warn and 1 or math.clamp(((root.Position - at).Magnitude - NEAR) / (FAR - NEAR), 0, 1)
			for _, dot in e.dots do dot.BackgroundTransparency = 1 - (1 - e.faint) * k end
		end
		task.wait(0.1)
	end
end

local function setOn(now: boolean)
	if on == now then return end
	on = now
	if on then
		for _, m in CollectionService:GetTagged("Enemy") do task.spawn(open, m :: Model) end
		task.spawn(fade)
	else
		for m in table.clone(eyes) do shut(m) end
	end
end

function DarkEyes:Init()
	CollectionService:GetInstanceAddedSignal("Enemy"):Connect(function(m)
		if on then open(m :: Model) end
	end)
	CollectionService:GetInstanceRemovedSignal("Enemy"):Connect(function(m) shut(m :: Model) end)
	Net:Get(Net.Names.LightScene).OnClientEvent:Connect(function(d)
		scene = d
		setOn(d.kind == "cave" and d.gloom ~= nil)
	end)
	-- low graphics keep a little more light: follow the setting when it changes
	Players.LocalPlayer:GetAttributeChangedSignal("OptFx"):Connect(function()
		task.wait(1.2) -- (PerfController looks once a second)
		if on and scene then LightScenes.cave(scene.floor, scene.gloom, PerfController.low()) end
	end)
end

return DarkEyes
