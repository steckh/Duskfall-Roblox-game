-- GearUI: what a hero wears and what they start with.
--   Gear    slots on the left, the stash or the Smith's wares in the middle,
--           the picked piece on the right, compared with the one worn there
--   Armory  every weapon a hero owns, compared with the one they start with
-- One filled button each (Wear or Buy, Equip); the rest is quiet.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local Net = require(ReplicatedStorage.Shared.Net)
local Gear = require(ReplicatedStorage.Shared.Gear)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Util = require(ReplicatedStorage.Shared.Util)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local IconFactory = require(script.Parent.IconFactory)
local UIKit = require(script.Parent.UIKit)

local GearUI = {}
local player = Players.LocalPlayer
local COL = Theme.UI
local create = UIKit.create

local S: any -- shared with the other screens, see UIController
local gear: any, armory: any
local refs: { [string]: any } = {}

local function rgb(c: Color3, text: string): string
	return ('<font color="#%s">%s</font>'):format(c:ToHex(), text)
end

-- ===== Gear =====

local mode = "stash" -- or "wares"
local slot: string? = nil -- only show pieces for this slot
local selected: string? = nil -- the piece on the right
local confirmSpares = false -- "Salvage spares" was tapped once
local confirmSalvage: string? = nil -- the piece whose Salvage was tapped once
local itemCards: { [string]: any } = {} -- the rows of the middle list, by piece
local drawGear: () -> ()
local drawPiece: (string) -> ()

local function data(): any
	return (S.profile and S.profile.gear) or {}
end
local function find(list: { any }?, id: string?): any
	for _, it in list or {} do
		if it.id == id then return it end
	end
	return nil
end
local function wornBy(classId: string): { [string]: string }
	return (data().equip and data().equip[classId]) or {}
end
local function act(...)
	Net:Get(Net.Names.GearAction):FireServer(...)
end

local function colorOf(item: any): (Color3, string)
	local rarity = item.unique and "Legendary" or item.rarity
	return Util.rarityColor(rarity), rarity
end

-- how each stat would change if `item` took the place of `worn`
local function changes(item: any, worn: any): { string }
	local v: { [string]: number } = {}
	for _, st in Gear.statsOf(item) do v[st.s] = (v[st.s] or 0) + st.v end
	for _, st in Gear.statsOf(worn) do v[st.s] = (v[st.s] or 0) - st.v end
	local out = {}
	for _, key in Gear.STAT_ORDER do
		local d = v[key]
		if d and math.abs(d) > 0.0005 then
			local text = Gear.describe(key, math.abs(d))
			-- a loss reads with the opposite sign
			if d < 0 then text = (text:sub(1, 1) == "-" and "+" or "-") .. text:sub(2) end
			table.insert(out, rgb(d > 0 and COL.good or COL.bad, text))
		end
	end
	return out
end

local heroesKey = ""
local function drawHeroes(classId: string)
	local items = {}
	for _, c in S.profile.classes or {} do
		if c.unlocked then
			table.insert(items, { c.id, c.name })
		elseif c.robuxGated and (c.robuxId or 0) ~= 0 then
			-- a Robux hero shows here too, one tap from the purchase prompt
			table.insert(items, { c.id, UIKit.ROBUX .. " " .. c.name })
		end
	end
	-- only rebuilt when the roster changes, so a scrolled row stays put
	local key = ""
	for _, it in items do key ..= it[2] .. "/" end
	if key == heroesKey then
		refs.setHero(classId)
		return
	end
	heroesKey = key
	if refs.heroes then refs.heroes:Destroy() end
	refs.heroes = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, UIKit.TOUCH), Parent = gear.body })
	refs.setHero = UIKit.tabs(refs.heroes, UDim2.new(), UDim2.fromScale(1, 1), items, function(id)
		local c = S.class(id)
		if not c then return end
		if not c.unlocked then
			MarketplaceService:PromptGamePassPurchase(player, c.robuxId)
			return
		end
		slot, selected, confirmSalvage = nil, nil, nil
		-- picking a hero here makes it the active hero too, so the character
		-- (weapon, outfit) changes along with the loadout shown
		if S.hero ~= id then
			S.hero = id
			Net:Get(Net.Names.SelectHero):FireServer(id)
			S.heroChanged()
		end
		drawGear()
	end)
	refs.setHero(classId)
