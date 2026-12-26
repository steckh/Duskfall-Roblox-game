--!strict
-- CastleTalk
-- What the people of the castle say, from what the profile holds. The Smith has
-- his own words in Client/HubBanter, which also shows the bubbles; the bodies
-- are placed by Server/CastleFolk.
--  * Archivist: the foes you have met, and how to answer the one that got you
--  * Delver: what waits further down than you have been
--  * YardMaster: the weapons you use and the heroes you have not tried

local Shared = script.Parent
local Classes = require(Shared.Classes)
local Codex = require(Shared.Codex)
local Enemies = require(Shared.Enemies)
local Lessons = require(Shared.Lessons)
local Mastery = require(Shared.Mastery)
local Util = require(Shared.Util)

local CastleTalk = {}

CastleTalk.WHO = { "Archivist", "Delver", "YardMaster" }

local function num(v: any): number
	local n = tonumber(v)
	return n and n == n and n or 0
end
local function upper(s: string): string
	return (s:gsub("^%l", string.upper))
end
local function plural(n: number, one: string, many: string): string
	return ("%d %s"):format(n, n == 1 and one or many)
end
local function foeName(id: string): string?
	local def = (Enemies :: any)[id]
	return type(def) == "table" and def.Name or nil
end

-- ===== the archivist =======================================================

local function foes(profile: any): (number, string?, number)
	local book = profile.codex and profile.codex.foes or {}
	local met, most, mostKills = 0, nil :: string?, 0
	for _, id in Codex.FOE_ORDER do
		local k = num(book[id])
		if k > 0 then met += 1 end
		-- bosses fall too seldom to be anybody's most felled
		if k > mostKills and id:sub(1, 5) ~= "Boss_" then most, mostKills = id, k end
	end
	return met, most, mostKills
end

local about: { [string]: (any, any) -> string? } = {}
local idle: { [string]: (any) -> { string } } = {}

function about.Archivist(profile, r)
	if r.reason == "victory" then return "The last page of the oldest book says nobody comes back up. I shall need a new last page." end
	local tip = r.reason == "death" and Lessons.dodge(r.killerId, r.killedBy)
	if tip and r.killedBy then
		return ("%s, was it? I looked it up. %s"):format(upper(Util.foe(r.killedBy)), tip)
	end
	if num(r.kills) > 0 then
		return ("%s, floor %d. It is all written down."):format(upper(plural(num(r.kills), "foe felled", "foes felled")), num(r.floor))
	end
	return nil
end
function idle.Archivist(profile)
	local met, most, kills = foes(profile)
	local all = #Codex.FOE_ORDER
	local out = {}
	if met == 0 then
		table.insert(out, "Empty shelves are a sad thing. Meet something down there, and I will write its page.")
	elseif met < all then
		table.insert(out, ("My Codex has a page on %d of the %d foes we know of. The rest are still only rumours."):format(met, all))
	else
		table.insert(out, "Every creature we know of has its page. You have ruined my excuse to stay up late.")
	end
	if most and foeName(most) then
		table.insert(out, ("%s: %d felled by you. I am running out of ink for that page."):format(foeName(most) :: string, kills))
		local lore = Codex.FOE_LORE[most]
		if lore then table.insert(out, ("On the %s, the old hand writes: %s"):format(foeName(most) :: string, lore)) end
	end
	table.insert(out, "Weapons, boons, gear: whatever you find below gets its page too.")
	table.insert(out, "Quietly, please. Some of these books are asleep.")
	return out
end

-- ===== the old delver ======================================================

-- the bosses that can wait on a floor
local function bosses(floor: number): { string }
	local out = {}
	for seed = 0, 1 do
		local id = Enemies.bossForFloor(floor, seed)
		if not table.find(out, id) then table.insert(out, id) end
	end
	return out
end
-- the next boss floor the hero has not got past, and who can be on it
function CastleTalk.nextBoss(best: number): (number, { string })
	local floor = math.max(5, math.ceil(best / 5) * 5)
	return floor, bosses(floor)
end

