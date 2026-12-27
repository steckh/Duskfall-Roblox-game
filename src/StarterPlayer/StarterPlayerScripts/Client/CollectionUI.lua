-- CollectionUI: things collected, not worn for power.
--   Wardrobe  looks only: slash colours, auras, trails, on a turning hero
--   Codex     every foe, weapon, boon and piece of gear met so far; tap an
--             entry to read about it

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local RunService = game:GetService("RunService")
local Net = require(ReplicatedStorage.Shared.Net)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Codex = require(ReplicatedStorage.Shared.Codex)
local Cosmetics = require(ReplicatedStorage.Shared.Cosmetics)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local Feats = require(ReplicatedStorage.Shared.Feats)
local Gear = require(ReplicatedStorage.Shared.Gear)
local Mastery = require(ReplicatedStorage.Shared.Mastery)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local Util = require(ReplicatedStorage.Shared.Util)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local IconFactory = require(script.Parent.IconFactory)
local UIKit = require(script.Parent.UIKit)

local CollectionUI = {}
local player = Players.LocalPlayer
local COL = Theme.UI
local create, corner = UIKit.create, UIKit.corner

local S: any -- shared with the other screens, see UIController
local wardrobe: any, codex: any
local refs: { [string]: any } = {}

-- ===== the Wardrobe =====

local kind = "Slash"
local EYE = CFrame.lookAt(Vector3.new(-1.8, 1, -14.5), Vector3.new(0, -0.2, 0)) -- the hero faces -Z: in front, a little to one side
local LIGHT = Vector3.new(-0.6, -1, -0.8)
local shownChar: Model? = nil -- the character the preview was copied from,
local shownKey = "" -- and what they looked like then
local spin: RBXScriptConnection? = nil -- runs only while the window is up

