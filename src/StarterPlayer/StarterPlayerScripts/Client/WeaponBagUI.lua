--!strict
-- WeaponBagUI (client)
-- The weapon bag: every weapon this hero can hold during a run, and a button
-- to hold it. V, D-pad down or the small button beside the map opens it.
--   left   the weapons, each with its own look, rarity and how its DPS compares
--   right  the picked one up close: stats, effect, aura, relic ability, Equip
-- The server (WeaponBag) owns the list and the swap; this shows what it sends.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Util = require(ReplicatedStorage.Shared.Util)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local WeaponModels = require(ReplicatedStorage.Shared.WeaponModels)
local UIController = require(script.Parent.UIController)
local UIKit = require(script.Parent.UIKit)
local UISkin = require(script.Parent.UISkin)

local WeaponBagUI = {}
local player = Players.LocalPlayer
local ctx: any

local COL = Theme.UI
local ROW_H = 76

type Entry = { id: string, found: boolean }
local bag: { Entry } = {}
local held: string? = nil
local picked: string? = nil
local readyAt = 0 -- when the next swap is allowed

local gui: ScreenGui
local win: any
local list: ScrollingFrame
local info: ScrollingFrame -- the picked weapon
local equipBtn: TextButton
local rows: { [string]: TextButton } = {}
local spin: { cam: Camera, center: Vector3, dist: number }? = nil

local make = UIKit.create

-- ===== looks =====

-- which side each family shows best: degrees around, degrees up, roll
local VIEW: { [string]: { number } } = {
	Gun = { 90, 8, 0 }, Crossbow = { 60, 35, 0 }, Bow = { 75, 0, -35 }, Tome = { 25, 10, 0 },
}
local function aim(cam: Camera, center: Vector3, dist: number, yaw: number, pitch: number, roll: number)
	local rot = CFrame.Angles(0, math.rad(yaw), 0) * CFrame.Angles(math.rad(-pitch), 0, 0)
	cam.CFrame = CFrame.new(center) * rot * CFrame.new(0, 0, dist) * CFrame.Angles(0, 0, math.rad(roll))
end

local function preview(parent: Instance, id: string, pos: UDim2, size: UDim2): (Camera, Vector3, number)
	local vf = make("ViewportFrame", {
		Name = "Look", BackgroundColor3 = COL.bg, BackgroundTransparency = 0.25, BorderSizePixel = 0, Position = pos, Size = size,
		Ambient = Color3.fromRGB(150, 145, 160), LightColor = Color3.fromRGB(255, 236, 210), LightDirection = Vector3.new(-1, -1.2, -0.8),
	}, { UIKit.corner(8) })
	local cam = Instance.new("Camera")
	cam.FieldOfView = 30
	cam.Parent = vf
	vf.CurrentCamera = cam
	local model = WeaponModels.build(id, 4)
	model.Parent = vf
	local cf, ext = model:GetBoundingBox()
	local dist = ext.Magnitude / 2 / math.sin(math.rad(15)) * 0.92
	local v = VIEW[Weapons.familyOf(id)] or { 18, 0, -40 }
	aim(cam, cf.Position, dist, v[1], v[2], v[3])
	vf.Parent = parent
	return cam, cf.Position, dist
end

-- ===== the picked weapon =====

local function canSwap(): boolean
	return picked ~= nil and picked ~= held and os.clock() >= readyAt
end
local function refreshEquip()
	if not equipBtn then return end
	local wait = readyAt - os.clock()
	local text = "Equip"
	if picked == held then text = "In hand"
	elseif wait > 0 then text = ("Ready in %.1fs"):format(wait) end
	if equipBtn.Text ~= text then UIKit.setButton(equipBtn, { text = text, on = text == "Equip" }) end
end

-- "+12 DPS" against the weapon in hand
local function versus(id: string): (string, Color3)
	if id == held then return "in hand", COL.gold end
	local d = math.floor(Weapons.dps(id) + 0.5) - math.floor(Weapons.dps(held) + 0.5)
	if d == 0 then return "same DPS", COL.dim end
	return ("%s%d DPS"):format(d > 0 and "+" or "-", math.abs(d)), d > 0 and COL.good or COL.bad
end

local function named(color: Color3, name: string, text: string): string
	return ('<font color="#%s"><b>%s</b></font>\n%s'):format(color:ToHex(), name, text)
end

