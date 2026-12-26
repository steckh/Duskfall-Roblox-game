--!strict
-- Camps
-- Rules for the campfire at the start of every floor: sleeping there, monsters
-- that come for sleepers, and raids on other heroes' camps. Every number is in
-- TUNE. The functions take plain values and touch no world and no saves, so
-- tools/qa/camps.lua can try them (Server/CampService and Server/CampRaids do
-- the rest).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared

local GameConfig = require(Shared.GameConfig)
local Shades = require(Shared.Shades)

local Camps = {}

-- times are seconds, distances studs, `Gold` + `GoldPerFloor` x floor is a purse
Camps.TUNE = {
	Reach = 12,               -- this near the fire to use it
	Sleep = {
		FromFloor = 2,
		Time = 10, Heal = 0.4, -- of max health, over the whole sleep
	},
	-- monsters that find sleepers
	Monsters = {
		Chance = 0.25, FlatUntil = 5,       -- up to this floor...
		DeepChance = 0.5, DeepFloor = 20,   -- ...rising to this by that floor
		PerSleeper = 0.1,                   -- for each sleeper past the first
		Early = 0.3, Late = 0.85,           -- when in the sleep they may come
		Most = 14, Alive = 10,              -- foes in all, and at once
		SecondWave = 20,                    -- after this long, or once 2 are left
		Warning = 1.6, Safe = 2.5,          -- the horn before the first foe; untouchable on waking
		Hard = 120,                         -- the longest a raid may last
		Gold = 15, GoldPerFloor = 5,
	},
	-- both kinds of raid on other heroes
	Raid = {
		FromFloor = 4,
		Hold = 8,                 -- this long at the fire takes the ember
		AtFire = 7, AtWay = 7,    -- "at the fire", "back where you came in"
		Guarded = 6,              -- a foe this near a raider stops the taking
		Grace = 3,                -- on arrival nobody can be hurt and no clock runs
		Beaten = 0.35,            -- health a fallen raider goes home with
		Offers = 3,
	},
	Saved = {
		Time = 120, Hard = 300,   -- (Hard also counts while a boon is picked)
		Reach = 4,                -- camps this many floors from the raider's are offered
		Above = 4, Below = 2,     -- how far from the raider's floor its foes may be
		Guards = 2, PerFloors = 8, PerFriend = 1, MostGuards = 6,
		Gold = 25, GoldPerFloor = 8, GearChance = 0.35,
	},
	Live = {
		Time = 60, Hard = 90,
		Reach = 6,                -- floors apart
		Again = 600,              -- before the same heroes can be raided again
		Take = 0.1, Cap = 30, CapPerFloor = 8, -- of the gold each defender carries; the most in all
		HoldGold = 10, HoldGoldPerFloor = 3,   -- for defenders who keep their ember
		Fell = 9.6, Edge = 0.07,  -- seconds of steady hits to fell anyone; most that gear changes a hit
		Ability = 0.1, AbilityEvery = 3, AbilityReach = 18,
		Up = 6, UpAt = 0.5,       -- a fallen defender rises: when, and with how much of the health they had
		Stray = 12,               -- a raider this far outside the camp's room is put back
	},
	Records = {
		Days = 14, PerBand = 40, Band = 6, -- floors in one list
		WriteEvery = 60, ReadEvery = 120,  -- per list and server
		FriendsLooked = 8, Spare = 30,     -- friends looked up; requests left for saves
		HeldEchoes = 8, EchoesPerDay = 40, -- for an owner whose shade held
		Mail = 10,
	},
}
local TUNE = Camps.TUNE

-- a camp others can find. power: 0-30, from the weapon and worn gear
export type Record = {
	id: number, name: string, class: string, look: string, gear: string, weapon: string, floor: number, power: number, at: number,
}

-- ===== sleep and monsters =====

-- that monsters find `sleepers` heroes asleep on `floor`
function Camps.raidChance(floor: number, sleepers: number): number
	local m = TUNE.Monsters
	local deep = math.clamp((floor - m.FlatUntil) / (m.DeepFloor - m.FlatUntil), 0, 1)
	return math.min(1, m.Chance + (m.DeepChance - m.Chance) * deep + m.PerSleeper * math.max(0, sleepers - 1))
