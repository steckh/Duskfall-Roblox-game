--!strict
-- SignalUI (client)
-- Signals to friends: a word at a place ("Look here") or a gesture (Shared/Bonds,
-- SIGNALS). G or a small button (in the HUD, in the castle beside Party) opens the panel; the middle mouse button
-- puts "Look here" straight where it points. The server passes them on.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Bonds = require(ReplicatedStorage.Shared.Bonds)
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local FxKit = require(script.Parent.FxKit)
local UIController = require(script.Parent.UIController)
local UIKit = require(script.Parent.UIKit)
local UISkin = require(script.Parent.UISkin)

local SignalUI = {}
local player = Players.LocalPlayer
local ctx: any

local COL = Theme.UI
local CELL_W, CELL_H = 92, 66
local SHOWN = 4.5 -- seconds a word stays

local gui: ScreenGui
local panel: any
local button: any
local castleBtn: any
local sentAt = -math.huge

-- the spot a point on the screen shows
local params = RaycastParams.new()
local function spotAt(x: number, y: number): Vector3?
	local cam = Workspace.CurrentCamera
	if not cam then return nil end
	local ray = cam:ViewportPointToRay(x, y)
	params.FilterDescendantsInstances = { player.Character :: any }
	local hit = Workspace:Raycast(ray.Origin, ray.Direction * 300, params)
	return hit and hit.Position or nil
end

local function send(id: string, at: Vector3?)
	if os.clock() - sentAt < Bonds.SIGNAL_WAIT then return end
	sentAt = os.clock()
	Net:Get(Net.Names.Signal):FireServer(id, at)
end

local function close() panel.Visible = false end

-- somebody to signal to
local function company(): boolean
	return #Players:GetPlayers() > 1
end
local function open()
	if panel.Visible or ctx.state.choosingUpgrade or UIKit.anyOpen() or not company() then return end
	panel.Visible = true
end

-- ===== a word at a place =====

local shown: { [number]: { Instance } } = {} -- one a hero: a new one replaces it
local function clear(by: number)
	for _, o in shown[by] or {} do o:Destroy() end
	shown[by] = nil
end
local function mark(s: Bonds.Signal, at: Vector3, by: number, name: string)
	clear(by)
	local p = Instance.new("Part")
	p.Name, p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.Transparency = "Signal", true, false, false, false, 1
	p.Size, p.Position = Vector3.one * 0.2, at + Vector3.new(0, 4, 0)
	local bill = UIKit.create("BillboardGui", { Size = UDim2.fromOffset(200, 74), AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 400, Parent = p })
	UIKit.glyph(bill, s.Icon, s.Color, 30, UDim2.fromScale(0.5, 0), Vector2.new(0.5, 0))
	UIKit.text(bill, s.Say or s.Name, "strong", {
		TextColor3 = s.Color, TextXAlignment = Enum.TextXAlignment.Center, TextStrokeTransparency = 0.3, Position = UDim2.fromOffset(0, 32), Size = UDim2.new(1, 0, 0, 20),
	})
	UIKit.text(bill, name, "small", {
		TextXAlignment = Enum.TextXAlignment.Center, TextStrokeTransparency = 0.4, Position = UDim2.fromOffset(0, 52), Size = UDim2.new(1, 0, 0, 18),
	})
	p.Parent = Workspace
	shown[by] = { p }
	local ring = FxKit.plate("rune", at + Vector3.new(0, 0.2, 0), 2, s.Color, 0)
	local out = TweenService:Create(ring, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = Vector3.new(0.05, 6, 6) })
	out:Play()
	FxKit.put(ring, SHOWN, out)
	FxKit.strip("streak", at, at + Vector3.new(0, 14, 0), s.Color, 1.4, 0.9)
	local mine = shown[by]
	task.delay(SHOWN, function()
		if shown[by] == mine then clear(by) end
	end)
end

local function onSignal(d: any)
	local s = type(d) == "table" and Bonds.SIGNAL[d.id] or nil
	if not s then return end
	if s.Move then
		local p = Players:GetPlayerByUserId(d.by)
		if p and p.Character and ctx.playAbilityFor then ctx.playAbilityFor(p.Character, s.Move) end
	elseif typeof(d.at) == "Vector3" then
		mark(s, d.at, d.by, d.name or "")
		if ctx.audio then ctx.audio:Play("Chime", d.at, 0.7, s.Id == "danger" and 0.7 or 1.2) end
	end
end

-- ===== the panel =====

local function place()
	local touch = UIKit.touch()
	panel.Position = UDim2.new(0.5, 0, touch and 0.42 or 0.66, 0)
end

function SignalUI:Init(c)
	ctx = c
	gui = UIKit.create("ScreenGui", {
		Name = "SignalUI", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 8, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	UIKit.fit(gui)
	panel = UIKit.slab({
		Name = "Signals", Active = true, Visible = false, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(CELL_W * 4 + 24, CELL_H * 2 + 28),
	})
	for i, s in Bonds.SIGNALS do
		local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
		local cell = UIKit.card(panel, {
			Name = s.Id, Size = UDim2.fromOffset(CELL_W - 6, CELL_H - 4), Position = UDim2.fromOffset(15 + col * CELL_W, 14 + row * CELL_H),
		}, true)
		UIKit.glyph(cell, s.Icon, s.Color, 26, UDim2.new(0.5, 0, 0, 8), Vector2.new(0.5, 0))
		UIKit.text(cell, s.Name, "small", {
			TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, 0, 1, -24), Size = UDim2.new(1, 0, 0, 18),
		})
		cell.Activated:Connect(function()
			close()
			-- (the cursor is on the panel, so the word goes where the camera looks)
			local vp = Workspace.CurrentCamera.ViewportSize
			send(s.Id, s.Say and spotAt(vp.X / 2, vp.Y * 0.45) or nil)
		end)
	end
	panel.Parent = gui
	place()
	UIKit.onResize("signals", place)
	gui.Parent = player:WaitForChild("PlayerGui")
	-- beside the weapon bag, only while there is somebody to talk to
	button = UIKit.iconButton(UIController:HudFrame(), "eye", COL.gold, "Signals", UDim2.new(), function()
		if panel.Visible then close() else open() end
	end)
	-- the HUD is gone in the castle: there it stands beside the Party button
	castleBtn = UIKit.iconButton(gui, "eye", COL.gold, "CastleSignals", UDim2.fromOffset(16 + 140 + 8, 88 + UIKit.TOUCH + 8), function()
		if panel.Visible then close() else open() end
	end)
	castleBtn.Visible = false

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or UserInputService:GetFocusedTextBox() then return end
		if input.KeyCode == Enum.KeyCode.G then
			if panel.Visible then close() else open() end
		elseif input.UserInputType == Enum.UserInputType.MouseButton3 and company() and not UIKit.anyOpen() then
			local at = UserInputService:GetMouseLocation()
			local spot = spotAt(at.X, at.Y)
			if spot then send("look", spot) end
		end
	end)
	Net:Get(Net.Names.Signal).OnClientEvent:Connect(function(d)
		local ok, err = pcall(onSignal, d)
		if not ok then warn("[SignalUI] " .. tostring(err)) end
	end)
	task.spawn(function()
		while true do
			task.wait(0.3)
			button.Visible = company()
			castleBtn.Visible = company() and not ctx.state.inRun and not UISkin.MenuOpen() and not UIKit.anyOpen()
			if panel.Visible and (ctx.state.choosingUpgrade or UIKit.anyOpen() or not company()) then close() end
		end
	end)
end

return SignalUI
