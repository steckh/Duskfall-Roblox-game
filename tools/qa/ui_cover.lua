-- Duskfall QA: tells ui_audit where Roblox's own clickable screens are (Studio
-- only; not part of the game). Run it from the command bar on the client while
-- ui_tour runs: only the command bar may look at CoreGui.
--   returns after `seconds`, or once the tour sets UiDone
return function(seconds: number)
	local pg = game.Players.LocalPlayer.PlayerGui
	local core = game:GetService("CoreGui")
	local t0 = os.clock()
	while os.clock() - t0 < seconds and not pg:GetAttribute("UiDone") do
		local out = {}
		local function walk(o: any, x0: number, y0: number, x1: number, y1: number, top: string)
			for _, c in o:GetChildren() do
				if c:IsA("ScreenGui") then
					if c.Enabled then walk(c, -1e4, -1e4, 1e4, 1e4, c.Name) end
				elseif c:IsA("GuiObject") then
					if not c.Visible then continue end
					local p, s = c.AbsolutePosition, c.AbsoluteSize
					local a, b, d, e = math.max(x0, p.X), math.max(y0, p.Y), math.min(x1, p.X + s.X), math.min(y1, p.Y + s.Y)
					if c.Active and d > a and e > b and (d - a) * (e - b) < 1e5 then
						table.insert(out, ("%d %d %d %d %s.%s"):format(a, b, d, e, top, c.Name))
					end
					if c.ClipsDescendants then walk(c, a, b, d, e, top) else walk(c, x0, y0, x1, y1, top) end
				elseif not c:IsA("LuaSourceContainer") then
					walk(c, x0, y0, x1, y1, top)
				end
			end
		end
		walk(core, -1e4, -1e4, 1e4, 1e4, "CoreGui")
		pg:SetAttribute("CoreRects", table.concat(out, "\n"))
		task.wait(0.3)
	end
	return pg:GetAttribute("CoreRects")
end