end

-- an ordinary room's worth of foes, in two waves (Spawn makes them tougher for a party)
function Camps.waves(floor: number): (number, number)
	local fewest, most = GameConfig.RoomFoes(floor)
	local total = math.clamp(math.floor((fewest + most) / 2 + 0.5), 2, TUNE.Monsters.Most)
	return math.ceil(total / 2), total // 2
end

-- ===== records =====

local function whole(v: any, low: number, high: number): number
	if type(v) ~= "number" or v ~= v then return low end
	return math.clamp(math.floor(v), low, high)
end

-- a display name that is safe in a notice: no markup, no control characters, 20 letters
function Camps.cleanName(raw: any): string
	if type(raw) ~= "string" or #raw > 200 or not utf8.len(raw) then return "A hero" end
	local s = (raw:gsub("[%c<>&]", ""))
	local cut = utf8.offset(s, 21)
	if cut then s = s:sub(1, cut - 1) end
	s = s:match("^%s*(.-)%s*$") or ""
	return s ~= "" and s or "A hero"
end

local function cleanId(v: any): number?
	if type(v) ~= "number" or v ~= v or v == 0 or v % 1 ~= 0 or math.abs(v) > 2 ^ 53 then return nil end
	return v
end

-- anything (a store, another server) into a camp that can be raided, or nil
function Camps.clean(raw: any, now: number): Record?
	local base = Shades.clean(raw)
	local id = base and cleanId(raw.id)
	if not base or not id then return nil end
	return {
		id = id, name = Camps.cleanName(raw.name), class = base.class, look = base.look, gear = base.gear, weapon = base.weapon,
		floor = base.floor, power = whole(raw.power, 0, 30), at = math.min(base.at, now),
	}
end

-- the list a floor's camps are kept in, and those a raider looks through
function Camps.band(floor: number): number
	return (math.max(1, floor) - 1) // TUNE.Records.Band
end
function Camps.bandsNear(floor: number): { number }
	local low, high = Camps.band(floor - TUNE.Saved.Reach), Camps.band(floor + TUNE.Saved.Reach)
	local out = {}
	for b = low, high do table.insert(out, b) end
	return out
end

-- a stored list with new camps put in: one a hero, none too old, newest first.
-- `gone`: heroes who don't want theirs kept any more
function Camps.merge(old: any, new: { any }, now: number, gone: { [number]: boolean }?): { Record }
	local best: { [number]: Record } = {}
	local function put(raw: any)
		local r = Camps.clean(raw, now)
		if not r or now - r.at > TUNE.Records.Days * 86400 or (gone and gone[r.id]) then return end
		local had = best[r.id]
		if not had or r.at >= had.at then best[r.id] = r end
	end
	if type(old) == "table" then
		for _, raw in old do put(raw) end
	end
	for _, raw in new do put(raw) end
	local out: { Record } = {}
	for _, r in best do table.insert(out, r) end
	table.sort(out, function(a, b) return a.at > b.at or (a.at == b.at and a.id < b.id) end)
	for i = #out, TUNE.Records.PerBand + 1, -1 do out[i] = nil end
	return out
end

