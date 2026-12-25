-- Duskfall QA: bonds, combined abilities and signals (Studio only; not part of
-- the game). One client: the friend is a stand-in, a table with a body, that only
-- BondService and what it calls ever see (the real thing is coop.lua). Set the
-- workspace attribute QAStore before Play, then put this in a Script in
-- ServerScriptService. Results: workspace attribute BondLog, BondDone at the end.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local CollectionService = game:GetService("CollectionService")
local RM, DS, ES, CS = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService), require(SSS.CombatService)
local AS, PS, BS, US = require(SSS.AbilityService), require(SSS.PathService), require(SSS.BondService), require(SSS.UpgradeService)
local Bonds, Upgrades, Abilities = require(Shared.Bonds), require(Shared.Upgrades), require(Shared.Abilities)
local Net, RNG, GC = require(Shared.Net), require(Shared.RNG), require(Shared.GameConfig)
local ServerEvents = require(SSS.ServerEvents)

local errors, seenErr = {}, {}
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end
	if kind ~= Enum.MessageType.MessageError and kind ~= Enum.MessageType.MessageWarning then return end
	local key = msg:sub(1, 200)
	if not seenErr[key] then seenErr[key] = true table.insert(errors, key) end
end)
local lines, bad = {}, 0
local function log(s) table.insert(lines, s); workspace:SetAttribute("BondLog", table.concat(lines, "\n")) end
local function check(what, ok, got)
	if not ok then bad += 1 end
	log((ok and "ok   " or "BAD  ") .. what .. (got ~= nil and "  (" .. tostring(got) .. ")" or ""))
end
workspace:SetAttribute("BondDone", nil)
local function near(a, b, by) return math.abs(a - b) <= (by or 0.02) end

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.SavedRun = true, true, true, nil
if RM:GetRunState(p) then RM:EndRun(p, "Quit") task.wait(1) end

-- ===== the tables =====
for _, b in Bonds.List do
	local u = Upgrades[b.Id]
	check("bond " .. b.Id .. " is a boon", u and u.Bond and u.Id == b.Id and type(u.Apply) == "function", b.Desc)
end
local loose = 0
for _, e in Upgrades.weightedPool({}, nil, "Ranged") do if e.value.Bond then loose += 1 end end
check("no bond in the ordinary pool", loose == 0, loose)
for id in Bonds.ELEMENT do if not Abilities[id] then check("ability " .. id .. " exists", false) end end

-- ===== a run and a stand-in =====
RM:StartRun(p, "Mage")
local t0 = os.clock()
while os.clock() - t0 < 20 and not (RM:GetRunState(p) and RM:GetRunState(p).Floor_) do task.wait(0.2) end
task.wait(3)
local rs = RM:GetRunState(p)
local ff = Instance.new("ForceField") ff.Visible = false ff.Parent = p.Character
local root = p.Character.HumanoidRootPart
local body = Instance.new("Model") body.Name = "StandIn"
local br = Instance.new("Part") br.Name, br.Size, br.Anchored, br.CanCollide = "HumanoidRootPart", Vector3.new(2, 2, 1), true, false
br.CFrame = root.CFrame * CFrame.new(5, 0, 0) br.Parent = body
Instance.new("Humanoid").Parent = body
body.PrimaryPart = br body.Parent = workspace
local friend = { UserId = -77, DisplayName = "Stand-in", Character = body, Parent = game.Players } :: any
local frs = { Alive = true, UpgradeStacks = {}, Level = 5, Modifiers = table.clone(rs.Modifiers), DerivedStats = table.clone(rs.DerivedStats), Player = friend, WeaponId = rs.WeaponId } :: any
local real = { Members = RM.Members, State = RM.GetRunState, Coop = RM.IsCoop, Of = RM.MembersOf, Get = Net.Get, Derive = RM.DeriveStats, Shave = AS.Shave, Ward = PS.Ward, RunId = RM.RunId }
local shaved, warded = {}, {}
RM.Members = function() return { p, friend } end
RM.MembersOf = function() return { p, friend } end
RM.GetRunState = function(s, who) if who == friend then return frs end return real.State(s, who) end
RM.IsCoop = function() return true end
RM.RunId = function(s, who) return real.RunId(s, who == friend and p or who) end
RM.DeriveStats = function(s, r) if r ~= frs then return real.Derive(s, r) end end
Net.Get = function(s, name)
	local r = real.Get(s, name)
	return { FireClient = function(_, who, ...) if who ~= friend then r:FireClient(who, ...) end end, FireAllClients = function(_, ...) r:FireAllClients(...) end, OnServerEvent = r.OnServerEvent } :: any
