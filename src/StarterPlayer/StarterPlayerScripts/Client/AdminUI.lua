-- AdminUI
-- The owner's panel. It only appears for a player the server has marked as
-- an admin (the DuskAdmin attribute), and the server checks every request
-- again, so showing it grants nothing on its own. F2 or the small button
-- opens it.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Net = require(ReplicatedStorage.Shared.Net)
local UIKit = require(script.Parent.UIKit)
local UISkin = require(script.Parent.UISkin)

local AdminUI = {}

local player = Players.LocalPlayer
local gui: ScreenGui?
local panel: Frame?

local COL = {
	bg = Color3.fromRGB(22, 18, 26),
	panel = Color3.fromRGB(36, 30, 42),
	gold = Color3.fromRGB(235, 190, 110),
	text = Color3.fromRGB(235, 228, 218),
	dim = Color3.fromRGB(160, 150, 145),
	field = Color3.fromRGB(14, 12, 17),
}

local function corner(p, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r or 8)
	c.Parent = p
end

local function label(parent, text, y, size)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextSize = size or 13
	l.TextColor3 = COL.dim
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Text = text
	l.Size = UDim2.new(1, -28, 0, 18)
	l.Position = UDim2.new(0, 14, 0, y)
	l.Parent = parent
	return l
end

local function field(parent, placeholder, y, w, x)
	local b = Instance.new("TextBox")
	b.BackgroundColor3 = COL.field
	b.TextColor3 = COL.text
	b.PlaceholderText = placeholder
	b.PlaceholderColor3 = Color3.fromRGB(110, 102, 100)
	b.Font = Enum.Font.Gotham
	b.TextSize = 14
	b.Text = ""
	b.ClearTextOnFocus = false
	b.TextXAlignment = Enum.TextXAlignment.Left
	b.Size = UDim2.new(0, w, 0, 32)
	b.Position = UDim2.new(0, x or 14, 0, y)
	b.Parent = parent
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 8)
	pad.Parent = b
	corner(b, 6)
	return b
end

local function button(parent, text, x, y, w, color, onClick)
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = color or COL.panel
	b.TextColor3 = COL.text
	b.Font = Enum.Font.GothamBold
	b.TextSize = 13
	b.Text = text
	b.Size = UDim2.new(0, w, 0, 32)
	b.Position = UDim2.new(0, x, 0, y)
	b.Parent = parent
	corner(b, 6)
	b.Activated:Connect(onClick)
	return b
end

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "DuskAdmin"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 60
	gui.IgnoreGuiInset = true
	gui.Parent = player:WaitForChild("PlayerGui")

	local toggle = Instance.new("TextButton")
	toggle.Name = "AdminToggle"
	toggle.Size = UDim2.new(0, 34, 0, 34)
	-- the thumbstick owns the bottom left on touch
	local touch = UIKit.touch()
	toggle.Position = touch and UDim2.new(0.5, -17, 1, -42) or UDim2.new(0, 16, 1, -100)
	toggle.BackgroundColor3 = COL.bg
	toggle.BackgroundTransparency = 0.2
	toggle.Text = "⚙"
	toggle.TextSize = 18
	toggle.TextColor3 = COL.gold
	toggle.Font = Enum.Font.GothamBold
	toggle.Parent = gui
	corner(toggle, 17)
	-- out of the way while a menu is up, unless the panel itself is open
	task.spawn(function()
		while true do
			task.wait(0.2)
			toggle.Visible = (panel ~= nil and panel.Visible) or not (UISkin.MenuOpen() or UIKit.anyOpen() or player.PlayerGui:FindFirstChild("IntroGui"))
		end
	end)

	local p = Instance.new("Frame")
	p.Name = "AdminPanel"
	p.Size = UDim2.new(0, 340, 0, 404)
	p.Position = UDim2.new(0, 16, 1, -512)
	if touch then
		-- a phone is shorter than the panel
		p.AnchorPoint, p.Position = Vector2.new(0.5, 0.5), UDim2.new(0.5, 0, 0.5, -20)
		local fit = Instance.new("UIScale")
		fit.Parent = p
		-- measured as it opens: the screen has no size yet while the game loads
		p:GetPropertyChangedSignal("Visible"):Connect(function()
			fit.Scale = math.clamp((workspace.CurrentCamera.ViewportSize.Y - 64) / 404, 0.4, 1)
		end)
	end
	p.BackgroundColor3 = COL.bg
	p.BackgroundTransparency = 0.05
	p.Visible = false
	p.Parent = gui
	corner(p, 10)
	local stroke = Instance.new("UIStroke")
	stroke.Color = COL.gold
	stroke.Transparency = 0.45
	stroke.Thickness = 1.5
	stroke.Parent = p
	panel = p

	local title = label(p, "Owner tools", 12, 18)
	title.TextColor3 = COL.gold
	title.Font = Enum.Font.Garamond
	title.Size = UDim2.new(1, -28, 0, 24)
	label(p, "Only you see this. Leave the name empty for yourself.", 38, 11)

	label(p, "PLAYER", 62)
	local who = field(p, "name, or empty for me", 82, 200)
	label(p, "AMOUNT", 62).Position = UDim2.new(0, 222, 0, 62)
	local amt = field(p, "1000", 82, 104, 222)

	local function send(op, extra)
		local a = { op = op, target = who.Text, amount = amt.Text }
		if extra then for k, v in extra do a[k] = v end end
		Net:Get(Net.Names.AdminAction):FireServer(a)
	end

	label(p, "GIVE", 124)
	button(p, "Echoes", 14, 144, 74, nil, function() send("echoes") end)
	button(p, "Shards", 94, 144, 74, nil, function() send("shards") end)
	button(p, "Feathers", 174, 144, 74, nil, function() send("feathers") end)
	button(p, "Keys", 254, 144, 72, nil, function() send("keys") end)
	button(p, "Unlock every hero", 14, 182, 312, nil, function() send("heroes") end)

	label(p, "IN A RUN", 224)
	button(p, "Heal", 14, 244, 98, nil, function() send("heal") end)
	button(p, "Clear foes", 118, 244, 104, nil, function() send("clear") end)
	button(p, "Next floor", 228, 244, 98, nil, function() send("floor") end)

	label(p, "MESSAGE EVERYONE IN THIS SERVER", 286)
	local msg = field(p, "Server restarting in 5 minutes…", 306, 312)
	button(p, "Send message", 14, 346, 312, Color3.fromRGB(120, 70, 40), function()
		if msg.Text:match("%S") then
			send("announce", { text = msg.Text })
			msg.Text = ""
		end
	end)

	toggle.Activated:Connect(function() p.Visible = not p.Visible end)
end

function AdminUI:Init()
	local function check()
		if player:GetAttribute("DuskAdmin") == true and not gui then build() end
	end
	player:GetAttributeChangedSignal("DuskAdmin"):Connect(check)
	check()
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.F2 and panel then
			panel.Visible = not panel.Visible
		end
	end)
end

return AdminUI