-- Outlaws' camps fill the list when too few heroes' camps are near. They belong to
-- no player (id 0): nobody is told, and the list says what they are.
local OUTLAWS = { "Old Marrek", "Black Sela", "Gaunt Osric", "Widow Thorne", "One-Eyed Pell", "Crooked Hobb", "Ash Dorran", "Quiet Isolde" }
local OUTLAW_CLASSES = { "Warrior", "Mage", "Ranger", "Assassin", "Berserker", "Reaper", "Lamplighter", "Hollow" }
-- `roll`: 0-1. `taken`: names on the list already
function Camps.outlaw(floor: number, roll: () -> number, taken: { [string]: boolean }?): Record
	local first = math.floor(roll() * #OUTLAWS)
	local name = OUTLAWS[first % #OUTLAWS + 1]
	for i = 0, #OUTLAWS - 1 do
		name = OUTLAWS[(first + i) % #OUTLAWS + 1]
		if not taken or not taken[name] then break end
	end
	local at = math.max(TUNE.Raid.FromFloor, floor + math.floor(roll() * 4) - 1)
	local base = Shades.clean({ class = OUTLAW_CLASSES[math.floor(roll() * #OUTLAW_CLASSES) % #OUTLAW_CLASSES + 1], floor = at, at = 0 }) :: any
	return {
		id = 0, name = name, class = base.class, look = base.look, gear = base.gear, weapon = base.weapon,
		floor = at, power = 0, at = 0,
	}
end

-- Which saved camps to offer, best first: payback, then friends, then others near
-- this depth, sooner the nearer and newer they are. `jitter` (0-1) varies them.
type Wish = { floor: number, now: number, want: number, never: { [number]: boolean }, friends: { [number]: boolean }, payback: number?, jitter: (() -> number)? }
function Camps.pick(found: { Record }, o: Wish): { Record }
	local rank: { [Record]: number } = {}
	local newest: { [number]: Record } = {}
	for _, r in found do
		local had = newest[r.id]
		if not o.never[r.id] and (not had or had.at < r.at) then newest[r.id] = r end
	end
	local list: { Record } = {}
	for _, r in newest do
		local apart = math.abs(r.floor - o.floor)
		local owed = r.id == o.payback
		if not owed and apart > TUNE.Saved.Reach then continue end
		local n = apart + (o.now - r.at) / 86400 * 0.5 + (o.jitter and o.jitter() * 2 or 0)
		rank[r] = owed and -1 or o.friends[r.id] and n or 1000 + n
		table.insert(list, r)
	end
	table.sort(list, function(a, b) return rank[a] < rank[b] end)
	for i = #list, o.want + 1, -1 do list[i] = nil end
	return list
end

-- ===== raids =====

-- the floor whose foes hold a saved camp, for a raider on `mine`
function Camps.raidFloor(camp: number, mine: number): number
	return math.max(TUNE.Raid.FromFloor, math.clamp(camp, mine - TUNE.Saved.Above, mine + TUNE.Saved.Below))
end
-- the foes beside the owner's shade
function Camps.guards(floor: number, heroes: number): number
	local s = TUNE.Saved
	return math.min(s.MostGuards, s.Guards + floor // s.PerFloors + s.PerFriend * math.max(0, heroes - 1))
end
-- how much stronger or weaker the owner's gear makes their shade
function Camps.shadeMult(power: number): number
	return 0.9 + 0.2 * math.clamp(power / 30, 0, 1)
end

-- Why a group can't set out from its camp, in words for its leader; nil when it can.
export type Ready = {
	floor: number, daily: boolean?, leads: boolean, raided: boolean?, fight: boolean?, down: boolean?, choosing: boolean?,
	asleep: boolean?, busy: boolean?,
}
function Camps.whyNoRaid(s: Ready): string?
	if s.daily then return "There are no raids in a run that everyone shares." end
	if s.floor < TUNE.Raid.FromFloor then return ("Raids start on floor %d."):format(TUNE.Raid.FromFloor) end
	if not s.leads then return "Only the party's leader can call a raid." end
	if s.raided then return "You have raided on this floor already." end
	if s.fight then return "Not while a fight is on." end
	if s.down then return "Get everyone on their feet first." end
	if s.choosing then return "Someone still has a boon to pick." end
	if s.asleep then return "Someone is asleep." end
	if s.busy then return "Not right now." end
	return nil
end

-- can this group's camp be raided live by heroes on floor `from`?
export type Target = { floor: number, daily: boolean?, on: boolean, fight: boolean?, away: boolean?, down: boolean?, busy: boolean?, since: number }
function Camps.canRaidLive(s: Target, from: number): boolean
	return not s.daily and s.on and not s.fight and not s.away and not s.down and not s.busy
		and s.floor >= TUNE.Raid.FromFloor and from >= TUNE.Raid.FromFloor
		and math.abs(s.floor - from) <= TUNE.Live.Reach and s.since >= TUNE.Live.Again
end

-- Who can take the ember: a raider at the fire with no foe on them does (first
-- answer); one who stands there with a foe too near does not (second).
function Camps.reach(raiders: { Vector3 }, foes: { Vector3 }, fire: Vector3): (boolean, boolean)
	local held = false
	for _, at in raiders do
		if (at - fire).Magnitude > TUNE.Raid.AtFire then continue end
		local free = true
		for _, foe in foes do
			if (foe - at).Magnitude <= TUNE.Raid.Guarded then free = false end
		end
		if free then return true, false end
		held = true
	end
	return false, held
end

-- One look at a raid, `dt` seconds after the last. Says how it ends, once it does:
-- "won" (out with the ember, or every guard is beaten), "held" (no raider stands)
-- or "time" (the camp held out).
export type Raid = { left: number, ember: number, taken: boolean }
export type Look = { live: boolean, raiders: number, foes: number, atFire: boolean, home: boolean }
function Camps.advance(s: Raid, v: Look, dt: number): string?
	if v.raiders <= 0 then return "held" end
	if not v.live and v.foes <= 0 then return "won" end
	if v.atFire and not s.taken then
		s.ember = math.min(TUNE.Raid.Hold, s.ember + dt)
		s.taken = s.ember >= TUNE.Raid.Hold - 1e-6
	end
	if s.taken and v.home then return "won" end
	s.left -= dt
	return s.left <= 0 and "time" or nil
end

-- What one hit in a live raid takes, as a share of the target's max health.
-- Steady hits fell anyone in about Fell seconds with any weapon: slow ones hit
-- harder. `interval` is the attacker's own time between attacks, so attack speed
-- gives nothing; gear moves it by Edge at most.
function Camps.hitShare(interval: number, mine: number, theirs: number): number
	local l = TUNE.Live
	local t = math.clamp(interval, 0.15, 2)
	return t / (l.Fell + t) * (1 + l.Edge * math.clamp((mine - theirs) / 15, -1, 1))
end

-- the gold taken from each defender: a tenth of what they carry, capped in all
function Camps.loot(carried: { number }, floor: number): ({ number }, number)
	local l = TUNE.Live
	local cap = l.Cap + l.CapPerFloor * floor
	local all = 0
	for _, g in carried do all += math.max(0, g) * l.Take end
	local scale = all > cap and cap / all or 1
	local out, total = {}, 0
	for i, g in carried do
		out[i] = math.floor(math.max(0, g) * l.Take * scale + 1e-6)
		total += out[i]
	end
	return out, total
end
-- shared between the raiders, to the last coin
function Camps.split(total: number, heroes: number): { number }
	local out = {}
	for i = 1, heroes do out[i] = total // heroes + (i <= total % heroes and 1 or 0) end
	return out
end

-- The health a hero goes on with after a raid. Raiders chose the fight: they keep
-- their wounds, and one who fell has Beaten of their health, but never more than
-- they came with (a lost raid is no healer). Defenders did not choose it: whatever
-- the raid cost them is given back.
function Camps.healthAfter(raider: boolean, fell: boolean, now: number, start: number, max: number): number
	local h = now
	if not raider then
		h = math.max(now, start)
	elseif fell then
		h = math.min(start, max * TUNE.Raid.Beaten)
	end
	return math.clamp(h, 1, math.max(1, max))
end

-- what a fallen defender gets up with
function Camps.riseHealth(start: number, max: number): number
	return math.clamp(start * TUNE.Live.UpAt, 1, math.max(1, max))
end

function Camps.purse(t: { Gold: number, GoldPerFloor: number }, floor: number): number
	return t.Gold + t.GoldPerFloor * floor
end

-- Echoes for `held` raids beaten off, with `had` already paid today
function Camps.heldEchoes(held: number, had: number): number
	local r = TUNE.Records
	return math.clamp(held * r.HeldEchoes, 0, math.max(0, r.EchoesPerDay - had))
end

return Camps