local function showDetail()
	UIKit.clear(info)
	spin = nil
	local id = picked
	local w = id and Weapons[id]
	if not id or type(w) ~= "table" then return end
	local color = Util.rarityColor(w.Rarity)
	local look = make("Frame", { Name = "Look", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, win.small and 96 or 150), Parent = info })
	local cam, center, dist = preview(look, id, UDim2.new(), UDim2.fromScale(1, 1))
	spin = { cam = cam, center = center, dist = dist }
	UIKit.para(info, w.Name, "title", 1, color:Lerp(COL.text, 0.25))
	UIKit.para(info, (w.Relic and "Relic" or w.Rarity) .. " " .. Weapons.familyOf(id):lower(), "small", 2, color)
	local text, vs = versus(id)
	UIKit.para(info, ('%s\n<font color="#%s">%s</font>'):format(Weapons.statLine(id), vs:ToHex(), text), "small", 3)

	local tr, aura, sig = Weapons.traitOf(id), Weapons.auraOf(id), Weapons.signatureOf(id)
	if tr then UIKit.para(info, named(tr.Color, tr.Name, Weapons.traitOnlyText(tr)), "small", 4) end
	if aura then UIKit.para(info, named(aura.Color, aura.Name .. " (aura)", aura.Text), "small", 5) end
	if sig then UIKit.para(info, named(COL.gold, sig.Name .. " (relic)", sig.Text), "small", 6) end
	-- a relic's description repeats its ability after the words about it
	local words = w.Description or ""
	local cut = sig and words:find("  " .. sig.Name .. ": ", 1, true)
	if cut then words = words:sub(1, cut - 1) end
	if words ~= "" then UIKit.para(info, words, "small", 7, COL.dim) end
	info.CanvasPosition = Vector2.zero
	refreshEquip()
end

local function markRows()
	for id, row in rows do UIKit.mark(row, id == picked and COL.gold or nil) end
end
local function pick(id: string)
	if picked == id then return end
	picked = id
	markRows()
	showDetail()
end

-- ===== the list =====

local function fill()
	UIKit.clear(list)
	rows = {}
	table.sort(bag, function(a, b)
		if (a.id == held) ~= (b.id == held) then return a.id == held end
		if a.found ~= b.found then return a.found end
		local ra, rb = Weapons.rank(a.id), Weapons.rank(b.id)
		if ra ~= rb then return ra > rb end
		local da, db = Weapons.dps(a.id), Weapons.dps(b.id)
		if da ~= db then return da > db end
		return a.id < b.id
	end)
	for i, e in bag do
		local w = Weapons[e.id]
		local color = Util.rarityColor(w.Rarity)
		local row = UIKit.card(list, { Name = "Weapon_" .. e.id, Size = UDim2.new(1, 0, 0, ROW_H), LayoutOrder = i }, true)
		preview(row, e.id, UDim2.fromOffset(6, 6), UDim2.fromOffset(ROW_H - 12, ROW_H - 12))
		local aura = Weapons.auraOf(e.id)
		local x, wide = UDim2.fromOffset(ROW_H + 4, 8), UDim2.new(1, -ROW_H - 118, 0, 22)
		UIKit.text(row, w.Name, "head", { TextSize = 16, TextColor3 = color:Lerp(COL.text, 0.35), Position = x, Size = wide })
		UIKit.text(row, Weapons.statLine(e.id), "small", { Position = x + UDim2.fromOffset(0, 21), Size = wide })
		UIKit.text(row, (w.Relic and "Relic" or w.Rarity) .. (aura and (" · " .. aura.Name) or ""), "small", {
			TextColor3 = aura and aura.Color or COL.dim, Position = x + UDim2.fromOffset(0, 40), Size = wide,
		})
		local text, vs = versus(e.id)
		UIKit.text(row, text, "strong", { TextColor3 = vs, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -112, 0, 9), Size = UDim2.fromOffset(100, 20) })
		if e.found then
			UIKit.text(row, "found this run", "small", { TextColor3 = COL.echo, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -112, 0, 48), Size = UDim2.fromOffset(100, 20) })
		end
		row.Activated:Connect(function() pick(e.id) end)
		rows[e.id] = row
	end
	markRows()
	showDetail()
end
local function render()
	win:redraw(fill)
end