end

local function drawSlots(classId: string)
	UIKit.clear(refs.slots)
	local worn = wornBy(classId)
	local wornItems = {}
	for i, s in Gear.SLOTS do
		local item = find(data().stash, worn[s])
		if item then table.insert(wornItems, item) end
		local color, rarity = COL.dim, "Common"
		if item then color, rarity = colorOf(item) end
		UIKit.row(refs.slots, {
			name = "Slot_" .. s, order = i, h = 54, icon = IconFactory.SLOT[s] or "gem", iconColor = color, rarity = rarity, dim = not item,
			title = item and Gear.nameOf(item) or "Empty", titleColor = item and COL.text or COL.dim, sub = s, faint = not item,
			mark = slot == s and COL.gold or nil,
			onClick = function()
				-- a slot narrows the list to its own pieces; again shows all
				slot = slot ~= s and s or nil
				if item and slot and mode == "stash" then selected = item.id end
				confirmSalvage = nil
				drawGear()
			end,
		})
	end
	local totals, sets = Gear.totals(wornItems)
	local lines = {}
	for _, key in Gear.STAT_ORDER do
		if totals[key] and totals[key] > 0 then table.insert(lines, Gear.describe(key, totals[key])) end
	end
	for _, id in Gear.SET_ORDER do
		if sets[id] then table.insert(lines, rgb(Gear.SETS[id].Color, ("%s set %d/4"):format(Gear.SETS[id].Name, sets[id]))) end
	end
	UIKit.para(refs.slots, #lines > 0 and "All together\n" .. table.concat(lines, "\n") or "Worn pieces add up here.", "small", 20, COL.dim)
end

local function drawList(classId: string)
	UIKit.clear(refs.list)
	itemCards = {}
	local wares = mode == "wares"
	local shown = {}
	for _, it in (wares and data().wares or data().stash) or {} do
		local base = Gear.BASES[it.base]
		if base and (not slot or base.Slot == slot) then table.insert(shown, it) end
	end
	table.sort(shown, function(a, b)
		if wares then return a.id < b.id end
		local ra, rb = Gear.RANK[a.rarity] or 1, Gear.RANK[b.rarity] or 1
		if ra ~= rb then return ra > rb end
		if (a.plus or 0) ~= (b.plus or 0) then return (a.plus or 0) > (b.plus or 0) end
		return a.id > b.id
	end)
	local wearer = {}
	for cid, loadout in data().equip or {} do
		for _, id in loadout do wearer[id] = cid end
	end
	for i, it in shown do
		local base = Gear.BASES[it.base]
		local color, rarity = colorOf(it)
		local first = Gear.statsOf(it)[1]
		local who = not wares and wearer[it.id] or nil
		local right, rightColor
		if wares then
			right, rightColor = it.sold and "Sold" or ("%d ◈"):format(Gear.price(it)), it.sold and COL.dim or COL.echo
		elseif who then
			local c = S.class(who)
			right, rightColor = who == classId and "Worn" or (c and c.name or who), who == classId and COL.gold or COL.dim
		end
		itemCards[it.id] = UIKit.row(refs.list, {
			name = "Item_" .. it.id, order = i, h = 56, fitSub = true, icon = IconFactory.SLOT[base.Slot] or "gem", iconColor = color, rarity = rarity, dim = it.sold,
			title = Gear.nameOf(it), titleColor = it.sold and COL.dim or color:Lerp(COL.text, 0.35), sub = first and Gear.describe(first.s, first.v) or "",
			right = not wares and right or nil, rightColor = rightColor, rightWidth = wares and (gear.small and 46 or 58) or right and 86 or 0,
			rightSub = wares and right or nil, rightSubColor = rightColor, mark = selected == it.id and COL.gold or nil,
			onClick = function()
				-- only the ring and the page change: a full stash is 60 rows
				local was = selected and itemCards[selected]
				if was then UIKit.mark(was, nil) end
				selected = it.id
				confirmSalvage = nil
				UIKit.mark(itemCards[it.id], COL.gold)
				drawPiece(classId)
			end,
		})
	end
	if #shown == 0 then
		UIKit.empty(refs.list, wares and "The rack is empty for this slot." or "Nothing here yet. Bosses always drop a piece, elites often.")
	end
	-- the quick buttons under the stash
	local n, value = 0, 0
	for _, it in data().stash or {} do
		if Gear.isSpare(it, wearer) then
			n += 1
			value += Gear.salvageValue(it)
		end
	end
	refs.best.Visible, refs.spares.Visible = not wares, not wares
	refs.list.Size = UDim2.new(1, 0, 1, -UIKit.TOUCH - (wares and 0 or UIKit.TOUCH + 8))
	UIKit.setButton(refs.best, { text = "Wear the best", on = #(data().stash or {}) > 0 })
	UIKit.setButton(refs.spares, {
		text = n == 0 and "No spares" or (confirmSpares and ("Melt %d?  +%d ◈"):format(n, value) or ("Salvage %d %s"):format(n, n == 1 and "spare" or "spares")),
		on = n > 0, kind = confirmSpares and "danger" or "quiet",
	})
	local reset = data().waresReset or 0
	local h, m = math.floor(reset / 3600), math.floor(reset % 3600 / 60)
	refs.count.Text = wares and (gear.small and ("New in " .. (h > 0 and h .. "h" or m .. "m")) or ("New stock in %dh %02dm"):format(h, m))
		or ("%d / %d"):format(#(data().stash or {}), Gear.STASH_CAP)
end

function drawPiece(classId: string)
	UIKit.clear(refs.detail)
	local ware = mode == "wares" and find(data().wares, selected) or nil
	local item = ware or (mode == "stash" and find(data().stash, selected)) or nil
	for _, b in { refs.wear, refs.upgrade, refs.reforge, refs.salvage } do b.Visible = item ~= nil end
	if not item then
		refs.detail.Size = UDim2.fromScale(1, 1)
		UIKit.empty(refs.detail, mode == "wares" and "The Smith lays out a fresh rack every day. Pick a piece to see it." or "Pick a piece to see it here.")
		return
	end
	local base = Gear.BASES[item.base]
	local color = colorOf(item)
	local wornId = base and wornBy(classId)[base.Slot]
	local worn = find(data().stash, wornId)
	UIKit.para(refs.detail, Gear.nameOf(item), "head", 1, color:Lerp(COL.text, 0.25))
	UIKit.para(refs.detail, ("%s %s"):format(item.unique and "Unique" or item.rarity, (base and base.Slot or ""):lower()), "small", 2, COL.dim)
	local lines = {}
	for _, st in Gear.statsOf(item) do table.insert(lines, Gear.describe(st.s, st.v)) end
	UIKit.para(refs.detail, table.concat(lines, "\n"), "body", 3)
	if wornId ~= item.id then
		if worn then
			local diff = changes(item, worn)
			UIKit.para(refs.detail, rgb(COL.dim, "Instead of " .. Gear.nameOf(worn)) .. "\n" .. (#diff > 0 and table.concat(diff, "\n") or "No difference"), "small", 4)
		else
			UIKit.para(refs.detail, "This slot is empty: all of it is a gain.", "small", 4, COL.good)
		end
	end
	local set = item.set and Gear.SETS[item.set]
	if set then
		UIKit.para(refs.detail, rgb(set.Color, set.Name .. " set") .. "\n2 pieces: " .. set.TwoText .. "\n4 pieces: " .. set.FourText, "small", 5)
	end
	local u = item.unique and Gear.UNIQUES[item.unique]
	if u then UIKit.para(refs.detail, "<i>" .. u.Lore .. "</i>", "small", 6, COL.gold) end

	local have = S.profile.echoes or 0
	refs.upgrade.Visible, refs.reforge.Visible, refs.salvage.Visible = ware == nil, ware == nil, ware == nil
	refs.detail.Size = UDim2.new(1, 0, 1, ware and -60 or -172)
	refs.wear.Position = UDim2.new(0, 0, 1, ware and -52 or -164)
	if ware then
		local text, can = "Sold", false
		if not ware.sold then text, can = UIKit.price("Buy", Gear.price(ware), have, "◈") end
		UIKit.setButton(refs.wear, { text = text, on = can, kind = "primary" })
		return
	end
	UIKit.setButton(refs.wear, { text = wornId == item.id and "Take off" or "Wear", on = true, kind = wornId == item.id and "quiet" or "primary" })
	local cost = Gear.upgradeCost(item)
	local text, can = "Fully upgraded", false
	if cost then text, can = UIKit.price("Upgrade", cost, have, "◈") end
	UIKit.setButton(refs.upgrade, { text = text, on = can, color = COL.echo })
	cost = Gear.reforgeCost(item)
	text, can = "Can't reforge", false
	if cost then text, can = UIKit.price("Reforge", cost, have, "◈") end
	UIKit.setButton(refs.reforge, { text = text, on = can, color = COL.echo })
	if cost or Gear.upgradeCost(item) then
		UIKit.para(refs.detail, ("Upgrading adds %d%% to every stat.%s"):format(math.floor(Gear.PLUS_STEP * 100 + 0.5), cost and " Reforging rolls new bonus stats." or ""), "small", 7, COL.dim)
	end
	UIKit.setButton(refs.salvage, { text = (confirmSalvage == item.id and "Really salvage?  +%d ◈" or "Salvage  ·  +%d ◈"):format(Gear.salvageValue(item)) })
end

function drawGear()
	if not S.profile then return end
	local classId = S.heroToStart()
	if not classId then return end
	gear:money("Echoes", "◈ " .. Util.abbreviate(S.profile.echoes or 0), COL.echo)
	refs.setMode(mode)
	gear:redraw(function()
		drawHeroes(classId)
		drawSlots(classId)
		drawList(classId)
		drawPiece(classId)
	end)
end

local function buildGear()
	gear = UIKit.window({ parent = S.gui, name = "GearOverlay", title = "Gear", w = 1100, h = 660 })
	local body = gear.body
	refs.slots = UIKit.scroll(body, UDim2.new(), UDim2.new(), UIKit.list(6))
	local mid = create("Frame", { Name = "Mid", BackgroundTransparency = 1, Parent = body })
	refs.setMode = UIKit.tabs(mid, UDim2.new(), UDim2.new(1, UIKit.compact() and -80 or -130, 0, UIKit.TOUCH), { { "stash", "Stash" }, { "wares", UIKit.compact() and "Smith" or "Smith's wares" } }, function(id)
		mode, selected, confirmSalvage, confirmSpares = id, nil, nil, false
		drawGear()
	end)
	refs.count = UIKit.text(mid, "", "small", { TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -150, 0, 0), Size = UDim2.fromOffset(144, UIKit.TOUCH) })
	refs.list = UIKit.scroll(mid, UDim2.fromOffset(0, UIKit.TOUCH), UDim2.new(1, 0, 1, -UIKit.TOUCH), UIKit.list(6))
	refs.best = UIKit.button(mid, "", "quiet", UDim2.new(0.5, -4, 0, UIKit.TOUCH), UDim2.new(0, 0, 1, -UIKit.TOUCH), function()
		confirmSpares = false
		local classId = S.heroToStart()
		if classId then act("best", classId) end
	end)
	refs.best.Name = "WearBest"
	-- plain unworn pieces only, and twice, because it can't be undone
	refs.spares = UIKit.button(mid, "", "quiet", UDim2.new(0.5, -4, 0, UIKit.TOUCH), UDim2.new(0.5, 4, 1, -UIKit.TOUCH), function()
		if confirmSpares then
			confirmSpares, selected = false, nil
			act("spares")
		else
			confirmSpares = true
			drawGear()
		end
	end)
	refs.spares.Name = "Spares"
	for _, b in { refs.best, refs.spares } do b.TextSize = 14 end
	local right, sheet = UIKit.page(body)
	refs.detail = UIKit.scroll(right, UDim2.new(), UDim2.fromScale(1, 1), UIKit.list(8))
	local function item(): any
		return find(data().stash, selected)
	end
	refs.wear = UIKit.button(right, "Wear", "primary", UDim2.new(1, 0, 0, 52), nil, function()
		if mode == "wares" then
			if selected then act("buy", selected) end
			return
		end
		local it = item()
		local base = it and Gear.BASES[it.base]
		local classId = S.heroToStart()
		if not base or not classId then return end
		if wornBy(classId)[base.Slot] == it.id then act("unequip", classId, base.Slot) else act("equip", classId, it.id) end
	end)
	refs.wear.Name = "Wear"
	refs.upgrade = UIKit.button(right, "", "quiet", UDim2.new(0.5, -4, 0, UIKit.TOUCH), UDim2.new(0, 0, 1, -104), function()
		if selected then act("upgrade", selected) end
	end)
	refs.upgrade.Name = "Upgrade"
	refs.reforge = UIKit.button(right, "", "quiet", UDim2.new(0.5, -4, 0, UIKit.TOUCH), UDim2.new(0.5, 4, 1, -104), function()
		if selected then act("reforge", selected) end
	end)
	refs.reforge.Name = "Reforge"
	-- twice, because it can't be undone
	refs.salvage = UIKit.button(right, "", "danger", UDim2.new(1, 0, 0, UIKit.TOUCH), UDim2.new(0, 0, 1, -UIKit.TOUCH), function()
		local it = item()
		if not it then return end
		if confirmSalvage == it.id then
			confirmSalvage, selected = nil, nil
			act("salvage", it.id)
		else
			confirmSalvage = it.id
			drawGear()
		end
	end)
	refs.salvage.Name = "Salvage"
	for _, b in { refs.upgrade, refs.reforge } do b.TextSize = 14 end
	gear.onLayout = function(small: boolean)
		local l, r, top = small and 186 or 276, small and 284 or 330, UIKit.TOUCH + 6
		refs.slots.Position, refs.slots.Size = UDim2.fromOffset(0, top), UDim2.new(0, l, 1, -top)
		mid.Position, mid.Size = UDim2.fromOffset(l + 10, top), UDim2.new(1, -l - r - 22, 1, -top)
		sheet.Position, sheet.Size = UDim2.new(1, -r, 0, top), UDim2.new(0, r, 1, -top)
	end
	gear.layout()
end

function GearUI.ShowGear(to: string?)
	if not S.profile then return end
	if not gear then buildGear() end
	if to then mode, selected = to, nil end
	confirmSalvage, confirmSpares = nil, false
	gear:open()
	drawGear()
end

-- ===== the Armory =====

local armoryClass: string? = nil
local pickedWeapon: string? = nil

local function dps(id: string?): number
	return math.floor(Weapons.dps(id) + 0.5)
end

local function drawArmory()
	local c = S.class(armoryClass)
	if not c then return end
	local owned = c.weapons or { c.weapon }
	if not pickedWeapon or not table.find(owned, pickedWeapon) then pickedWeapon = c.equipped or owned[1] end
	armory:redraw(function()
		UIKit.clear(refs.weapons)
		for i, wid in owned do
			local w = Weapons[wid]
			if not w then continue end
			local diff = dps(wid) - dps(c.equipped)
			local on = wid == c.equipped
			local color = Util.rarityColor(w.Rarity)
			UIKit.row(refs.weapons, {
				name = "Weapon_" .. wid, order = i, h = 60, icon = IconFactory.forItem({ kind = "weapon", family = Weapons.familyOf(wid), weaponType = w.Type }),
				iconColor = color, rarity = w.Rarity, title = w.Name, titleColor = color:Lerp(COL.text, 0.35),
				sub = ("%s %s"):format(w.Rarity, Weapons.familyOf(wid):lower()), rightWidth = 100,
				right = ("%d DPS"):format(dps(wid)), rightColor = COL.text,
				rightSub = on and "Equipped" or (diff ~= 0 and ("%+d"):format(diff) or "same"),
				rightSubColor = on and COL.gold or (diff > 0 and COL.good or (diff < 0 and COL.bad or COL.dim)),
				mark = wid == pickedWeapon and COL.gold or nil,
				onClick = function()
					pickedWeapon = wid
					drawArmory()
				end,
			})
		end
		UIKit.clear(refs.weapon)
		local w = Weapons[pickedWeapon or ""]
		if not w then return end
		local color = Util.rarityColor(w.Rarity)
		UIKit.para(refs.weapon, w.Name, "head", 1, color:Lerp(COL.text, 0.25))
		UIKit.para(refs.weapon, w.Rarity .. (w.Relic and " relic" or ""), "small", 2, color)
		UIKit.para(refs.weapon, Weapons.statLine(pickedWeapon), "body", 3)
		if pickedWeapon ~= c.equipped and Weapons[c.equipped or ""] then
			local d = dps(pickedWeapon) - dps(c.equipped)
			UIKit.para(refs.weapon, ("%+d DPS against the %s"):format(d, Weapons[c.equipped].Name), "small", 4, d >= 0 and COL.good or COL.bad)
		end
		local tr = Weapons.traitOf(pickedWeapon)
		if tr then UIKit.para(refs.weapon, rgb(tr.Color, "<b>" .. tr.Name .. "</b>") .. "\n" .. Weapons.traitOnlyText(tr), "small", 5) end
		local aura = Weapons.auraOf(pickedWeapon)
		if aura then UIKit.para(refs.weapon, rgb(aura.Color, "<b>" .. aura.Name .. "</b>  aura") .. "\n" .. aura.Text, "small", 6) end
		local sig = Weapons.signatureOf(pickedWeapon)
		if sig then UIKit.para(refs.weapon, rgb(COL.gold, "<b>" .. sig.Name .. "</b>") .. "\n" .. sig.Text, "small", 7) end
		local on = pickedWeapon == c.equipped
		UIKit.setButton(refs.equip, { text = on and "Equipped" or "Equip", on = not on })
	end)
end

local function buildArmory()
	armory = UIKit.window({ parent = S.gui, name = "ArmoryOverlay", title = "Armory", w = 900, h = 600 })
	UIKit.text(armory.body, "Weapons found in runs are kept here. Pick the one this hero starts with.", "small", { Size = UDim2.new(1, 0, 0, 20) })
	refs.weapons = UIKit.scroll(armory.body, UDim2.fromOffset(0, 28), UDim2.new(0.56, -8, 1, -28))
	local right = UIKit.page(armory.body, { Position = UDim2.new(0.56, 8, 0, 28), Size = UDim2.new(0.44, -8, 1, -28) })
	refs.weapon = UIKit.scroll(right, UDim2.new(), UDim2.new(1, 0, 1, -60), UIKit.list(10))
	refs.equip = UIKit.button(right, "Equip", "primary", UDim2.new(1, 0, 0, 52), UDim2.new(0, 0, 1, -52), function()
		if armoryClass and pickedWeapon then Net:Get(Net.Names.EquipWeapon):FireServer(armoryClass, pickedWeapon) end
	end)
	refs.equip.Name = "Equip"
end

function GearUI.ShowArmory(classInfo: any)
	if not armory then buildArmory() end
	if armoryClass ~= classInfo.id then pickedWeapon = nil end
	armoryClass = classInfo.id
	armory.title.Text = classInfo.name .. "'s Armory"
	armory:open()
	drawArmory()
end

-- ===== both =====
-- Each window is built the first time it is asked for.

-- the profile changed: show it in whichever window is open
function GearUI.Refresh()
	if gear and gear.isOpen then drawGear() end
	if armory and armory.isOpen then drawArmory() end
end

function GearUI.CloseAll()
	if gear then gear:close(true) end
	if armory then armory:close(true) end
end

function GearUI.Init(shared: any)
	S = shared
end

return GearUI