-- Everything that changes how the hero looks: what the server says they wear,
-- how much of it has loaded, and whether they were caught mid-stride.
local function lookKey(char: Model): string
	local parts = {}
	for name, v in char:GetAttributes() do table.insert(parts, name .. "=" .. tostring(v)) end
	table.sort(parts)
	local hum = char:FindFirstChildOfClass("Humanoid")
	table.insert(parts, tostring(#char:GetDescendants()))
	table.insert(parts, tostring(hum ~= nil and hum.MoveDirection.Magnitude > 0))
	return table.concat(parts, ";")
end

-- copy the live hero (armour, weapon, aura shell) into the preview
local function refreshPreview()
	local char = player.Character
	if not wardrobe.isOpen or not char then return end
	-- another tab or a sync with nothing new keeps the copy there is
	local key = lookKey(char)
	if refs.model and shownChar == char and shownKey == key then return end
	char.Archivable = true
	local ok, m = pcall(function() return char:Clone() end)
	if not ok or not m then return end
	if refs.model then refs.model:Destroy() end
	shownChar, shownKey = char, key
	for _, d in m:GetDescendants() do
		if d:IsA("BaseScript") or d:IsA("Sound") or d:IsA("ForceField") or d:IsA("BillboardGui") then d:Destroy() end
	end
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then p.Anchored = true; p.CanCollide = false end
	end
	local hum = m:FindFirstChildOfClass("Humanoid")
	if hum then hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end
	if m.PrimaryPart == nil then m.PrimaryPart = m:FindFirstChild("HumanoidRootPart") :: BasePart? end
	m:PivotTo(CFrame.new())
	m.Parent = refs.vp
	refs.model = m
end

-- The camera and the light go round the hero, which looks just like the hero
-- turning and moves two things a frame instead of every part of the model.
local function turn()
	local back = CFrame.Angles(0, -math.sin(os.clock() * 0.6) * 0.7, 0)
	refs.cam.CFrame = back * EYE
	refs.vp.LightDirection = back * LIGHT
end

-- the copy lives only as long as the window can be seen
local function wardrobeShown()
	if wardrobe.overlay.Visible then
		if not spin then spin = RunService.RenderStepped:Connect(turn) end
		return
	end
	if spin then spin:Disconnect() end
	if refs.model then refs.model:Destroy() end
	spin, refs.model, shownChar = nil, nil, nil
end

local function lookCard(i: number, id: string, owned: { [string]: boolean }, worn: boolean, passes: { [string]: number })
	local it = Cosmetics.ITEMS[id]
	local card = UIKit.card(refs.looks, { Name = "Look_" .. id, LayoutOrder = i })
	-- a swatch of the look's colours, outlined so dark looks still read
	create("Frame", {
		BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Position = UDim2.fromOffset(12, 12), Size = UDim2.new(1, -24, 0, 12), Parent = card,
	}, { corner(6), create("UIGradient", { Color = Cosmetics.sequence(it) }), create("UIStroke", { Color = COL.text, Transparency = 0.75 }) })
	UIKit.text(card, it.Name, "head", { TextSize = 16, Position = UDim2.fromOffset(12, 30), Size = UDim2.new(1, -24, 0, 22) })
	UIKit.text(card, it.Blurb, "small", { TextWrapped = true, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(12, 53), Size = UDim2.new(1, -24, 0, 34) })
	local text, on, color, action = "", false, nil, nil
	if worn then
		text = "Equipped"
	elseif owned[id] then
		text, on = "Equip", true
		action = function() Net:Get(Net.Names.CosmeticAction):FireServer("equip", id) end
	elseif it.Echoes then
		text, on = UIKit.price("Buy", it.Echoes, S.profile.echoes or 0, "◈")
		color = COL.echo
		action = function() Net:Get(Net.Names.CosmeticAction):FireServer("buy", id) end
	elseif it.Floor then
		text = ("Reach floor %d"):format(it.Floor)
	elseif it.Rank then
		text = Mastery.RANKS[it.Rank].Name .. ": any weapon"
	else
		local passId = passes[id] or 0
		text = "Coming soon"
		if passId ~= 0 then
			text, on, color = it.Supporter and "Supporter pass" or "Get with Robux", true, COL.gold
			action = function() MarketplaceService:PromptGamePassPurchase(player, passId) end
		end
	end
	local b = UIKit.button(card, text, "quiet", UDim2.new(1, -24, 0, UIKit.TOUCH), UDim2.new(0, 12, 1, -UIKit.TOUCH - 10), action)
	b.Name = "Get_" .. id
	b.TextSize = 15
	UIKit.setButton(b, { on = on, color = color })
	if worn then
		UIKit.mark(card, COL.gold)
	elseif color == COL.gold then
		UIKit.passPrice(passes[id], function(price)
			if b.Parent then b.Text = ("%s  ·  %s %d"):format(it.Supporter and "Supporter" or "Get", UIKit.ROBUX, price) end
		end)
	end
end

local function drawLooks()
	local data = S.profile.cosmetics or { owned = {}, equip = {}, passes = {} }
	wardrobe:money("Echoes", "◈ " .. Util.abbreviate(S.profile.echoes or 0), COL.echo)
	refs.setKind(kind)
	wardrobe:redraw(function()
		UIKit.clear(refs.looks)
		for i, id in Cosmetics.ORDER[kind] do
			lookCard(i, id, data.owned or {}, (data.equip or {})[kind] == id, data.passes or {})
		end
	end)
	-- now, and again once a newly equipped look has been put on the hero
	refreshPreview()
	task.delay(0.8, refreshPreview)
end

local function buildWardrobe()
	wardrobe = UIKit.window({ parent = S.gui, name = "WardrobeOverlay", title = "Wardrobe", w = 1040, h = 640 })
	local tabs = {}
	for _, k in Cosmetics.KINDS do table.insert(tabs, { k, Cosmetics.KIND_NAME[k] }) end
	refs.setKind = UIKit.tabs(wardrobe.body, UDim2.new(), UDim2.new(1, -330, 0, UIKit.TOUCH), tabs, function(k)
		kind = k
		drawLooks()
	end)
	refs.looks = UIKit.grid(wardrobe.body, UDim2.fromOffset(0, UIKit.TOUCH + 4), UDim2.new(1, -330, 1, -UIKit.TOUCH - 4), 186, 156)
	refs.vp = create("ViewportFrame", {
		Name = "Preview", BackgroundTransparency = 1, Position = UDim2.new(1, -314, 0, 0), Size = UDim2.new(0, 314, 1, -26),
		Ambient = Color3.fromRGB(170, 160, 168), LightColor = Color3.fromRGB(255, 238, 215), LightDirection = LIGHT, Parent = wardrobe.body,
	})
	local cam = Instance.new("Camera")
	cam.FieldOfView = 30
	cam.CFrame = EYE
	cam.Parent = refs.vp
	refs.cam = cam
	refs.vp.CurrentCamera = cam
	UIKit.text(wardrobe.body, "Looks only. They never change your power.", "small", {
		TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(1, -314, 1, -22), Size = UDim2.fromOffset(314, 20),
	})
	wardrobe.overlay:GetPropertyChangedSignal("Visible"):Connect(wardrobeShown)
end

function CollectionUI.ShowWardrobe(to: string?)
	if not S.profile then return end
	if not wardrobe then buildWardrobe() end
	kind = to or kind
	wardrobe:open()
	drawLooks()
end

-- ===== the Codex =====

local tab = "Foes"
local entries: { any } = {}
local open = 1 -- the entry being read
local cards: { any } = {}
local UNKNOWN = Color3.fromRGB(70, 64, 76)

local TYPE_WORD = { Melee = "melee", Ranged = "ranged", AoE = "area" }
-- icon for a foe, by its special move
local FOE_GLYPH = {
	charge = "dash", leap = "wing", stomp = "hammer", fan = "arrows", blink = "ghost", summon = "skull", split = "drop",
	bomb = "bomb", lob = "hammer", boulder = "hammer", shockwave = "hammer", burrow = "drop", erupt = "arrows",
	guard = "shield", barrier = "shield", rally = "star", hook = "claw", ambush = "chest", mend = "flask",
	thrust = "sword", combo = "sword", onslaught = "sword", riftstrike = "ghost", stalk = "claw", mirror = "ghost",
	roll = "dash", beam = "eye", latch = "fang", breath = "burst", trail = "drop", spores = "drop",
}

local function rgb(c: Color3, text: string): string
	return ('<font color="#%s">%s</font>'):format(c:ToHex(), text)
end

-- each tab's entries: { found, name, tag, color, icon, rarity, lines, hint }
local LIST: { [string]: (any) -> { any } } = {}

function LIST.Foes(book: any): { any }
	local out = {}
	for _, id in Codex.FOE_ORDER do
		local e = Enemies[id]
		if not e then continue end
		local kills = (book.foes or {})[id] or 0
		local stars = Codex.stars(kills)
		table.insert(out, {
			found = kills > 0, name = e.Name, tag = kills > 0 and Util.abbreviate(kills) .. " slain" or (e.IsBoss and "Boss" or "Foe"),
			color = e.IsBoss and COL.gold or e.Color, icon = e.IsBoss and "crown" or FOE_GLYPH[e.Behavior or ""] or (e.Ranged and "orb") or "fang",
			rarity = e.IsBoss and "Legendary" or "Common",
			lines = { rgb(COL.gold, string.rep("★", stars) .. string.rep("☆", #Codex.MASTERY_KILLS - stars)), Codex.FOE_LORE[id] or "" },
			hint = "Not yet met in the deep.",
		})
	end
	return out
end

function LIST.Arsenal(book: any): { any }
	local ids = {}
	for id, w in Weapons do
		if type(w) == "table" and w.Id then table.insert(ids, id) end
	end
	table.sort(ids, function(a, b)
		local wa, wb = Weapons[a], Weapons[b]
		if (wa.Relic == true) ~= (wb.Relic == true) then return wb.Relic == true end
		local ra, rb = Weapons.rank(a), Weapons.rank(b)
		if ra ~= rb then return ra < rb end
		return wa.Name < wb.Name
	end)
	local out = {}
	for _, id in ids do
		local w = Weapons[id]
		local color = Util.rarityColor(w.Rarity)
		local lines = { Weapons.statLine(id) }
		local tr, aura, sig = Weapons.traitOf(id), Weapons.auraOf(id), Weapons.signatureOf(id)
		if tr then table.insert(lines, rgb(tr.Color, "<b>" .. tr.Name .. "</b>") .. "  " .. Weapons.traitOnlyText(tr)) end
		if aura then table.insert(lines, rgb(aura.Color, "<b>" .. aura.Name .. "</b>") .. " aura  " .. aura.Text) end
		if sig then table.insert(lines, rgb(COL.gold, "<b>" .. sig.Name .. "</b>") .. "  " .. sig.Text) end
		-- a relic's description repeats its signature after its name
		local about = w.Description or ""
		local at = sig and about:find("  " .. sig.Name .. ":", 1, true)
		table.insert(lines, at and about:sub(1, at - 1) or about)
		table.insert(out, {
			found = (book.weapons or {})[id] == true, name = w.Name, tag = w.Rarity .. (w.Relic and " relic" or " " .. Weapons.familyOf(id):lower()), color = color,
			icon = IconFactory.forItem({ kind = "weapon", family = Weapons.familyOf(id), weaponType = w.Type }), rarity = w.Rarity, lines = lines,
			hint = w.Relic and "A unique relic. A boss may drop it, rarely, or a weapon may grow into it." or ("A %s weapon, still out there."):format(TYPE_WORD[w.Type] or w.Type),
		})
	end
	return out
end

-- how well each kind of weapon is known (Shared/Mastery)
function LIST.Mastery(): { any }
	local out = {}
	local book = (S.profile and S.profile.mastery) or {}
	for _, family in Mastery.ORDER do
		local kills = tonumber(book[family]) or 0
		local rank = Mastery.rank(kills)
		local at, up = Mastery.RANKS[rank], Mastery.RANKS[rank + 1]
		local shines = {}
		for i, r in Mastery.RANKS do
			local names = {}
			for _, id in Cosmetics.ORDER.Shine do
				if Cosmetics.ITEMS[id].Rank == i then table.insert(names, Cosmetics.ITEMS[id].Name) end
			end
			table.insert(shines, (rank >= i and rgb(r.Color, "<b>" .. r.Name .. "</b>") or r.Name) .. (", %d foes: %s"):format(r.Kills, table.concat(names, " and ")))
		end
		table.insert(out, {
			found = true, done = rank == #Mastery.RANKS, name = Mastery.NAME[family], tag = up and ("%s / %s to %s"):format(Util.abbreviate(kills), Util.abbreviate(up.Kills), up.Name) or "Master",
			color = at and at.Color or Color3.fromRGB(170, 164, 176), icon = IconFactory.forItem({ kind = "weapon", family = family }),
			rarity = ({ "Uncommon", "Rare", "Legendary" })[rank] or "Common",
			lines = {
				("%d foes felled with one in hand. A boss counts for %d."):format(kills, Mastery.BOSS), table.concat(shines, "\n"),
				"Shines are worn from the Wardrobe and show on every kind of weapon that has their rank. Looks only.",
			},
			hint = "",
		})
	end
	return out
end

-- what can be done once, and the title it earns (Shared/Feats)
function LIST.Feats(): { any }
	local out = {}
	local book = S.profile and S.profile.feats or { done = {}, n = {} }
	for _, f in Feats.LIST do
		local has = book.done[f.Id] == true
		local worn = has and book.title == f.Id
		local n = tonumber(book.n[f.Id]) or 0
		local color = Feats.color(f)
		table.insert(out, {
			found = true, done = has, name = f.Name, tag = worn and "Worn" or has and f.Title or f.Of and ("%d / %d"):format(n, f.Of) or f.Group,
			color = has and color or UNKNOWN, icon = f.Icon, rarity = has and "Legendary" or "Common",
			lines = { f.Text .. (f.Of and not has and ("\nSo far: %d of %d."):format(n, f.Of) or ""), "Title: " .. rgb(color, "<b>" .. f.Title .. "</b>"),
				has and "" or "A title is worn behind your name, for everyone to see." },
			action = has and { text = worn and "Take it off" or "Wear this title", run = function()
				Net:Get(Net.Names.FeatTitle):FireServer(worn and "" or f.Id)
			end } or nil,
			hint = "",
		})
	end
	return out
end

-- the last runs (ChronicleService): asked for when the page is opened
local chronicle: any = nil

local function span(secs: number): string
	return secs >= 3600 and ("%dh %02dm"):format(secs // 3600, secs % 3600 // 60) or ("%dm %02ds"):format(secs // 60, secs % 60)
end
local function ago(secs: number): string
	if secs < 3600 then return "just now" end
	local n, word = secs // 86400, "day"
	if n < 1 then n, word = secs // 3600, "hour" end
	return ("%d %s%s ago"):format(n, word, n == 1 and "" or "s")
end
local MODE = { daily = "Daily Descent", weekly = "Weekly Descent", rush = "Boss Rush" }

function LIST.Runs(): { any }
	local out = {}
	local c = chronicle
	if not c or #c.runs == 0 then
		return { { found = true, done = false, name = c and "Nothing written yet" or "Turning the pages", tag = "", color = UNKNOWN, icon = "scroll", rarity = "Common",
			lines = { c and "Your runs are written down here when they end: how deep, with what, and who stopped you." or "" }, hint = "" } }
	end
	local function hero(id: string): string return Classes[id] and Classes[id].Name or "Hero" end
	-- everything so far
	local deep = {}
	for id, floor in c.deep do table.insert(deep, { id = id, floor = floor }) end
	table.sort(deep, function(a, b) return a.floor > b.floor or a.floor == b.floor and a.id < b.id end)
	for i, d in deep do deep[i] = ("%s: floor %d"):format(hero(d.id), d.floor) end
	local foe, times = nil, 0
	for id, n in c.slain do
		if n > times then foe, times = id, n end
	end
	local worst = foe and Enemies[foe]
	table.insert(out, {
		found = true, done = false, name = "All your runs", tag = ("%d so far"):format(c.count), color = COL.gold, icon = "book", rarity = "Legendary",
		lines = {
			("%d foes felled in %s of descending."):format(c.kills, span(c.time)),
			worst and ("Most often slain by <b>%s</b>: %d time%s."):format(worst.Name or foe, times, times == 1 and "" or "s") or "",
			#deep > 0 and "<b>Deepest with each hero</b>\n" .. table.concat(deep, "\n") or "",
		}, hint = "",
	})
	for _, r in c.runs do
		local good = r.won or r.reason == "victory" or r.reason == "rush"
		local how = r.reason == "victory" and "Walked out into the light" or r.reason == "rush" and "Every boss beaten" or r.reason == "prestige" and "Given up for a prestige rank"
			or r.reason == "abandoned" and "Turned back" or r.by and "Slain by " .. Util.foe(r.by) or "Fell"
		if r.won and r.reason ~= "victory" then how ..= ", after the dawn" end
		local names = {}
		for id, n in r.boons or {} do
			local up = Upgrades[id]
			if type(up) == "table" and up.Name then table.insert(names, { up.Name .. (n > 1 and (" ×%d"):format(n) or ""), Upgrades.rarityRank(up.Rarity) }) end
		end
		table.sort(names, function(a, b) return a[2] > b[2] or a[2] == b[2] and a[1] < b[1] end)
		for i, n in names do names[i] = n[1] end
		local w = r.weapon and Weapons[r.weapon]
		local extra = {}
		if MODE[r.mode] then table.insert(extra, MODE[r.mode]) end
		if r.coop then table.insert(extra, "With friends") end
		if r.heat then table.insert(extra, ("%d Heat"):format(r.heat)) end
		if not r.mode and r.seed then table.insert(extra, ("Seed %s"):format(tostring(r.seed))) end
		table.insert(out, {
			found = true, done = false, name = ("%s, floor %d"):format(hero(r.class), r.floor), tag = how, color = good and COL.good or COL.bad,
			icon = good and "star" or r.reason == "prestige" and "crown" or r.reason == "abandoned" and "boot" or "skull", rarity = good and "Legendary" or "Common",
			lines = {
				ago(math.max(0, c.now - r.at)):gsub("^%l", string.upper) .. (#extra > 0 and ". " .. table.concat(extra, ". ") .. "." or "."),
				("Level %d, %d foes felled in %s. %s gold, %s Echoes."):format(r.level or 1, r.kills or 0, span(r.time or 0), Util.abbreviate(r.gold or 0), Util.abbreviate(r.echoes or 0)),
				w and "In hand: <b>" .. w.Name .. "</b>" or "",
				#names > 0 and "<b>Boons</b>\n" .. table.concat(names, "\n") or "No boons taken.",
			}, hint = "",
		})
	end
	return out
end

function LIST.Boons(book: any): { any }
	local ids = {}
	for id, u in Upgrades do
		if type(u) == "table" and u.Id and not u.Filler then table.insert(ids, id) end
	end
	-- by set (legendaries last), then Common to Epic within a set
	table.sort(ids, function(a, b)
		local ta, tb = Upgrades.tagOf(a) or "~", Upgrades.tagOf(b) or "~"
		if ta ~= tb then return ta < tb end
		local ra, rb = Upgrades.rarityRank(Upgrades[a].Rarity), Upgrades.rarityRank(Upgrades[b].Rarity)
		if ra ~= rb then return ra < rb end
		return Upgrades[a].Name < Upgrades[b].Name
	end)
	local out = {}
	for _, id in ids do
		local u = Upgrades[id]
		local tag = Upgrades.tagOf(id)
		local set = Upgrades.Sets[tag or ""]
		local color = set and set.Color or COL.gold
		table.insert(out, {
			found = (book.boons or {})[id] == true, name = u.Name, tag = set and ("%s, %s"):format(tag, u.Rarity:lower()) or u.Bond and "Bond" or "Legendary", color = color,
			icon = u.Icon or "question", rarity = u.Rarity,
			lines = { u.Description, set and rgb(color, ("<b>%s</b>, the full set"):format(set.Name)) .. "  " .. set.Description or u.Bond and "A bond between two friends. One a run." or "In no set." },
			hint = u.Bond and "A bond: offered only in a party." or "A boon you have not taken yet.",
		})
	end
	return out
end

function LIST.Gear(book: any): { any }
	local out = {}
	local legendary = Util.rarityColor("Legendary")
	for _, uid in Gear.UNIQUE_ORDER do
		local u = Gear.UNIQUES[uid]
		local base = Gear.BASES[u.Base]
		local stats = {}
		for _, st in Gear.statsOf({ base = u.Base, rarity = "Legendary", plus = 0, unique = uid, affixes = {} }) do
			table.insert(stats, Gear.describe(st.s, st.v))
		end
		table.insert(out, {
			found = (book.uniques or {})[uid] == true, name = u.Name, tag = "Unique " .. base.Slot:lower(), color = legendary, icon = IconFactory.SLOT[base.Slot] or "gem",
			rarity = "Legendary", lines = { table.concat(stats, "\n"), "<i>" .. u.Lore .. "</i>" }, hint = "A unique piece. Only the deep knows where it lies.",
		})
	end
	for _, sid in Gear.SET_ORDER do
		local set = Gear.SETS[sid]
		table.insert(out, {
			found = (book.sets or {})[sid] == true, name = set.Name, tag = "Armor set", color = set.Color, icon = "plate", rarity = "Epic",
			lines = { "2 pieces: " .. set.TwoText, "4 pieces: " .. set.FourText }, hint = "An armor set. Its pieces drop as Epic or Legendary.",
		})
	end
	local bases = {}
	for id in Gear.BASES do table.insert(bases, id) end
	table.sort(bases, function(a, b)
		local ba, bb = Gear.BASES[a], Gear.BASES[b]
		if ba.Slot ~= bb.Slot then return (table.find(Gear.SLOTS, ba.Slot) or 0) < (table.find(Gear.SLOTS, bb.Slot) or 0) end
		return ba.Name < bb.Name
	end)
	for _, id in bases do
		local b = Gear.BASES[id]
		table.insert(out, {
			found = (book.gear or {})[id] == true, name = b.Name, tag = b.Slot, color = Color3.fromRGB(200, 180, 150), icon = IconFactory.SLOT[b.Slot] or "gem",
			rarity = "Common", lines = { "Always carries " .. Gear.STATS[b.Main].name .. "." }, hint = "A piece of gear you have not found yet.",
		})
	end
	return out
end

local function read(i: number)
	if cards[open] then UIKit.mark(cards[open], nil) end
	open = i
	local e = entries[i]
	UIKit.clear(refs.page)
	if not e then return end
	if cards[i] then UIKit.mark(cards[i], COL.gold) end
	UIKit.para(refs.page, e.found and e.name or "Undiscovered", "title", 1, e.found and COL.text or COL.dim)
	UIKit.para(refs.page, e.tag, "small", 2, e.found and e.color or COL.dim)
	if not e.found then
		UIKit.para(refs.page, e.hint, "body", 3, COL.dim)
		return
	end
	for n, line in e.lines do
		if line ~= "" then UIKit.para(refs.page, line, "body", 2 + n) end
	end
	if e.action then
		local b = UIKit.button(refs.page, e.action.text, "primary", UDim2.new(1, 0, 0, UIKit.TOUCH + 4), nil, e.action.run)
		b.Name, b.LayoutOrder = "Do", 90
	end
end

local buildCodex: () -> ()

function CollectionUI.ShowCodex(to: string?)
	if not codex then buildCodex() end
	local changed = to ~= nil and to ~= tab
	if to and LIST[to] then tab = to end
	if tab == "Runs" and (to or not codex.isOpen) then Net:Get(Net.Names.Chronicle):FireServer() end
	refs.setTab(tab)
	entries = LIST[tab]((S.profile and S.profile.codex) or {})
	if changed or not entries[open] then open = 1 end
	UIKit.clear(refs.entries)
	cards = {}
	local found = 0
	for i, e in entries do
		if e.done or e.done == nil and e.found then found += 1 end
		-- undiscovered entries keep a dark silhouette of their icon
		cards[i] = UIKit.row(refs.entries, {
			name = "Entry_" .. i, order = i, h = 56, icon = e.icon, iconColor = e.found and e.color or UNKNOWN, rarity = e.found and e.rarity or "Common", dim = not e.found,
			title = e.found and e.name or "? ? ?", titleColor = e.found and COL.text or COL.dim, sub = e.tag, faint = not e.found,
			onClick = function() read(i) end,
		})
	end
	codex:money("Found", tab == "Runs" and "The last 20 are kept" or (tab == "Mastery" and "%d / %d mastered" or tab == "Feats" and "%d / %d done" or "%d / %d found"):format(found, #entries), COL.dim)
	if changed or not codex.isOpen then refs.entries.CanvasPosition = Vector2.zero end
	codex:open()
	read(open)
end

function buildCodex()
	codex = UIKit.window({ parent = S.gui, name = "CodexOverlay", title = "Codex", w = 1000, h = 640 })
	refs.setTab = UIKit.tabs(codex.body, UDim2.new(), UDim2.new(1, 0, 0, UIKit.TOUCH), { { "Foes", "Foes" }, { "Arsenal", "Weapons" }, { "Mastery", "Mastery" }, { "Feats", "Feats" }, { "Boons", "Boons" }, { "Gear", "Gear" }, { "Runs", "Runs" } },
		function(id) CollectionUI.ShowCodex(id) end)
	refs.entries = UIKit.grid(codex.body, UDim2.fromOffset(0, UIKit.TOUCH + 4), UDim2.new(1, -334, 1, -UIKit.TOUCH - 4), 250, 56, 8)
	local page = UIKit.page(codex.body, { Position = UDim2.new(1, -320, 0, UIKit.TOUCH + 4), Size = UDim2.new(0, 320, 1, -UIKit.TOUCH - 4) })
	refs.page = UIKit.scroll(page, UDim2.new(), UDim2.fromScale(1, 1), UIKit.list(12))
	-- a hundred rows and more, made afresh by every ShowCodex: not kept for the run
	codex.overlay:GetPropertyChangedSignal("Visible"):Connect(function()
		if codex.overlay.Visible then return end
		UIKit.clear(refs.entries)
		cards = {}
	end)
end

-- ===== both =====
-- Each window is built the first time it is asked for.

function CollectionUI.Refresh()
	if wardrobe and wardrobe.isOpen then drawLooks() end
	if codex and codex.isOpen and tab == "Feats" then CollectionUI.ShowCodex() end
end

function CollectionUI.CloseAll()
	if wardrobe then wardrobe:close(true) end
	if codex then codex:close(true) end
end

function CollectionUI.Init(shared: any)
	S = shared
	Net:Get(Net.Names.Chronicle).OnClientEvent:Connect(function(d)
		if type(d) ~= "table" or type(d.runs) ~= "table" then return end
		chronicle = d
		if codex and codex.isOpen and tab == "Runs" then CollectionUI.ShowCodex() end
	end)
end

return CollectionUI
