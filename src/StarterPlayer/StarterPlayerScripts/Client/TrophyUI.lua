-- TrophyUI: the trophy window. Every boss with what it takes to have its
-- likeness on the shelf, and a button to look at another hero's shelf.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local Trophies = require(ReplicatedStorage.Shared.Trophies)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Util = require(ReplicatedStorage.Shared.Util)
local UIKit = require(script.Parent.UIKit)
local TrophyShelf = require(script.Parent.TrophyShelf)

local TrophyUI = {}
local COL = Theme.UI
local create = UIKit.create

local S: any -- shared with the other screens, see UIController
local win: any
local refs: { [string]: any } = {}

-- the trophy itself on a small stage; dark while there is none
local function picture(card: any, id: string, grade: number)
	local vp = create("ViewportFrame", {
		Name = "Figure", BackgroundTransparency = 1, Size = UDim2.fromOffset(64, 64), Position = UDim2.new(0, 8, 0.5, -32),
		Ambient = grade > 0 and Color3.fromRGB(150, 140, 135) or Color3.new(), LightColor = grade > 0 and Color3.fromRGB(255, 238, 214) or Color3.new(),
		LightDirection = Vector3.new(0.5, -0.8, 1), Parent = card,
	})
	local p = TrophyShelf.figure(id, grade > 0 and grade or 1)
	if not p then return end
	if grade == 0 then p.Color, p.Material = Color3.fromRGB(38, 32, 34), Enum.Material.SmoothPlastic; vp.Ambient = Color3.new(1, 1, 1) end
	p.Parent = vp
	local cam = Instance.new("Camera")
	cam.FieldOfView = 30
	local mid, far = p.Size.Y / 2, math.max(p.Size.Y, p.Size.X) * 2.25
	cam.CFrame = CFrame.lookAt(Vector3.new(-far * 0.35, mid + far * 0.12, -far), Vector3.new(0, mid, 0))
	cam.Parent = vp
	vp.CurrentCamera = cam
end

local function draw()
	if not win or not S.profile then return end
	local whose = TrophyShelf.Whose()
	local mine = whose == Players.LocalPlayer
	local have = S.profile.echoes or 0
	win:money("Echoes", "◈ " .. Util.abbreviate(have), COL.echo)
	local heroes = TrophyShelf.Heroes()
	refs.look.Visible = #heroes > 1
	refs.whose.Text = mine and "Your shelf. Beat a boss, then have its likeness made. Everyone here can look at it."
		or ("%s's shelf"):format(whose.DisplayName)
	refs.whose.Size = UDim2.new(1, #heroes > 1 and -196 or 0, 0, 36)
	local book = Trophies.unpack(whose:GetAttribute(Trophies.ATTRIBUTE))
	local foes = S.profile.codex and S.profile.codex.foes or {}
	win:redraw(function()
		UIKit.clear(refs.list)
		for i, id in Trophies.ORDER do
			local grade = book[id] or 0
			local def = Trophies.GRADES[grade]
			local kills = foes[id] or 0
			local known = kills > 0 or grade > 0
			local nextGrade, why = Trophies.nextFor(grade, kills)
			local sub = def and ("%s%s"):format(def.Did:sub(1, 1):upper(), def.Did:sub(2)) or "Nothing on the shelf yet"
			if not mine then nextGrade, why = nil, nil end
			if nextGrade and nextGrade > 1 then sub ..= (". Next: %s"):format(Trophies.GRADES[nextGrade].Name:lower()) end
			local card = UIKit.card(nil, { Name = "Trophy_" .. id, Size = UDim2.new(1, 0, 0, 80), LayoutOrder = i }, false)
			picture(card, id, grade)
			UIKit.text(card, known and Enemies[id].Name or "? ? ?", "head", {
				Name = "Title", TextSize = 16, TextColor3 = known and COL.text or COL.dim, Position = UDim2.new(0, 84, 0.5, -21), Size = UDim2.new(1, -84 - 208, 0, 22),
			})
			UIKit.text(card, sub, "small", {
				Name = "Sub", TextColor3 = def and def.Color or COL.dim, Position = UDim2.new(0, 84, 0.5, -2), Size = UDim2.new(1, -84 - 208, 0, 22),
			})
			if mine and nextGrade then
				local g = Trophies.GRADES[nextGrade]
				local text, can = UIKit.price(g.Name, g.Cost, have, "◈")
				local b = UIKit.button(card, text, "quiet", UDim2.fromOffset(184, UIKit.TOUCH), UDim2.new(1, -196, 0.5, -UIKit.TOUCH / 2), function()
					Net:Get(Net.Names.BuyTrophy):FireServer(id)
				end)
				b.Name = "Buy_" .. id
				UIKit.setButton(b, { on = can, color = COL.echo })
			elseif mine then
				local want = Trophies.GRADES[grade + 1]
				local r = UIKit.text(card, why or "", "small", {
					Name = "Why", TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = want and COL.dim or COL.gold,
					Position = UDim2.new(1, -204, 0.5, want and -21 or -11), Size = UDim2.fromOffset(192, 22),
				})
				r.TextWrapped = false
				if want then
					UIKit.text(card, "Next: " .. want.Name:lower(), "small", {
						Name = "Next", TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = COL.dim, Position = UDim2.new(1, -204, 0.5, -2), Size = UDim2.fromOffset(192, 22),
					})
				end
			end
			card.Parent = refs.list
		end
	end)
end

local function build()
	win = UIKit.window({ parent = S.gui, name = "TrophyOverlay", title = "Trophies", w = 720, h = 600, z = 30 })
	refs.whose = UIKit.text(win.body, "", "small", { Name = "Whose", TextWrapped = true, Size = UDim2.new(1, 0, 0, 36) })
	refs.look = UIKit.button(win.body, "Next hero", "quiet", UDim2.fromOffset(180, UIKit.TOUCH), UDim2.new(1, -180, 0, -4), function()
		local heroes = TrophyShelf.Heroes()
		local at = table.find(heroes, TrophyShelf.Whose()) or 0
		TrophyShelf.LookAt(heroes[at % #heroes + 1])
	end)
	refs.list = UIKit.scroll(win.body, UDim2.fromOffset(0, UIKit.TOUCH + 4), UDim2.new(1, 0, 1, -UIKit.TOUCH - 4))
end

function TrophyUI.Show()
	if not win then build() end
	draw()
	win:open()
end

function TrophyUI.Refresh()
	if win and win.isOpen then draw() end
end

function TrophyUI.Close()
	if win then win:close(true) end
end

function TrophyUI.Init(shared: any)
	S = shared
	TrophyShelf.Changed.Event:Connect(TrophyUI.Refresh)
end

return TrophyUI
