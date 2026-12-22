-- PrestigeUI: giving a run up for a rank and a Mark (see Shared/Prestige).
-- The rest site, the dawn and the saved-run card each show slot(): a button
-- when the run qualifies, else one quiet line saying what is missing. The
-- button opens the panel here: pick a Mark, then confirm. Nothing is sent
-- before that, and the screen it came from stays open underneath, because
-- the server may still say no.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Prestige = require(ReplicatedStorage.Shared.Prestige)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Theme = require(ReplicatedStorage.Shared.Theme)
local UIKit = require(script.Parent.UIKit)

local PrestigeUI = {}
local COL = Theme.UI

local S: any -- shared with the other screens, see UIController
local win: any
local refs: { [string]: any } = {}
local info: any = nil -- what the server said about this run
local send: ((string) -> ())? = nil -- takes the choice to the screen's own remote
local picked: string? = nil
local confirming = false

local function percent(n: number): string
	return ("%d%%"):format(math.floor(n * 100 + 0.5))
end

-- a hero's rank and marks, as this player's profile has them
function PrestigeUI.of(classId: string?): (number, { [string]: number })
	return Prestige.of(S.profile and S.profile.prestige, classId or "")
end

-- "★ 3" for beside a hero's name, or nothing
function PrestigeUI.star(classId: string?): string
	local rank = PrestigeUI.of(classId)
	return rank > 0 and "★ " .. rank or ""
end

-- "Prestige 3: Might ×2, Echoes ×1", or nothing
function PrestigeUI.marksLine(classId: string?): string
	local rank, marks = PrestigeUI.of(classId)
	if rank == 0 then return "" end
	local parts = {}
	for _, m in Prestige.Marks do
		if (marks[m.Id] or 0) > 0 then table.insert(parts, ("%s ×%d"):format((m.Name:gsub("^Mark of ", "")), marks[m.Id])) end
	end
	return ("Prestige %d"):format(rank) .. (#parts > 0 and ": " .. table.concat(parts, ", ") or "")
end

-- the payload names the hero but not their id
local function classIdOf(name: string?): string?
	for id, c in Classes do
		if type(c) == "table" and c.Name == name then return id end
	end
	return S.hero
end

local function draw()
	local mark = picked and Prestige.ById[picked]
	win.title.Text = ('Prestige %d  <font size="16" face="BuilderSans" color="#%s">%s</font>'):format(info.next, COL.dim:ToHex(), info.className or "")
	refs.pick.Visible = not confirming
	refs.confirm.Visible = confirming
	if confirming and mark then
		refs.confirm.Text = ("End this run and take the <b>%s</b>?\n%s, for good."):format(mark.Name, mark.Text)
		UIKit.setButton(refs.go, { text = "End the run and prestige", on = true })
		return
	end
	local _, marks = PrestigeUI.of(classIdOf(info.className))
	win:redraw(function()
		UIKit.clear(refs.cards)
		for i, m in Prestige.Marks do
			local card = UIKit.card(refs.cards, { Name = "Mark_" .. m.Id, LayoutOrder = i, Size = UDim2.new(1 / #Prestige.Marks, -8, 1, 0) }, true)
			UIKit.glyph(card, m.Icon, COL.gold, 36, UDim2.new(0.5, 0, 0, 14), Vector2.new(0.5, 0))
			UIKit.text(card, m.Name, "head", { TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(6, 58), Size = UDim2.new(1, -12, 0, 24) })
			UIKit.text(card, m.Text, "small", {
				TextColor3 = COL.text, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(10, 84), Size = UDim2.new(1, -20, 0, 40),
			})
			local held = marks[m.Id] or 0
			UIKit.text(card, held > 0 and ("You hold %d"):format(held) or "None held yet", "small", {
				TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, 6, 1, -28), Size = UDim2.new(1, -12, 0, 20),
			})
			UIKit.mark(card, picked == m.Id and COL.gold or nil)
			card.Activated:Connect(function()
				picked = m.Id
				draw()
			end)
		end
	end)
	UIKit.setButton(refs.go, { text = mark and "Take the " .. mark.Name or "Pick a Mark", on = mark ~= nil })
end

function PrestigeUI.Close()
	if win then win:close() end
end

local build: () -> ()

function PrestigeUI.Open(d: any, onChoice: (string) -> ())
	if not win then build() end
	info, send = d, onChoice
	picked, confirming = nil, false
	win:open()
	draw()
end

-- the button (or the reason there is none) for a screen that offers prestige
function PrestigeUI.slot(parent: Instance, d: any, pos: UDim2, size: UDim2, onChoice: (string) -> ())
	if not d then return end
	if d.ready then
		local b = UIKit.button(parent, ("Prestige %d…"):format(d.next), "quiet", size, pos, function() PrestigeUI.Open(d, onChoice) end)
		b.Name = "Prestige"
		UIKit.setButton(b, { color = COL.gold })
	elseif d.why then
		UIKit.text(parent, "Prestige: " .. d.why, "small", { Name = "Prestige", TextXAlignment = Enum.TextXAlignment.Center, Position = pos, Size = size })
	end
end

function PrestigeUI.Init(shared: any)
	S = shared
end

-- few runs ever get here: built when the panel is first opened
function build()
	win = UIKit.window({ parent = S.gui, name = "PrestigeOverlay", title = "Prestige", w = 720, h = 480, z = 45 })
	refs.pick = UIKit.create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -64), Parent = win.body })
	UIKit.text(refs.pick, ("The run ends here and pays its Echoes. Your gear, Echoes, Soul Shards and purchases stay. "
		.. "In return this hero keeps one Mark for good, and their foes grow about %s tougher with each rank."):format(percent(Prestige.FOE_HEALTH + Prestige.FOE_DAMAGE)),
		"body", { TextWrapped = true, Size = UDim2.new(1, 0, 0, 62) })
	UIKit.text(refs.pick, "Daily runs and Descent Key runs don't count.", "small", { Position = UDim2.fromOffset(0, 64), Size = UDim2.new(1, 0, 0, 20) })
	refs.cards = UIKit.create("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(4, 94), Size = UDim2.new(1, 0, 1, -98), Parent = refs.pick }, { UIKit.list(12, true) })
	refs.confirm = UIKit.text(win.body, "", "head", {
		Font = Theme.Fonts.Regular, TextWrapped = true, RichText = true, Visible = false, TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center, Size = UDim2.new(1, 0, 1, -64),
	})
	refs.back = UIKit.button(win.body, "Back", "quiet", UDim2.new(0.34, 0, 0, 52), UDim2.new(0, 0, 1, -52), function()
		if confirming then
			confirming = false
			draw()
		else
			win:close()
		end
	end)
	refs.back.Name = "Back"
	refs.go = UIKit.button(win.body, "Pick a Mark", "primary", UDim2.new(0.66, -12, 0, 52), UDim2.new(0.34, 12, 1, -52), function()
		if not picked then return end
		if not confirming then
			confirming = true
			draw()
			return
		end
		local choice, take = "prestige:" .. picked, send
		win:close()
		if take then take(choice) end
	end)
	refs.go.Name = "Go"
end

return PrestigeUI
