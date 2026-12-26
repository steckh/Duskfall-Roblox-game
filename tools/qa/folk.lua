-- Duskfall QA: the people of the castle (Studio only; not part of the game).
-- Every line they can say, for heroes new and old and for damaged profiles, and
-- whether they stand where they should. Set QAStore, put this into a Script in
-- ServerScriptService. Results: FolkLog, FolkDone.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local Shared = game.ReplicatedStorage.Shared
local Talk, Enemies, Classes = require(Shared.CastleTalk), require(Shared.Enemies), require(Shared.Classes)
local lines, bad, said, long = {}, 0, {}, 0
local function check(ok, what) if not ok then bad += 1 end table.insert(lines, (ok and "ok   " or "FAIL ") .. what) workspace:SetAttribute("FolkLog", table.concat(lines, "\n")) end

local classes = {}
for i, c in Classes.getOrdered() do table.insert(classes, { id = c.Id, name = c.Name, unlocked = i < 4 }) end
local profiles = {
	new = { classes = classes, bestFloor = 0, totalRuns = 0 },
	mid = { classes = classes, bestFloor = 12, mastery = { Axe = 610, Bow = 20 }, codex = { foes = { Skeleton = 340, Slime = 90, Boss_SlimeKing = 4 } } },
	old = { classes = {}, bestFloor = 47, mastery = { Tome = 9000 }, codex = { foes = {} } },
	broken = { classes = "x" and nil, bestFloor = "x", mastery = "x", codex = { foes = { Skeleton = "x" } }, lastRun = "x" },
}
for _, id in require(Shared.Codex).FOE_ORDER do profiles.old.codex.foes[id] = 3 end
local runs = { "x", {}, { reason = "victory", floor = 30, class = "Mage" }, { reason = "abandoned", floor = 4, kills = 1, class = "Nope" } }
for id, def in Enemies do
	if type(def) == "table" and def.Name then table.insert(runs, { reason = "death", floor = 15, class = "Warrior", kills = 60, killedBy = def.Name, killerId = id, byBoss = def.IsBoss, newBest = #runs % 2 == 0 }) end
end
table.insert(runs, { reason = "death", floor = 2, class = "Ranger", kills = 3, killedBy = "Somebody's Shade" })
local function take(line)
	if type(line) ~= "string" or line:find("nil") or line:find("%%") or line:find("  ") or line:find("%f[%a]nan%f[%A]") then check(false, "odd line: " .. tostring(line)) end
	long = math.max(long, utf8.len(line) or 0)
	said[line] = true
end
for name, p in profiles do
	for _, who in Talk.WHO do
		local ok, err = pcall(function()
			local idle = Talk.idle(who, p)
			assert(#idle > 0, "nothing to say")
			for _, l in idle do take(l) end
			for _, r in runs do p.lastRun = r local l = Talk.about(who, p) if l then take(l) end end
			p.lastRun = nil
		end)
		check(ok, ("%s to a %s hero %s"):format(who, name, ok and "" or tostring(err)))
	end
end
local n = 0 for _ in said do n += 1 end
check(true, ("%d different lines, the longest %d letters"):format(n, long))
local f, who = Talk.nextBoss(0) check(f == 5 and #who == 1, "first boss on floor 5")
f, who = Talk.nextBoss(12) check(f == 15 and #who == 2, "two may wait on floor 15")
f = Talk.nextBoss(30) check(f == 30, "stuck on 30, still 30")

local hub = workspace:WaitForChild("Hub")
for _, id in Talk.WHO do
	local npc = hub:FindFirstChild(id)
	if not npc then check(false, id .. " is not in the hall") continue end
	local low = math.min(npc.LeftFoot.Position.Y - npc.LeftFoot.Size.Y / 2, npc.RightFoot.Position.Y - npc.RightFoot.Size.Y / 2)
	local rp = RaycastParams.new() rp.FilterDescendantsInstances = { npc }
	local hit = workspace:Raycast(npc.PrimaryPart.Position, Vector3.new(0, -12, 0), rp)
	check(hit ~= nil and math.abs(low - hit.Position.Y) < 0.15, ("%s stands on the floor (%.2f)"):format(id, hit and low - hit.Position.Y or 99))
	local over = OverlapParams.new() over.FilterDescendantsInstances = { npc } over.RespectCanCollide = true
	local inside = {}
	for _, p in workspace:GetPartBoundsInBox(npc.PrimaryPart.CFrame, Vector3.new(2.4, 4, 1.6), over) do table.insert(inside, p.Name) end
	check(#inside == 0, id .. " stands clear of things " .. table.concat(inside, ","))
end
table.insert(lines, bad == 0 and "ALL RIGHT" or bad .. " WRONG")
workspace:SetAttribute("FolkLog", table.concat(lines, "\n"))
local all = {} for l in said do table.insert(all, l) end table.sort(all)
workspace:SetAttribute("FolkSaid", table.concat(all, "\n"))
workspace:SetAttribute("FolkDone", true)
