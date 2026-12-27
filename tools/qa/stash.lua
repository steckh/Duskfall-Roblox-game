-- Duskfall QA: the stash, the Smith's rack and what a save holds (Studio only;
-- not part of the game). Set QAStore; put this into a Script in
-- ServerScriptService, out of a run. Results: StashLog, StashDone.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS, GS, MS = require(SSS.RunManager), require(SSS.DataService), require(SSS.GearService), require(SSS.MonetizationService)
local Shared = game.ReplicatedStorage.Shared
local Gear, Monetization, Daily = require(Shared.Gear), require(Shared.Monetization), require(Shared.Daily)
local lines, bad = {}, 0
local function check(ok, what)
	if not ok then bad += 1 end
	table.insert(lines, (ok and "ok   " or "BAD  ") .. what)
	workspace:SetAttribute("StashLog", table.concat(lines, "\n"))
end
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
if RM:GetRunState(p) then RM:EndRun(p, "abandoned") task.wait(1) end
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.SavedRun = true, true, true, nil
local rng = Random.new(5)
local function piece(rank) return Gear.roll(rng, 20, rank, "Helm") end
local function full(rank)
	prof.Gear = { Stash = {}, Equip = {}, NextId = 1 }
	repeat
		local it = piece(rank)
		if Gear.RANK[it.rarity] >= rank then GS:Add(p, it) end
	until #prof.Gear.Stash >= Gear.STASH_CAP
end
local function has(it) return table.find(prof.Gear.Stash, it) ~= nil end
local ok, err = xpcall(function()
	full(4)
	local junk = piece(1)
	junk.rarity = "Uncommon"
	local before = prof.Echoes
	local _, melted, gave = GS:Add(p, junk)
	check(melted == junk and not has(junk) and prof.Echoes == before + gave and #prof.Gear.Stash == Gear.STASH_CAP, "junk found with a full stash melts itself")
	local paid = piece(1)
	paid.rarity = "Uncommon"
	local _, other = GS:Add(p, paid, true)
	check(has(paid) and other ~= paid and other ~= nil and #prof.Gear.Stash == Gear.STASH_CAP, "what was paid for is kept")
	local better = piece(4)
	local _, gone = GS:Add(p, better)
	check(gone == paid and has(better), "the weakest goes for a better one")
	full(2)
	for _, it in prof.Gear.Stash do it.rarity, it.plus = "Rare", 0 end
	prof.Gear.Stash[1].plus = 3
	local plain = piece(2)
	plain.rarity = "Rare"
	local _, m2 = GS:Add(p, plain)
	check((m2.plus or 0) == 0, "of the same rarity an upgraded piece is spared")
	-- the rack
	prof.Gear = { Stash = {}, Equip = {}, NextId = 1 }
	prof.SmithBought, prof.Echoes, prof.BestFloor = nil, 100000, 8
	local rack = GS:Payload(p, prof).wares
	prof.BestFloor = 28
	local again = GS:Payload(p, prof).wares
	local same = true
	for i, it in rack do if again[i].id ~= it.id or Gear.nameOf(again[i]) ~= Gear.nameOf(it) or again[i].rarity ~= it.rarity then same = false end end
	check(same, "the rack stays the same all day, whatever floor is reached")
	GS:Buy(p, "w1")
	check(#prof.Gear.Stash == 0 and prof.Echoes == 100000, "an id of another day buys nothing")
	GS:Buy(p, rack[2].id)
	GS:Buy(p, rack[2].id)
	check(#prof.Gear.Stash == 1 and prof.Echoes == 100000 - Gear.price(rack[2]), "a piece is bought once")
	local tomorrow = Gear.waresFor(Daily.day() + 1, p.UserId, 8)
	check(tomorrow[1].id ~= rack[1].id, "tomorrow's ids differ")
	-- what a saved run is worth
	prof.SavedRun = { Floor = 12, Level = 8, Gold = 500, ClassId = "Warrior" }
	local plainWorth = RM:SavedWorth(p)
	prof.SavedRun.Daily, prof.SavedRun.DailyRanked = 1, true
	local ranked = RM:SavedWorth(p)
	check(plainWorth > 0 and math.abs(ranked - plainWorth * Daily.ECHO_MULT) <= 2, ("a ranked daily's saved run is worth its double (%d, %d)"):format(plainWorth, ranked))
	prof.SavedRun = nil
	-- the Lantern: noted when unknown, paid once known
	local store = MS.StoreOf(prof)
	store.TestPasses, store.LanternDue = nil, nil
	local held = Monetization.pass("EchoBoost")
	local real = held.PassId
	held.PassId = 999999999999 -- (an id nobody has been asked about)
	local owns = MS.OwnsPass
	MS.OwnsPass = function(self, who, id) if id == "EchoBoost" then return false end return owns(self, who, id) end
	MS:LanternLater(p, 200)
	MS.OwnsPass = owns
	check(store.LanternDue == math.floor(200 * (Monetization.ECHO_BOOST - 1)), "the Lantern's share is noted while nobody knows")
	held.PassId = real
	store.TestPasses = { EchoBoost = true }
	local had = prof.Echoes
	MS:RefreshFor(p)
	check(prof.Echoes == had + 100 and store.LanternDue == nil, "and paid once it is known")
	MS:RefreshFor(p)
	check(prof.Echoes == had + 100, "only once")
	store.TestPasses = nil
	-- a save holds what is true when it is written
	prof.Echoes = 4242
	check(DS:Save(p), "it saves")
end, debug.traceback)
if not ok then check(false, tostring(err)) end
table.insert(lines, bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("StashLog", table.concat(lines, "\n"))
workspace:SetAttribute("StashDone", true)
