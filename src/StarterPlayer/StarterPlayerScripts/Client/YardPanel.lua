--!strict
-- YardPanel (client)
-- The practice yard's own panel at the top: what the last blows took a second,
-- the time left when a hero is only being tried, and three buttons. The server
-- (Server/Yard) sends a line when a number changed.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Classes = require(ReplicatedStorage.Shared.Classes)
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Util = require(ReplicatedStorage.Shared.Util)
local UIKit = require(script.Parent.UIKit)
local UIController = require(script.Parent.UIController)
local AudioController = require(script.Parent.AudioController)

local YardPanel = {}

local COL = Theme.UI
local H = 118

local panel: any
local clock: TextLabel
local dps: TextLabel
local deeper: TextButton

local function place()
	panel.Position = UDim2.new(0.5, 0, 0, UIKit.compact() and UIKit.topbar() + 2 or 12)
	panel.Size = UDim2.fromOffset(math.clamp(UIKit.canvas().X - 520, 330, 440), H)
end

local function act(what: string)
	Net:Get(Net.Names.YardAction):FireServer(what)
end

local function show(d: any)
	clock.Text = d.left and ("%d:%02d"):format(d.left // 60, d.left % 60) or ""
	clock.TextColor3 = d.left and d.left <= 20 and COL.bad or COL.gold
	dps.Text = (d.dps or 0) > 0
		and ("%s damage a second%s"):format(Util.abbreviate(d.dps), (d.best or 0) > 0 and (", best %s"):format(Util.abbreviate(d.best)) or "")
		or "Strike a dummy to see your damage."
	UIKit.setButton(deeper, { text = d.deeper and ("Floor %d foes"):format(d.deeper) or ("Floor %d foes"):format(d.floor or 1), on = d.deeper ~= nil })
	place()
	panel.Visible = true
end

function YardPanel:Init()
	panel = UIKit.slab({ Name = "YardPanel", AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(440, H), Visible = false })
	UIKit.text(panel, "Practice yard", "head", { Position = UDim2.fromOffset(16, 8), Size = UDim2.new(1, -100, 0, 22) })
	clock = UIKit.text(panel, "", "head", {
		Font = Theme.Fonts.Bold, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -84, 0, 8), Size = UDim2.fromOffset(68, 22),
	})
	dps = UIKit.text(panel, "", "strong", { Position = UDim2.fromOffset(16, 32), Size = UDim2.new(1, -32, 0, 20) })
	local function button(i: number, text: string, kind: string, what: string): TextButton
		local b = UIKit.button(panel, text, kind, UDim2.new(1 / 3, -14, 0, UIKit.TOUCH), UDim2.new((i - 1) / 3, i == 1 and 12 or i == 2 and 7 or 2, 1, -UIKit.TOUCH - 10), function() act(what) end)
		b.Name = what
		b.TextSize = 15
		return b
	end
	button(1, "Call foes", "primary", "foes")
	deeper = button(2, "", "quiet", "deeper")
	button(3, "Leave", "quiet", "leave")
	panel.Parent = UIController:HudFrame() -- so it hides with the rest of the HUD
	UIKit.onResize("yard", place)

	Net:Get(Net.Names.YardInfo).OnClientEvent:Connect(function(d)
		if type(d) ~= "table" then return end
		if d.on then show(d) return end
		panel.Visible = false
		AudioController:SetInRun(false)
		UIController:HideHub() -- (the run's HUD goes with it)
		local c = Classes[d.hero or ""]
		if d.timeUp and c then UIController:Toast(("Your time as the %s is up."):format(c.Name), "Rare") end
		-- back to the hero they tried, where they can be unlocked
		if d.tried and d.castle then
			task.delay(1, function() UIController:ShowHub(d.hero) end)
		end
	end)
end

return YardPanel
