-- Duskfall QA: finds text that is cut off, things outside the screen, text that
-- lies over other text and buttons something else takes the clicks of (Roblox's
-- own screens too, if ui_cover.lua is running), without anyone looking (Studio only; not part of
-- the game). Returns a function: audit(gui) -> report. Run it on the client
-- with a screen open:
--   return require(thisModule)(game.Players.LocalPlayer.PlayerGui.SoulTreeGui)
type Box = { x0: number, y0: number, x1: number, y1: number }

local function boxOf(o: GuiObject): Box
	local p, s = o.AbsolutePosition, o.AbsoluteSize
	return { x0 = p.X, y0 = p.Y, x1 = p.X + s.X, y1 = p.Y + s.Y }
end
local function cut(a: Box, b: Box): Box
	return { x0 = math.max(a.x0, b.x0), y0 = math.max(a.y0, b.y0), x1 = math.min(a.x1, b.x1), y1 = math.min(a.y1, b.y1) }
end
local function area(b: Box): number
	return math.max(0, b.x1 - b.x0) * math.max(0, b.y1 - b.y0)
end

return function(gui: any): string
	local out = {}
	local pg = gui.Parent
	-- Roblox's own clickable things, as ui_cover.lua lists them: "x0 y0 x1 y1 name"
	local core = {}
	for line in tostring(pg:GetAttribute("CoreRects") or ""):gmatch("[^\n]+") do
		local x0, y0, x1, y1, name = line:match("^(%S+) (%S+) (%S+) (%S+) (.*)$")
		if x0 then table.insert(core, { x0 = tonumber(x0), y0 = tonumber(y0), x1 = tonumber(x1), y1 = tonumber(y1), name = name }) end
	end
	local screen: Box = { x0 = 0, y0 = 0, x1 = gui.AbsoluteSize.X, y1 = gui.AbsoluteSize.Y }
	if gui.IgnoreGuiInset then
		local inset = game:GetService("GuiService"):GetGuiInset()
		screen.y0, screen.y1 = -inset.Y, gui.AbsoluteSize.Y - inset.Y
	end
	local function path(o: Instance): string
		local names = {}
		while o and o ~= gui and #names < 4 do table.insert(names, 1, o.Name) o = o.Parent :: Instance end
		return table.concat(names, ".")
	end
	local texts = {}
	local function rootOf(o: any): any
		while o.Parent ~= gui do o = o.Parent end
		return o
	end
	-- `clip` is what can be seen of the parent, `scrolls` whether the rest can be
	-- scrolled to
	local function walk(o: Instance, clip: Box, scrolls: boolean)
		for _, c in o:GetChildren() do
			if not c:IsA("GuiObject") then
				if c:IsA("Folder") then walk(c, clip, scrolls) end
				continue
			end
			if not c.Visible then continue end
			local b = boxOf(c)
			local seen = cut(b, clip)
			local isText = (c:IsA("TextLabel") or c:IsA("TextButton") or c:IsA("TextBox")) and c.Text ~= "" and c.TextTransparency < 0.9
			if isText then
				local t = c :: any
				if not t.TextFits and t.TextTruncate == Enum.TextTruncate.None then
					table.insert(out, ("CUT     %s \"%s\" box %dx%d text %dx%d"):format(path(c), t.ContentText:sub(1, 40), c.AbsoluteSize.X, c.AbsoluteSize.Y, t.TextBounds.X, t.TextBounds.Y))
				elseif not t.TextFits then
					table.insert(out, ("SHORTENED %s \"%s\""):format(path(c), t.ContentText:sub(1, 40)))
				end
				if area(b) > 0 and area(seen) < area(b) * 0.98 and not scrolls then
					table.insert(out, ("OUTSIDE %s \"%s\" %d%% seen"):format(path(c), t.ContentText:sub(1, 40), area(seen) / area(b) * 100))
				end
				-- where the letters themselves are
				local tb, w, h = t.TextBounds, c.AbsoluteSize.X, c.AbsoluteSize.Y
				local x = t.TextXAlignment == Enum.TextXAlignment.Left and 0 or (t.TextXAlignment == Enum.TextXAlignment.Right and w - tb.X or (w - tb.X) / 2)
				local y = t.TextYAlignment == Enum.TextYAlignment.Top and 0 or (t.TextYAlignment == Enum.TextYAlignment.Bottom and h - tb.Y or (h - tb.Y) / 2)
				local ink = cut({ x0 = b.x0 + x, y0 = b.y0 + y, x1 = b.x0 + x + tb.X, y1 = b.y0 + y + tb.Y }, clip)
				if area(ink) > 0 then table.insert(texts, { o = c, b = ink, text = t.ContentText, root = rootOf(c), full = area(boxOf(rootOf(c))) > 0.9 * area(screen) }) end
			elseif c:IsA("GuiButton") and not scrolls and area(b) > 0 and area(cut(b, screen)) < area(b) * 0.98 then
				table.insert(out, ("OUTSIDE button %s"):format(path(c)))
			end
			if c:IsA("GuiButton") and c.Active ~= false and game:GetService("UserInputService").TouchEnabled and area(seen) > 0 and math.min(c.AbsoluteSize.X, c.AbsoluteSize.Y) < 34 then
				table.insert(out, ("SMALL   %s %dx%d"):format(path(c), c.AbsoluteSize.X, c.AbsoluteSize.Y))
			end
			if c:IsA("GuiButton") and c.Active and area(seen) > 0.6 * area(b) and area(b) < 0.4 * area(screen) then
				for _, r in core do
					if area(cut(seen, r :: any)) > 0.2 * area(seen) then
						table.insert(out, ("COVERED %s by Roblox's %s (%d%%)"):format(path(c), r.name, area(cut(seen, r :: any)) / area(seen) * 100))
					end
				end
				for _, top in pg:GetGuiObjectsAtPosition((seen.x0 + seen.x1) / 2, (seen.y0 + seen.y1) / 2) do
					if not top.Active then continue end
					-- under an open window is where the rest belongs
					local over: any = top
					while over.Parent and not over.Parent:IsA("ScreenGui") do over = over.Parent end
					local window = over ~= rootOf(c) and area(boxOf(over)) > 0.9 * area(screen)
					if not window and top ~= c and not top:IsDescendantOf(c) and not c:IsDescendantOf(top) then
						table.insert(out, ("COVERED %s by %s"):format(path(c), top:GetFullName():gsub("^.*PlayerGui%.", "")))
					end
					break
				end
			end
			local inside = c.ClipsDescendants and seen or clip
			walk(c, inside, scrolls or c:IsA("ScrollingFrame"))
		end
	end
	walk(gui, screen, false)
	for i, a in texts do
		for j = i + 1, #texts do
			local b = texts[j]
			-- a window that fills the screen hides what is under it
			if a.root ~= b.root and (a.full or b.full) then continue end
			local over = area(cut(a.b, b.b))
			if over > 0.12 * math.min(area(a.b), area(b.b)) then
				table.insert(out, ("OVERLAP \"%s\" and \"%s\" (%s, %s)"):format(a.text:sub(1, 30), b.text:sub(1, 30), path(a.o), path(b.o)))
			end
		end
	end
	return ("%s %dx%d, %d texts, %d remarks\n%s"):format(gui.Name, gui.AbsoluteSize.X, gui.AbsoluteSize.Y, #texts, #out, table.concat(out, "\n", 1, math.min(#out, 60)))
end