local function onBag(d)
	readyAt = os.clock() + (d.wait or 0)
	-- the same weapons as before need no rebuilding (a refused swap)
	local same = held == d.held and #bag == #d.weapons
	if same then
		local ids = {}
		for _, e in bag do ids[e.id] = e.found and 2 or 1 end
		for _, e in d.weapons do same = same and ids[e.id] == (e.found and 2 or 1) end
	end
	held = d.held
	bag = {}
	local there = false
	for _, e in d.weapons do
		if type(Weapons[e.id]) == "table" then
			table.insert(bag, e)
			there = there or e.id == picked
		end
	end
	if not there then picked = held end
	if win.isOpen and not (same and next(rows)) then render() end
	refreshEquip()
end

-- ===== opening and closing =====

local function ask()
	Net:Get(Net.Names.WeaponBag):FireServer()
end

local function allowed(): boolean
	if not ctx.state.inRun or ctx.state.choosingUpgrade then return false end
	if player:GetAttribute("Downed") or UISkin.MenuOpen() then return false end
	return not (ctx.intro and ctx.intro:IsPlaying())
end

function WeaponBagUI.Close()
	win:close()
end

function WeaponBagUI.Open()
	if win.isOpen or UIKit.anyOpen() or not allowed() then return end
	picked = held
	win:open()
	if held then render() end -- the last list at once, the true one in a moment
	ask()
end

function WeaponBagUI.Toggle()
	if win.isOpen then WeaponBagUI.Close() else WeaponBagUI.Open() end
end

-- ===== building =====

local function build()
	win = UIKit.window({ parent = gui, name = "BagOverlay", title = "Weapons", w = 920, h = 600 })
	UIKit.text(win.body, "Swap what you hold for the rest of this run.", "small", { Size = UDim2.new(1, 0, 0, 20) })
	list = UIKit.scroll(win.body, UDim2.fromOffset(0, 28), UDim2.new(0.58, -8, 1, -28))
	local detail = UIKit.card(win.body, { Name = "Detail", Position = UDim2.new(0.58, 8, 0, 28), Size = UDim2.new(0.42, -8, 1, -28) })
	UIKit.pad(14, 12).Parent = detail
	info = UIKit.scroll(detail, UDim2.new(), UDim2.new(1, 0, 1, -62), UIKit.list(8))
	equipBtn = UIKit.button(detail, "Equip", "primary", UDim2.new(1, 0, 0, 52), UDim2.new(0, 0, 1, -52), function()
		if not canSwap() then return end
		readyAt = os.clock() + 1.5 -- the server's answer sets the true time
		Net:Get(Net.Names.WeaponSwap):FireServer(picked)
	end)
	equipBtn.Name = "Equip"
	win.first = function() return equipBtn end
	win.onClose = function()
		-- nothing to draw while it is closed
		spin = nil
		UIKit.clear(list)
		rows = {}
	end
	RunService.RenderStepped:Connect(function()
		if not win.isOpen then return end
		if spin then aim(spin.cam, spin.center, spin.dist, (os.clock() * 40) % 360, 8, 0) end
		refreshEquip()
	end)
end

function WeaponBagUI:Init(c)
	ctx = c
	gui = make("ScreenGui", {
		Name = "WeaponBagUI", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 19, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	UIKit.fit(gui)
	build()
	-- it lives in the HUD, which stands it beside the map and hides it with the rest
	UIKit.iconButton(UIController:HudFrame(), "twin", COL.accent, "WeaponBag", UDim2.new(), function() WeaponBagUI.Toggle() end)
	gui.Parent = player:WaitForChild("PlayerGui")

	Net:Get(Net.Names.WeaponBag).OnClientEvent:Connect(function(d)
		local ok, err = pcall(onBag, d)
		if not ok then warn("[WeaponBagUI] " .. tostring(err)) end
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.V or (input.KeyCode == Enum.KeyCode.DPadDown and not GuiService.SelectedObject) then
			WeaponBagUI.Toggle()
		end
	end)
	-- a boon pick, going down or the run's end takes the screen from the bag,
	-- and a weapon picked up elsewhere shows as the one in hand
	task.spawn(function()
		local seen: any = nil
		while true do
			task.wait(0.2)
			if not ctx.state.inRun and held then
				-- the next run may be another hero's
				held, picked = nil, nil
				bag = {}
			end
			if win.isOpen then
				if not allowed() then
					WeaponBagUI.Close()
				else
					local id = player.Character and player.Character:GetAttribute("WeaponId")
					if id ~= seen and id ~= held then ask() end
					seen = id
				end
			end
		end
	end)
end

return WeaponBagUI
