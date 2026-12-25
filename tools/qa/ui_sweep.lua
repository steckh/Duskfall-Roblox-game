-- Duskfall QA: opens every castle menu in turn and lists what ui_audit finds
-- (Studio only; not part of the game). Run it from the command bar on the
-- client, in the castle, with ui_tour loaded and UiOnlyShow set on PlayerGui:
--   return require(thisModule)(require(uiCoverModule))
-- A line "== forge: ForgeOverlay" with nothing under it is a clean screen.
local MENUS = { "hub", "forge", "quests", "bounties", "pacts", "daily", "settings", "stash", "wares", "armory", "wardrobe", "codex", "party", "store" }

return function(cover: (number) -> ()): string
	local pg = game.Players.LocalPlayer.PlayerGui
	local cam = workspace.CurrentCamera.ViewportSize
	local out = { ("screen %dx%d"):format(cam.X, cam.Y) }
	local seen = tostring(pg:GetAttribute("UiLog") or "")
	local function openScreens(): string
		local t = {}
		for _, g in pg:GetChildren() do
			if not g:IsA("ScreenGui") or not g.Enabled then continue end
			for _, c in g:GetChildren() do
				if c:IsA("GuiObject") and c.Visible and (c.Name:match("Overlay$") or c.Name == "HubScreen" or c.Name == "HeroPick") then table.insert(t, c.Name) end
			end
		end
		return #t > 0 and table.concat(t, ", ") or "NOTHING OPENED"
	end
	for _, n in MENUS do
		pg:SetAttribute("UiShow", "close")
		task.wait(0.4)
		pg:SetAttribute("UiShow", n)
		task.wait(1.2)
		cover(0.35)
		pg:SetAttribute("UiLook", nil)
		pg:SetAttribute("UiLooked", nil)
		task.wait(0.1)
		pg:SetAttribute("UiLook", n)
		local t0 = os.clock()
		while pg:GetAttribute("UiLooked") ~= n and os.clock() - t0 < 6 do task.wait(0.1) end
		-- the log only ever grows: show what this screen added
		local log = tostring(pg:GetAttribute("UiLog") or "")
		table.insert(out, ("== %s: %s%s"):format(n, openScreens(), pg:GetAttribute("UiLooked") == n and "" or " NOT CHECKED"))
		if #log > #seen then table.insert(out, log:sub(#seen + 1)) end
		seen = log
	end
	pg:SetAttribute("UiShow", "close")
	return table.concat(out, "\n")
end