end
AS.Shave = function(s, who, secs) shaved[who] = secs if who ~= friend then real.Shave(s, who, secs) end end
PS.Ward = function(s, who, ...) warded[who] = true if who ~= friend then real.Ward(s, who, ...) end end

local function foe(hp: number): (Model, Humanoid)
	for _, e in CollectionService:GetTagged("Enemy") do e:Destroy() end
	local e = ES:Spawn("Skeleton", root.Position + root.CFrame.LookVector * 8, 1, RM:RunId(p), { noElite = true }) :: Model
	e:SetAttribute("XPValue", 0)
	local h = e:FindFirstChildOfClass("Humanoid") :: Humanoid
	h.MaxHealth, h.Health = hp, hp
	e:SetAttribute("DamageTakenMult", 1)
	if e.PrimaryPart then e.PrimaryPart.Anchored = true end
	return e, h
end
local function hit(e, h, who, amount, opts)
	local o = opts or {}
	o.attacker = who
	local before = h.Health
	CS:ApplyDamageToEnemy(e, amount, o)
	return before - h.Health
end

local ok, err = pcall(function()
	-- ===== offers =====
	rs.Level = Bonds.FROM_BOON * GC.LevelsPerBoon
	local n = 0
	for i = 1, 400 do if BS:Pick(p, rs, nil, RNG.new(i * 77)) then n += 1 end end
	check("a bond is offered about half the time", near(n / 400, Bonds.CHANCE, 0.1), n / 400)
	rs.Level = 1
	local early = 0
	for i = 1, 50 do if BS:Pick(p, rs, nil, RNG.new(i)) then early += 1 end end
	check("not on the first boon", early == 0, early)
	rs.Level = 6
	US:Grant(p, rs, "HuntingPair")
	check("the bond knows its friend", rs.BondWith == friend.UserId and BS:PartnerOf(p) == friend, rs.BondWith)
	check("one bond a run", BS:Pick(p, rs, nil, { Float = function() return 0 end, Pick = function(_, l) return l[1] end }) == nil)
	local function bond(id: string?) for _, b in Bonds.List do rs.UpgradeStacks[b.Id] = nil end if id then rs.UpgradeStacks[id] = 1 end end
	rs.Modifiers.BurnChance, rs.Modifiers.Lifesteal, rs.Modifiers.ExecuteBonus, rs.XPToNext = 0, 0, 0, 1e9

	-- ===== each bond =====
	local e, h = foe(1e5)
	local plain = hit(e, h, p, 100)
	check("alone: a plain hit", near(plain, 100, 1), plain)
	hit(e, h, friend, 100)
	local both = hit(e, h, p, 100)
	check("Hunting Pair: +12%", near(both, 112, 1.5), both)
	bond(nil)
	check("no bond, no bonus", near(hit(e, h, p, 100), 100, 1.5))

	bond("SharedFlame")
	CS.Dot(e, friend, 1, 1, "burn")
	CS.Dot(e, friend, 10, 1, "burn")
	local opts = {}
	local lit = hit(e, h, p, 100, opts)
	check("Shared Flame: the next hit crits", opts.isCrit == true and lit > 140, lit)
	check("Shared Flame: only one", hit(e, h, p, 100) < 115)
	CS.Dot(e, p, 10, 1, "burn")
	check("Shared Flame: not on your own fire", hit(e, h, p, 100) < 115)

	bond("Tether")
	task.wait(0.6)
	check("Tether: close", near(BS:Guard(p), Bonds.TUNE.tether.Guard) and root:FindFirstChild("BondCord") ~= nil or br:FindFirstChild("BondCord") ~= nil, BS:Guard(p))
	br.CFrame += Vector3.new(0, 0, 40)
	task.wait(1.2)
	check("Tether: far", BS:Guard(p) == 0 and not root:FindFirstChild("BondCord") and not br:FindFirstChild("BondCord"), BS:Guard(p))
	br.CFrame = root.CFrame * CFrame.new(5, 0, 0)

	bond("LastBreath")
	local before = rs.Modifiers.DamageMult
	shaved = {}
	BS:OnFall(friend)
	check("Last Breath: abilities back, more damage", shaved[p] == 999 and near(rs.Modifiers.DamageMult, before * Bonds.TUNE.breath.Damage), rs.Modifiers.DamageMult / before)

	bond("Relay")
	shaved = {}
	ServerEvents.AbilityUsed:Fire(p, "Meteor")
	task.wait(0.1)
	check("Relay: the friend's come back sooner", shaved[friend] == Bonds.TUNE.relay.Shave, shaved[friend])
	ServerEvents.AbilityUsed:Fire(friend, "Dash")
	task.wait(0.1)
	check("Relay: and the other way", shaved[p] == Bonds.TUNE.relay.Shave, shaved[p])

	bond("BloodOath")
	warded = {}
	local hum = p.Character:FindFirstChildOfClass("Humanoid")
	hum.Health = hum.MaxHealth * 0.2
	ServerEvents.PlayerDamaged:Fire(p, 1)
	task.wait(0.1)
	check("Blood Oath: both warded", warded[p] and warded[friend])
	warded = {}
	ServerEvents.PlayerDamaged:Fire(p, 1)
	task.wait(0.1)
	check("Blood Oath: not again at once", next(warded) == nil)
	hum.Health = hum.MaxHealth
	bond(nil)
	task.wait(1)

	-- ===== combos =====
	local pairsOf = { Shatter = { "FrostNova", "Meteor" }, Splinter = { "FrostNova", "Whirlwind" }, LiveBlade = { "Thunderstorm", "Whirlwind" }, Overload = { "Meteor", "Thunderstorm" },
		Flashpoint = { "PoisonFlask", "Meteor" }, Firestorm = { "Meteor", "Leap" }, Conduct = { "FrostNova", "Thunderstorm" }, Eclipse = { "HolyLight", "Hex" }, OpenVein = { "PoisonFlask", "Dash" } }
	for id, two in pairsOf do
		local a, b = Bonds.ELEMENT[two[1]], Bonds.ELEMENT[two[2]]
		local c = a and b and Bonds.combine(a, b)
		check(id .. " is what " .. two[1] .. " and " .. two[2] .. " make", c and c.Id == id and Bonds.combine(b, a) == c)
		local f, fh = foe(1e5)
		BS:Landed(friend, two[1], f, 200)
		task.wait(0.1)
		local was = fh.Health
		BS:Landed(p, two[2], f, 100)
		local now = os.clock()
		task.wait(c.Kind == "burn" and 3.5 or 0.4)
		local lost = was - fh.Health
		if c.Kind == "mark" then check(id .. " lays it open", near(f:GetAttribute("MarkBonus") or 0, c.Share), f:GetAttribute("MarkBonus"))
		elseif c.Kind == "chain" then check(id .. " (one foe: nowhere to jump)", lost == 0, lost)
		else check(id .. " hurts it for a share of the harder hit", near(lost, 200 * c.Share, 200 * c.Share * 0.2), lost) end
		was = fh.Health
		BS:Landed(friend, two[1], f, 200)
		if os.clock() - now < Bonds.AGAIN then
			task.wait(0.3)
			check(id .. " not again at once", near(was - fh.Health, 0, 1), was - fh.Health)
		end
		task.wait(1)
	end
	local f, fh = foe(1e5)
	BS:Landed(p, "FrostNova", f, 200)
	BS:Landed(p, "Meteor", f, 200)
	task.wait(0.3)
	check("one hero alone makes none", near(fh.Health, 1e5, 1), 1e5 - fh.Health)
end)
if not ok then bad += 1 log("TEST ERROR " .. tostring(err)) end
RM.Members, RM.GetRunState, RM.IsCoop, RM.MembersOf, RM.DeriveStats, RM.RunId = real.Members, real.State, real.Coop, real.Of, real.Derive, real.RunId
Net.Get, AS.Shave, PS.Ward = real.Get, real.Shave, real.Ward
body:Destroy()
ff:Destroy()
RM:EndRun(p, "Quit")
log("ERRORS: " .. (#errors > 0 and table.concat(errors, "\n") or "none"))
log(bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("BondDone", true)
