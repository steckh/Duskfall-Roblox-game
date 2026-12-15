--!strict
-- SkillTreeUI (client)
-- The Forge skill-tree screen. Self-contained: builds its own ScreenGui, renders
-- the payload from the SkillData remote, and fires UpgradeSkill when you click a
-- skill's [+]. Kept separate from UIController so it stays small and low-risk.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)

local SkillTreeUI = {}
local ctx
local gui: ScreenGui
local rowsHolder: Frame
local header: TextLabel
local capLabel: TextLabel

local COL = {
	bg = Color3.fromRGB(18, 18, 24),
	panel = Color3.fromRGB(30, 30, 40),
	panel2 = Color3.fromRGB(42, 42, 56),
	text = Color3.fromRGB(235, 235, 245),
	dim = Color3.fromRGB(150, 150, 165),
	gold = Color3.fromRGB(255, 205, 90),
	accent = Color3.fromRGB(120, 180, 255),
	good = Color3.fromRGB(120, 220, 140),
}

local function corner(px: number): UICorner
	local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, px); return c
end

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "SkillTreeGui"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.IgnoreGuiInset = true
	gui.Enabled = false
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.new(0.5, 0, 0.5, 0)
	panel.Size = UDim2.new(0, 560, 0, 540)
	panel.BackgroundColor3 = COL.bg
	panel.BorderSizePixel = 0
	panel.Parent = gui
	corner(14).Parent = panel

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Position = UDim2.new(0, 24, 0, 16)
	title.Size = UDim2.new(1, -48, 0, 34)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 26
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = COL.gold
	title.Text = "⚒  Forge — Skill Tree"
	title.Parent = panel

	header = Instance.new("TextLabel")
	header.BackgroundTransparency = 1
	header.Position = UDim2.new(0, 24, 0, 52)
	header.Size = UDim2.new(1, -48, 0, 24)
	header.Font = Enum.Font.GothamMedium
	header.TextSize = 17
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.TextColor3 = COL.text
	header.Text = ""
	header.Parent = panel

	capLabel = Instance.new("TextLabel")
	capLabel.BackgroundTransparency = 1
	capLabel.Position = UDim2.new(0, 24, 0, 76)
	capLabel.Size = UDim2.new(1, -48, 0, 20)
	capLabel.Font = Enum.Font.Gotham
	capLabel.TextSize = 14
	capLabel.TextXAlignment = Enum.TextXAlignment.Left
	capLabel.TextColor3 = COL.dim
	capLabel.Text = ""
	capLabel.Parent = panel

	rowsHolder = Instance.new("Frame")
	rowsHolder.BackgroundTransparency = 1
	rowsHolder.Position = UDim2.new(0, 24, 0, 104)
	rowsHolder.Size = UDim2.new(1, -48, 1, -160)
	rowsHolder.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = rowsHolder

	local close = Instance.new("TextButton")
	close.AnchorPoint = Vector2.new(0.5, 1)
	close.Position = UDim2.new(0.5, 0, 1, -16)
	close.Size = UDim2.new(0, 200, 0, 42)
	close.BackgroundColor3 = COL.panel2
	close.Font = Enum.Font.GothamBold
	close.TextSize = 18
	close.TextColor3 = COL.text
	close.Text = "Close"
	close.BorderSizePixel = 0
	close.Parent = panel
	corner(10).Parent = close
	close.Activated:Connect(function() gui.Enabled = false end)
end

local function renderRow(skill, order: number, canSpend: boolean)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 62)
	row.BackgroundColor3 = COL.panel
	row.BorderSizePixel = 0
	row.LayoutOrder = order
	corner(10).Parent = row

	local name = Instance.new("TextLabel")
	name.BackgroundTransparency = 1
	name.Position = UDim2.new(0, 14, 0, 8)
	name.Size = UDim2.new(1, -160, 0, 22)
	name.Font = Enum.Font.GothamBold
	name.TextSize = 17
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.TextColor3 = COL.text
	name.Text = skill.name
	name.Parent = row

	local sub = Instance.new("TextLabel")
	sub.BackgroundTransparency = 1
	sub.Position = UDim2.new(0, 14, 0, 32)
	sub.Size = UDim2.new(1, -160, 0, 20)
	sub.Font = Enum.Font.Gotham
	sub.TextSize = 14
	sub.TextXAlignment = Enum.TextXAlignment.Left
	sub.TextColor3 = COL.good
	sub.Text = skill.bonusText .. "   ·   " .. skill.description
	sub.Parent = row

	local lvl = Instance.new("TextLabel")
	lvl.BackgroundTransparency = 1
	lvl.AnchorPoint = Vector2.new(1, 0.5)
	lvl.Position = UDim2.new(1, -64, 0.5, 0)
	lvl.Size = UDim2.new(0, 80, 1, 0)
	lvl.Font = Enum.Font.GothamMedium
	lvl.TextSize = 15
	lvl.TextXAlignment = Enum.TextXAlignment.Right
	lvl.TextColor3 = COL.dim
	lvl.Text = ("Lv %d/%d"):format(skill.level, skill.max)
	lvl.Parent = row

	local maxed = skill.level >= skill.max
	local plus = Instance.new("TextButton")
	plus.AnchorPoint = Vector2.new(1, 0.5)
	plus.Position = UDim2.new(1, -12, 0.5, 0)
	plus.Size = UDim2.new(0, 44, 0, 44)
	plus.BackgroundColor3 = (maxed or not canSpend) and COL.panel2 or COL.accent
	plus.Font = Enum.Font.GothamBold
	plus.TextSize = 24
	plus.TextColor3 = (maxed or not canSpend) and COL.dim or COL.bg
	plus.Text = maxed and "✓" or "+"
	plus.BorderSizePixel = 0
	plus.AutoButtonColor = not maxed and canSpend
	plus.Parent = row
	corner(10).Parent = plus
	if not maxed and canSpend then
		plus.Activated:Connect(function()
			Net:Get(Net.Names.UpgradeSkill):FireServer(skill.id)
		end)
	end

	row.Parent = rowsHolder
end

function SkillTreeUI:Show(d)
	if not d or not d.open then return end
	if not gui then build() end
	header.Text = ("%s   —   %d skill points to spend"):format(d.className or "Hero", d.unspent or 0)
	capLabel.Text = ("Invested %d / %d"):format(d.totalSpent or 0, d.totalCap or 2000)
	for _, c in rowsHolder:GetChildren() do
		if c:IsA("Frame") then c:Destroy() end
	end
	local canSpend = (d.unspent or 0) > 0 and (d.totalSpent or 0) < (d.totalCap or 2000)
	for i, s in (d.skills or {}) do
		renderRow(s, i, canSpend)
	end
	gui.Enabled = true
end

function SkillTreeUI:Init(c)
	ctx = c
end

return SkillTreeUI
