--!strict
-- RestUI (client)
-- Two screens for the rest sites (every 10 floors) and saved runs:
--   * the rest choice at the exit door: keep descending, or return to the
--     lobby for that depth with the run saved
--   * the lobby panel: what's saved, and Resume / Abandon (the lobby's portal
--     and shrine do the same)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)

local RestUI = {}
local player = Players.LocalPlayer
local gui: ScreenGui
local restPanel: Frame?
local lobbyPanel: Frame?

local COL = Theme.UI
local FONT_H, FONT_B, FONT_R = Theme.Fonts.Header, Theme.Fonts.Bold, Theme.Fonts.Regular
local GOLD = Color3.fromRGB(255, 200, 80)

local function make(class: string, props, children: { Instance }?): any
	local o = Instance.new(class)
	for k, v in props do (o :: any)[k] = v end
	for _, c in children or {} do c.Parent = o end
	return o
end
local function corner(px: number) return make("UICorner", { CornerRadius = UDim.new(0, px) }) end
local function stroke(c: Color3) return make("UIStroke", { Color = c, Thickness = 2, Transparency = 0.2 }) end

local function button(parent: Instance, text: string, color: Color3, pos: UDim2, size: UDim2, onClick: () -> ())
	local b = make("TextButton", {
		Text = text, Font = FONT_B, TextSize = 18, TextColor3 = COL.bg, BackgroundColor3 = color,
		Size = size, Position = pos, BorderSizePixel = 0, AutoButtonColor = true, TextWrapped = true,
	}, { corner(10) })
	b.Activated:Connect(onClick)
	b.Parent = parent
	return b
end

function RestUI:CloseRest()
	if restPanel then restPanel:Destroy(); restPanel = nil end
end
function RestUI:CloseLobby()
	if lobbyPanel then lobbyPanel:Destroy(); lobbyPanel = nil end
end

-- the rest site at the exit of floor 10, 20, 30...
function RestUI:ShowRest(d)
	RestUI:CloseRest()
	local p = make("Frame", {
		Name = "RestChoice", BackgroundColor3 = COL.panel, BackgroundTransparency = 0.05, BorderSizePixel = 0,
		Size = UDim2.fromOffset(520, 250), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	}, { corner(14), stroke(GOLD) })
	make("TextLabel", {
		Text = "A PLACE TO REST", Font = FONT_H, TextSize = 30, TextColor3 = GOLD, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 40), Position = UDim2.fromOffset(0, 14),
	}).Parent = p
	make("TextLabel", {
		Text = ("Floor %d is behind you, and the fire has mended you a little.\nKeep descending, or return to <b>%s</b> with your run saved: come back to it any time, even after leaving the game. Castle upgrades stay locked while it's saved.")
			:format(d.floor or 10, d.lobby or "the lobby"),
		Font = FONT_R, TextSize = 15, TextColor3 = COL.text, RichText = true, TextWrapped = true, BackgroundTransparency = 1,
		Size = UDim2.new(1, -40, 0, 80), Position = UDim2.fromOffset(20, 58),
	}).Parent = p
	button(p, "▼  Keep descending", COL.echo, UDim2.new(0, 20, 1, -78), UDim2.new(0.5, -30, 0, 54), function()
		Net:Get(Net.Names.RestChoice):FireServer("continue")
		RestUI:CloseRest()
	end)
	button(p, "⌂  Return to lobby (save run)", GOLD, UDim2.new(0.5, 10, 1, -78), UDim2.new(0.5, -30, 0, 54), function()
		Net:Get(Net.Names.RestChoice):FireServer("lobby")
		RestUI:CloseRest()
	end)
	local x = make("TextButton", {
		Text = "×", Font = FONT_B, TextSize = 22, TextColor3 = COL.dim, BackgroundTransparency = 1,
		Size = UDim2.fromOffset(32, 32), Position = UDim2.new(1, -38, 0, 6),
	})
	x.Activated:Connect(function()
		Net:Get(Net.Names.RestChoice):FireServer("stay")
		RestUI:CloseRest()
	end)
	x.Parent = p
	p.Parent = gui
	restPanel = p
end

-- in a lobby with a saved run
function RestUI:ShowLobby(d)
	RestUI:CloseRest()
	RestUI:CloseLobby()
	local p = make("Frame", {
		Name = "SanctuaryPanel", BackgroundColor3 = COL.panel, BackgroundTransparency = 0.1, BorderSizePixel = 0,
		Size = UDim2.fromOffset(420, 150), AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 70),
	}, { corner(12), stroke(GOLD) })
	make("TextLabel", {
		Text = d.name or "Sanctuary", Font = FONT_H, TextSize = 24, TextColor3 = GOLD, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 30), Position = UDim2.fromOffset(0, 8),
	}).Parent = p
	make("TextLabel", {
		Text = ("Saved run: %s · Lv %d · cleared floor %d · %d gold"):format(d.className or "Hero", d.level or 1, d.floor or 10, d.gold or 0),
		Font = FONT_R, TextSize = 14, TextColor3 = COL.text, BackgroundTransparency = 1,
		Size = UDim2.new(1, -20, 0, 20), Position = UDim2.fromOffset(10, 40),
	}).Parent = p
	button(p, "▼  Resume descent", COL.echo, UDim2.new(0, 16, 1, -60), UDim2.new(0.6, -24, 0, 46), function()
		Net:Get(Net.Names.SanctuaryAction):FireServer("resume")
	end)
	local confirm = false
	local ab
	ab = button(p, "Abandon run", Color3.fromRGB(170, 70, 70), UDim2.new(0.6, 8, 1, -60), UDim2.new(0.4, -24, 0, 46), function()
		if not confirm then
			confirm = true
			ab.Text = "Sure? Tap again"
			task.delay(3, function()
				if ab.Parent then confirm = false; ab.Text = "Abandon run" end
			end)
			return
		end
		Net:Get(Net.Names.SanctuaryAction):FireServer("abandon")
	end)
	p.Parent = gui
	lobbyPanel = p
end

function RestUI:Init()
	gui = Instance.new("ScreenGui")
	gui.Name = "RestUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 20
	gui.Parent = player:WaitForChild("PlayerGui")
end

return RestUI