function about.Delver(profile, r)
	local floor = num(r.floor)
	if r.reason == "victory" then return "Thirty floors, and you walked out. I turned back at the second lift. Sit down, the drink is on me." end
	if r.newBest then return ("Floor %d. That's further than I ever got."):format(floor) end
	if r.reason == "death" and floor > 0 and floor % 5 == 0 and r.byBoss then
		return ("So close. Every fifth floor has something big sitting on it, and floor %d is no kinder than the rest."):format(floor)
	end
	if r.reason == "death" then return ("Floor %d has had better than you, and worse. The stairs are still there."):format(math.max(1, floor)) end
	return nil
end
function idle.Delver(profile)
	local best = num(profile.bestFloor)
	local out = {}
	if best < 1 then table.insert(out, "First time? Go slow, look at the floor, and don't stand where it glows.") end
	local floor, who = CastleTalk.nextBoss(best)
	local names = {}
	for _, id in who do table.insert(names, Util.foe(foeName(id) or id)) end
	table.insert(out, ("Floor %d is where you'll meet %s. Don't go in tired."):format(floor, table.concat(names, " or ")))
	local tip = Lessons.BOSSES[who[1]]
	if tip then table.insert(out, ("About %s. %s"):format(names[1], tip)) end
	if best >= 3 then table.insert(out, "The halls themselves will have a go at you. Kegs, crystals, old rails: turn them on the foes instead.") end
	if best >= 8 then table.insert(out, "Down there they fight in squads. Drop the one in front and the rest lose their nerve for a moment.") end
	table.insert(out, "Hurt? The way down to the next floor gives you a breather. Take it before you take a risk.")
	table.insert(out, "I lost a good pair of boots to a Mimic. Knock on the chest first, that's my advice.")
	return out
end

-- ===== the yard master =====================================================

-- the kind of weapon used the most
local function favourite(profile: any): (string?, number)
	local book = type(profile.mastery) == "table" and profile.mastery or {}
	local family, most = nil :: string?, 0
	for _, f in Mastery.ORDER do
		if num(book[f]) > most then family, most = f, num(book[f]) end
	end
	return family, most
end

function about.YardMaster(profile, r)
	local class = r.class and (Classes :: any)[r.class]
	if r.reason == "victory" then return ("A %s who beat the Nightmare. I'll be telling recruits I taught you."):format(class and class.Name or "hero") end
	if r.reason == "death" and num(r.floor) <= 3 and class then
		return ("The %s didn't get far. Spend a minute with the dummies in the yard and learn their reach."):format(class.Name)
	end
	return nil
end
function idle.YardMaster(profile)
	local out = {}
	local family, kills = favourite(profile)
	if family then
		local rank = Mastery.rank(kills)
		local name = Mastery.NAME[family]:lower()
		local nextRank = Mastery.RANKS[rank + 1]
		if nextRank then
			table.insert(out, ("I've watched you with %s. %d more %s and I'll call you %s."):format(name, nextRank.Kills - kills, nextRank.Kills - kills == 1 and "foe" or "foes", nextRank.Name))
		else
			table.insert(out, ("There's nothing left I can teach you about %s. Pick up something that feels wrong in your hand."):format(name))
		end
	else
		table.insert(out, "Pick a weapon and stay with it. Every foe you fell teaches your hand something.")
	end
	for _, c in profile.classes or {} do
		if not c.unlocked then
			table.insert(out, ("Never fought as the %s? Take them to the practice yard and try, before you pay for anything."):format(c.name))
			break
		end
	end
	table.insert(out, "Slow and heavy, or quick and light. Neither is better. Swinging at nothing is worse.")
	table.insert(out, "Roll through the blow, not away from it. You end up behind them.")
	table.insert(out, "Rank with a weapon puts a shine on it. It won't hit harder. They'll know, though.")
	return out
end

-- ===== the two halves together =============================================

-- what they say about the run that just ended; nil for nothing in particular
function CastleTalk.about(who: string, profile: any): string?
	local r = profile and profile.lastRun
	if type(r) ~= "table" or not about[who] then return nil end
	return about[who](profile, r)
end
-- what they say otherwise, in order, round and round
function CastleTalk.idle(who: string, profile: any): { string }
	return idle[who] and idle[who](profile or {}) or {}
end

return CastleTalk
