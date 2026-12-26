-- Duskfall QA: the trophy shelf (Studio only; not part of the game). Solo, in
-- the castle. Set QAStore before Play, then put this in a Script in
-- ServerScriptService. Results: workspace attribute TrophyLog, TrophyDone at the end.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local DS, PM, TS, SS = require(SSS.DataService), require(SSS.PlayerManager), require(SSS.TrophyService), require(SSS.SanctuaryService)
local Trophies, Enemies = require(Shared.Trophies), require(Shared.Enemies)
local CS = game:GetService("CollectionService")
local lines, bad = {}, 0
local function log(s) table.insert(lines, s); workspace:SetAttribute("TrophyLog", table.concat(lines, "\n")) end
local function check(fine, what) if not fine then bad += 1 end log((fine and "ok   " or "BAD  ") .. what) end
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
local ok, err = pcall(function()
	for id, def in Enemies do
		if type(def) == "table" and def.IsBoss then
			check(table.find(Trophies.ORDER, id), "a place for " .. id)
			check(game.ReplicatedStorage.Assets.Enemies:FindFirstChild(id), "a model for " .. id)
		end
	end
	local id = "Boss_BoneLord"
	local foes = DS:Codex(p).Foes
	prof.Trophies, prof.Echoes, foes[id] = nil, 5000, nil
	PM:SyncProfile(p)
	check(p:GetAttribute("Trophies") == ("0"):rep(#Trophies.ORDER), "an old save has an empty shelf")
	TS:Buy(p, id)
	check(prof.Echoes == 5000, "not before it is beaten")
	TS:Buy(p, "Skeleton"); TS:Buy(p, nil); TS:Buy(p, 5)
	check(prof.Echoes == 5000, "only bosses")
	foes[id] = 1
	TS:Buy(p, id)
	check(prof.Echoes == 4850 and prof.Trophies[id] == 1, "stone for 150")
	TS:Buy(p, id)
	check(prof.Echoes == 4850, "painted wants three wins")
	foes[id] = 8
	TS:Buy(p, id); TS:Buy(p, id); TS:Buy(p, id)
	check(prof.Echoes == 2850 and prof.Trophies[id] == 3, "painted 500, gold 1500, then no more")
	check(p:GetAttribute("Trophies"):sub(2, 2) == "3", "everyone can see it")
	prof.Echoes = 100
	foes.Boss_Lich = 1
	TS:Buy(p, "Boss_Lich")
	check(prof.Echoes == 100, "not without the Echoes")
	-- one of each on show, for a look
	for i, b in Trophies.ORDER do foes[b] = 9; prof.Trophies[b] = (i - 1) % 3 + 1 end
	prof.Trophies.Boss_Tide, foes.Boss_Foreman, prof.Trophies.Boss_Foreman, foes.Boss_Titan = 2, nil, nil, 1
	prof.Trophies.Boss_Titan = 1
	prof.Echoes = 900
	PM:SyncProfile(p)
	for b = 1, 6 do SS._build(b) end
	task.wait(0.5)
	local shelves = CS:GetTagged(Trophies.TAG)
	check(#shelves == 7, "seven shelves (" .. #shelves .. ")")
	-- nothing stands in them, and a hero can get at them
	for _, low in shelves do
		local home = low.Parent.Parent
		local op = OverlapParams.new()
		op.FilterType, op.FilterDescendantsInstances = Enum.RaycastFilterType.Exclude, { low.Parent, p.Character }
		local cf = low:GetAttribute("Stand")
		local n, who = 0, ""
		for _, q in workspace:GetPartBoundsInBox(cf * CFrame.new(0, 4.2, -2.5), Vector3.new(14, 7, 8), op) do
			if q.Transparency < 1 and q:IsDescendantOf(home) then n += 1; who = q.Name end
		end
		check(n == 0, ("%s: clear (%d %s)"):format(home.Name, n, who))
		local rp = RaycastParams.new()
		rp.FilterType, rp.FilterDescendantsInstances = Enum.RaycastFilterType.Exclude, { low.Parent, p.Character }
		local hit = workspace:Raycast((cf * CFrame.new(0, 3, -4)).Position, Vector3.new(0, -8, 0), rp)
		check(hit and math.abs(hit.Position.Y - cf.Y) < 0.6, ("%s: stands on the floor (%.2f)"):format(home.Name, hit and hit.Position.Y - cf.Y or -99))
	end
end)
if not ok then check(false, "TEST ERROR " .. tostring(err)) end
log(bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("TrophyDone", true)
