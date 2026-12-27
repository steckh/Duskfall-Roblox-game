--!strict
-- CampRaids
-- A group leaves its own camp to raid another one (rules and numbers: Shared/Camps).
--   * saved camp: a clearing built on a free plot, held by its owner's shade and a
--     few foes of that floor. Its owner need not be online and loses nothing.
--   * live camp: another run in this server. Only here, and only between the two
--     sides, can heroes hit each other, by rules that make gear matter little.
-- Nobody dies on a raid: Fell catches the blow that would kill. One way out for
-- everything, `finish`: it stands everyone up, sends raiders home, settles gold
-- and takes the clearing away. "void" means nothing was won, lost or used up.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Camps = require(ReplicatedStorage.Shared.Camps)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local Net = require(ReplicatedStorage.Shared.Net)
local Shades = require(ReplicatedStorage.Shared.Shades)
local Util = require(ReplicatedStorage.Shared.Util)
local ServerEvents = require(script.Parent.ServerEvents)

local CampRaids = {}
local services

local TUNE = Camps.TUNE
local STEP = 0.2
local FLAT = Vector3.new(1, 0, 1)

-- One hero in a raid. Tests put a stand-in on the other side: no player, but a
-- body and a run state of its own.
type Hero = {
	player: Player?, body: Model?, name: string, rs: any, raider: boolean, start: number, power: number,
	out: boolean, downFor: number, interval: number, hits: { [any]: number }, castAt: number, told: string?,
	gone: boolean?, -- left the raid before its end
}

local raids: { [any]: boolean } = {}
local raidOf: { [Player]: any } = {}
local settingOut: { [number]: boolean } = {}   -- runs whose raid is being built
local offers: { [Player]: any } = {}           -- the camps last shown to a leader
local asking: { [Player]: boolean } = {}
local raidedAt: { [number]: number } = {}      -- user id -> when their camp was last raided live

local function tell(player: Player?, text: string, rarity: string?)
	if player and player.Parent then
		Net:Get(Net.Names.Notify):FireClient(player, { text = text, rarity = rarity or "Common" })
	end
end
local function send(player: Player?, data: any)
	if player and player.Parent then Net:Get(Net.Names.CampState):FireClient(player, data) end
end
local function feel(h: Hero, data: any)
	if h.player then Net:Get(Net.Names.CombatFeedback):FireClient(h.player, data) end
end

local function bodyOf(h: Hero): (Humanoid?, BasePart?)
	local char = h.body or (h.player and h.player.Character)
	return Util.getHumanoid(char), Util.getRoot(char)
end
local function hold(h: Hero, seconds: number) -- nothing can hurt them
	if h.player then services.CombatService.Evade(h.player, seconds) end
end

local function newHero(player: Player, raider: boolean): Hero
	local hum = Util.getHumanoid(player.Character)
	return {
		player = player, name = Camps.cleanName(player.DisplayName), rs = services.RunManager:GetRunState(player), raider = raider,
		start = hum and hum.Health or 1, power = services.CampService:PowerOf(player),
		out = false, downFor = 0, interval = 0.5, hits = {}, castAt = -math.huge,
	}
end
-- a hero that isn't a player, for tests
function CampRaids.StandIn(body: Model, rs: any, raider: boolean, power: number): Hero
	local hum = Util.getHumanoid(body)
	return {
		body = body, name = body.Name, rs = rs, raider = raider, start = hum and hum.Health or 1, power = power,
		out = false, downFor = 0, interval = 0.5, hits = {}, castAt = -math.huge,
	}
end

-- ===== moving heroes ========================================================

-- Held still until their device has the ground, as on a new floor. `far`: another
-- place altogether, so the screen goes dark for a moment and the light changes
-- (`host`: the run state of those whose floor it is, if it is another run's).
local function move(h: Hero, to: CFrame, floor: number, far: boolean, host: any?)
	local _, root = bodyOf(h)
	if not root then return end
	root.AssemblyLinearVelocity = Vector3.zero
	h.rs.SafeCFrame = to
	local player = h.player
	if not player then
		root.CFrame = to
		return
	end
	h.rs.FloorToken = (h.rs.FloorToken or 0) + 1
	local token = h.rs.FloorToken
	root.Anchored = true
	root.CFrame = to
	task.spawn(function() pcall(function() player:RequestStreamAroundAsync(to.Position, 3) end) end)
	if far then services.LightingController:ApplyCave(player, floor, host) end
	send(player, { kind = "moved", far = far })
	task.delay(6, function() services.RunManager:FloorReady(player, token) end)
end

local function beside(at: Vector3, toward: Vector3, i: number): CFrame
	local ahead = (toward - at) * FLAT
	ahead = ahead.Magnitude > 0.1 and ahead.Unit or Vector3.zAxis
	local spot = at + ahead:Cross(Vector3.yAxis) * (({ 0, 3.5, -3.5, 0 })[(i - 1) % 4 + 1]) + Vector3.new(0, 3.5, 0)
	if i % 4 == 0 then spot -= ahead * 3.5 end
	return CFrame.lookAt(spot, spot + ahead)
end

-- ===== down, and up again ===================================================

local function knockOut(h: Hero)
	h.out = true
	h.downFor = 0
	-- (not the "Downed" of a run: no feather, no revive, no way to die)
	h.rs.Downed = true
	h.rs._knockedOut = true
	local hum, root = bodyOf(h)
	if hum then hum.Health = 1 end
	if root then
		root.Anchored = true
		root.CFrame = root.CFrame * CFrame.new(0, -2, 0) * CFrame.Angles(math.rad(-90), 0, 0)
	end
	hold(h, 1)
	feel(h, { kind = "hurt", amount = 0 })
end

local function standUp(h: Hero)
	if not h.out then return end
	h.out = false
	h.rs.Downed = false
	h.rs._knockedOut = nil
	local _, root = bodyOf(h)
	if not root then return end
	local ahead = root.CFrame.UpVector * FLAT
	local at = root.Position + Vector3.new(0, 2.2, 0)
	root.CFrame = ahead.Magnitude > 0.1 and CFrame.lookAt(at, at + ahead) or CFrame.new(at)
	root.Anchored = false
end

-- The blow would have killed this hero. On a raid it knocks them out, and this
-- answers true (CombatService:ApplyDamageToPlayer asks).
function CampRaids:Fell(player: Player): boolean
	local r = raidOf[player]
	local h = r and r.heroOf[player]
	if not h then return false end
	local char = player.Character
	if not h.out and not (char and char:FindFirstChildOfClass("ForceField")) then knockOut(h) end
	return true
end

-- one hero is through with the raid: their health by the rule, and on their feet
local function release(h: Hero, void: boolean)
	local fell = h.out
	standUp(h)
	local hum = bodyOf(h)
	-- (not a body that belongs to another run by now)
	local same = h.player == nil or services.RunManager:GetRunState(h.player) == h.rs
	if hum and hum.Health > 0 and same then
		hum.Health = Camps.healthAfter(h.raider and not void, fell, hum.Health, h.start, hum.MaxHealth)
	end
	if h.player then
		raidOf[h.player] = nil
		hold(h, 2.5)
		send(h.player, { kind = "over", id = "raid" })
	end
end

-- ===== heroes against heroes (live raids) ===================================

local function mayFight(r: any, a: Hero, b: Hero): boolean
	return raids[r] == true and r.live and r.grace <= 0 and a.raider ~= b.raider and not a.out and not b.out
end

-- `share` of b's max health; true when it landed
local function strike(r: any, a: Hero, b: Hero, share: number): boolean
	if not mayFight(r, a, b) then return false end
	local hum, root = bodyOf(b)
	if not hum or not root or hum.Health <= 0 then return false end
	local player = b.player
	if player then
		local char = player.Character
		if services.UpgradeService:IsChoosing(player) or (char and char:FindFirstChildOfClass("ForceField")) then return false end
		if services.CombatService.Untouchable(player) then
			feel(b, { kind = "evade", position = root.Position })
			return false
		end
		local guard = b.rs.Counter
		if guard and os.clock() < guard.untilT then -- a raised guard stops one blow here, and answers none
			b.rs.Counter = nil
			feel(b, { kind = "ward", text = "PARRY", position = root.Position })
			return false
		end
	end
	local amount = hum.MaxHealth * share
	feel(a, { kind = "damage", amount = math.max(1, math.floor(amount)), position = root.Position + Vector3.new(0, 2, 0) })
	if amount >= hum.Health then
		knockOut(b)
		for _, h in r.heroes do tell(h.player, ("<b>%s</b> is down."):format(b.name), "Rare") end
	else
		hum.Health -= amount
		feel(b, { kind = "hurt", amount = math.floor(amount) })
	end
	return true
end

-- one attack counts once for each rival, however many shots or swings it has
local function land(r: any, a: Hero, b: Hero): boolean
	local now = os.clock()
	if now - (a.hits[b] or -math.huge) < a.interval * 0.85 then return false end
	a.hits[b] = now
	return strike(r, a, b, Camps.hitShare(a.interval, a.power, b.power))
end
CampRaids.Land = land -- (tests)

local function sees(from: BasePart, to: BasePart): boolean
	return services.EnemyService:HasLineOfSight(from.Position + Vector3.new(0, 1, 0), to.Position)
end

-- A swing or a burst (CombatService:HandlePlayerAttack). Shots are followed by
-- ProjectileService, which asks Live and Rivals and calls Hit.
function CampRaids:OnAttack(player: Player, weapon: any, dir: Vector3, interval: number)
	local r = raidOf[player]
	if not r or not r.live then return end
	local a = r.heroOf[player]
	a.interval = interval
	local _, root = bodyOf(a)
	if weapon.Type == "Ranged" or not root then return end
	local ahead = dir * FLAT
	ahead = ahead.Magnitude > 0.01 and ahead.Unit or (root.CFrame.LookVector * FLAT).Unit
	local cone = math.cos(math.rad(math.clamp(weapon.ConeAngle or 55, 38, 180)))
	for _, b in r.heroes do
		local _, at = bodyOf(b)
		if not at or not mayFight(r, a, b) then continue end
		local gap = at.Position - root.Position
		local flat = gap * FLAT
		if math.abs(gap.Y) > 8 or flat.Magnitude > (weapon.Range or 9) + 1.5 then continue end
		if weapon.Type == "Melee" and flat.Magnitude > 2 and flat.Unit:Dot(ahead) < cone then continue end
		if sees(root, at) then land(r, a, b) end
	end
end
function CampRaids:Live(player: Player): boolean
	local r = raidOf[player]
	return r ~= nil and r.live
end
function CampRaids:Rivals(player: Player, other: Player): boolean
	local r = raidOf[player]
	if not r or raidOf[other] ~= r then return false end
	return mayFight(r, r.heroOf[player], r.heroOf[other])
end
function CampRaids:Hit(player: Player, other: Player)
	local r = raidOf[player]
	if r and raidOf[other] == r then land(r, r.heroOf[player], r.heroOf[other]) end
end

-- any ability is one fixed blow to the nearest rival in front
local function onAbility(player: Player)
	local r = raidOf[player]
	if not r or not r.live then return end
	local a = r.heroOf[player]
	local l = TUNE.Live
	local _, root = bodyOf(a)
	if not root or os.clock() - a.castAt < l.AbilityEvery then return end
	local best, bestD, bestAt = nil, l.AbilityReach, nil
	for _, b in r.heroes do
		local _, at = bodyOf(b)
		if not at or not mayFight(r, a, b) then continue end
		local gap = (at.Position - root.Position) * FLAT
		if gap.Magnitude < bestD and (gap.Magnitude < 5 or gap:Dot(root.CFrame.LookVector) > 0) then
			best, bestD, bestAt = b, gap.Magnitude, at
		end
	end
	if best and bestAt and sees(root, bestAt) then
		a.castAt = os.clock()
		strike(r, a, best, l.Ability)
	end
end

-- ===== the end ==============================================================

local ENDS = {
	saved = {
		won = "You made off with an ember.", held = "You are thrown back to your own camp.",
		time = "Too slow: you are driven back to your own camp.", void = "The raid is off. You can set out again.",
	},
	raid = {
		won = "You got away with their ember.", held = "They held their camp. You go home with nothing.",
		time = "They held their camp. You go home with nothing.", void = "The raid is off. You can set out again.",
	},
	defend = {
		won = "They got away with your ember.", held = "You held your camp.", time = "You held your camp.",
		void = "The raiders are gone.",
	},
}

local function living(list: { Hero }): { Hero }
	local out = {}
	for _, h in list do
		if not h.gone then table.insert(out, h) end
	end
	return out
end

local function pay(h: Hero, gold: number)
	h.rs.Gold = (h.rs.Gold or 0) + gold
end

-- how: "won", "held", "time" or "void"
local function finish(r: any, how: string)
	if not raids[r] then return end
	raids[r] = nil
	local void = how == "void"
	local raiders, defenders = living(r.raiders), living(r.defenders)
	local first = raiders[1] and raiders[1].player
	-- gold still lying in the clearing is theirs
	if r.site then
		pcall(function() services.DropService:ClearNear(r.site.center, 200, first) end)
		for _, foe in CollectionService:GetTagged("Enemy") do
			local body = (foe :: Model).PrimaryPart
			if foe:GetAttribute("RunOwnerUserId") == r.runId and body and (body.Position - r.site.center).Magnitude < 300 then foe:Destroy() end
		end
	end

	local notes: { [Hero]: string } = {}
	if how == "won" and not r.live then
		for _, h in raiders do
			local gold = Camps.purse(TUNE.Saved, r.level)
			if h.player then gold = math.floor(gold * services.RunManager:GoldMult(h.player)) end
			pay(h, gold)
			notes[h] = (" <b>+%d gold</b>"):format(gold)
		end
	elseif how == "won" then
		local carried = {}
		for i, h in defenders do carried[i] = h.rs.Gold or 0 end
		local taken, total = Camps.loot(carried, r.level)
		for i, h in defenders do
			pay(h, -taken[i])
			notes[h] = (" <b>-%d gold</b>"):format(taken[i])
		end
		for i, gold in Camps.split(total, #raiders) do
			pay(raiders[i], gold)
			notes[raiders[i]] = (" <b>+%d gold</b>"):format(gold)
		end
	elseif r.live and not void then
		local gold = TUNE.Live.HoldGold + TUNE.Live.HoldGoldPerFloor * r.level
		for _, h in defenders do
			pay(h, gold)
			notes[h] = (" <b>+%d gold</b>"):format(gold)
		end
	end

	for i, h in raiders do
		release(h, void)
		if void then h.rs.RaidedFloor = nil end
		local fd = h.rs.Floor_
		if h.player then services.RoomController:SetRaid(h.player, false, false) end
		if fd and fd.spawnCFrame then
			move(h, fd.spawnCFrame * CFrame.new(({ 0, 4, -4, 0 })[(i - 1) % 4 + 1], 0, i > 3 and 4 or 0), h.rs.Floor, true)
		end
		if h.player and how == "won" then services.FeatService:Raid(h.player, true) end
		tell(h.player, ENDS[r.live and "raid" or "saved"][how] .. (notes[h] or ""), how == "won" and "Legendary" or "Uncommon")
	end
	for _, h in defenders do
		release(h, void)
		if h.player then services.RoomController:SetRaid(h.player, false, false) end
		if h.player and (how == "held" or how == "time") then services.FeatService:Raid(h.player, false) end
		tell(h.player, ENDS.defend[how] .. (notes[h] or ""), (how == "won" or void) and "Uncommon" or "Legendary")
	end
	if how == "won" and not r.live then
		for _, h in raiders do
			if h.player and math.random() < TUNE.Saved.GearChance then services.GearService:Drop(h.player, r.level) end
		end
	end
	if r.rec and r.rec.id ~= 0 and r.caller and not void then services.CampService:Report(r.rec.id, r.caller, how ~= "won") end
	for _, part in r.props do part:Destroy() end
	if r.site then
		r.site.model:Destroy()
		services.RunManager:GivePlot(r.plot)
	end
end

-- whatever goes wrong at the end, nobody may be left lying in a clearing
local function close(r: any, how: string)
	local ok, err = pcall(finish, r, how)
	if ok then return end
	warn("[CampRaids] end: " .. tostring(err))
	for _, h in r.heroes do
		if h.player and raidOf[h.player] == r then
			pcall(services.RoomController.SetRaid, services.RoomController, h.player, false, false)
			pcall(release, h, true)
			local fd = h.rs.Floor_
			if h.raider and fd then pcall(move, h, fd.spawnCFrame, h.rs.Floor, true) end
		end
	end
	for _, part in r.props do part:Destroy() end
	if r.site then
		r.site.model:Destroy()
		services.RunManager:GivePlot(r.plot)
	end
end

local function drop(r: any, h: Hero)
	if h.gone then return end
	h.gone = true
	if h.player then services.RoomController:SetRaid(h.player, false, false) end
	release(h, false)
	-- (the others of their run are still at it)
	for _, other in living(r.heroes) do
		if other.player and other.raider == h.raider then
			services.RoomController:SetRaid(other.player, h.raider, r.live)
			break
		end
	end
end
-- With one side gone there is no raid. Raiders who walk out have lost it;
-- defenders who do leave nothing to win.
local function sideGone(r: any): boolean
	if #living(r.raiders) == 0 then
		close(r, "held")
	elseif r.live and #living(r.defenders) == 0 then
		close(r, "void")
	else
		return false
	end
	return true
end

-- this hero's run ends, is saved, or moves on (CampService:Settle)
function CampRaids:Leave(player: Player)
	offers[player] = nil
	local r = raidOf[player]
	if not r then return end
	drop(r, r.heroOf[player])
	sideGone(r)
end

-- ===== while it lasts =======================================================

local function guardsOf(r: any): { Model }
	local out = {}
	for _, foe in CollectionService:GetTagged("Enemy") do
		if foe:GetAttribute("RunOwnerUserId") ~= r.runId then continue end
		local hum, body = foe:FindFirstChildOfClass("Humanoid"), (foe :: Model).PrimaryPart
		if hum and hum.Health > 0 and body and (body.Position - r.site.center).Magnitude < 300 then table.insert(out, foe :: Model) end
	end
	return out
end

local function show(r: any, blocked: boolean, foes: number)
	for _, h in living(r.heroes) do
		if not h.player then continue end
		local _, root = bodyOf(h)
		local far = not h.raider and root ~= nil and (root.Position - r.fire).Magnitude > 40
		local view = {
			kind = "event", id = r.live and (h.raider and "raid" or "defend") or "saved", name = r.name[h.raider],
			left = math.max(0, math.ceil(r.state.left)), frac = math.floor(r.state.ember / TUNE.Raid.Hold * 20) / 20,
			taken = r.state.taken, blocked = blocked, out = h.out, foes = foes, far = far,
			at = (h.raider and r.state.taken) and r.way or r.fire,
		}
		local key = ("%d/%s/%s/%s/%s/%d/%s"):format(view.left, tostring(view.frac), tostring(view.taken), tostring(blocked), tostring(h.out), foes, tostring(far))
		if h.told ~= key then
			h.told = key
			send(h.player, view)
		end
	end
end

local function tend(r: any, dt: number)
	for _, h in living(r.heroes) do
		local hum, root = bodyOf(h)
		if h.player and services.RunManager:GetRunState(h.player) ~= h.rs or not hum or not root or hum.Health <= 0 or h.rs.Alive == false then
			drop(r, h)
		elseif h.player and services.RoomController:FightOn(h.player) then
			close(r, "void") -- a fight of their own has begun
			return
		end
	end
	if sideGone(r) then return end
	for _, h in living(r.heroes) do
		if h.out then hold(h, 1) end
	end
	r.hard += dt
	if r.hard > (r.live and TUNE.Live.Hard or TUNE.Saved.Hard) then
		close(r, "time")
		return
	end
	if not r.live and services.EnemyService:IsOwnerFrozen(r.runId) then return end -- a boon is being picked
	if r.grace > 0 then
		r.grace -= dt
		show(r, false, r.live and 0 or #guardsOf(r))
		return
	end

	local up: { Vector3 }, foes: { Vector3 }, home = {}, {}, false
	for _, h in living(r.heroes) do
		local hum, root = bodyOf(h)
		if not hum or not root then continue end
		if h.out then
			h.downFor += dt
			if not h.raider and h.downFor >= TUNE.Live.Up then
				standUp(h)
				hum.Health = Camps.riseHealth(h.start, hum.MaxHealth)
				hold(h, 2)
			end
			continue
		end
		local at = root.Position
		if h.raider and r.live then
			-- the raid is for the camp, not for the rest of their floor
			local room, s = r.room, TUNE.Live.Stray
			if at.X < room.triggerMin.X - s or at.X > room.triggerMax.X + s or at.Z < room.triggerMin.Z - s or at.Z > room.triggerMax.Z + s then
				move(h, beside(r.way, r.fire, 1), r.level, false)
				at = r.way
			end
		end
		if h.raider then
			table.insert(up, at)
			if ((at - r.way) * FLAT).Magnitude <= TUNE.Raid.AtWay then home = true end
		else
			table.insert(foes, at)
		end
	end
	if not r.live then
		for _, foe in guardsOf(r) do table.insert(foes, (foe.PrimaryPart :: BasePart).Position) end
	end
	local atFire, blocked = Camps.reach(up, foes, r.fire)
	local had = r.state.taken
	local over = Camps.advance(r.state, { live = r.live, raiders = #up, foes = #foes, atFire = atFire, home = home }, dt)
	if r.state.taken and not had then
		for _, h in living(r.heroes) do
			tell(h.player, h.raider and "<b>You have the ember!</b> Get back to where you came in." or "<b>They have your ember!</b> Stop them.", "Epic")
		end
	end
	if over then close(r, over) else show(r, blocked, #foes) end
end

local function begin(r: any)
	r.heroes = {}
	r.heroOf = {}
	for _, list in { r.raiders, r.defenders } do
		for _, h in list do
			table.insert(r.heroes, h)
			if h.player then
				r.heroOf[h.player] = h
				raidOf[h.player] = r
				services.RoomController:SetRaid(h.player, h.raider, r.live)
			end
			hold(h, TUNE.Raid.Grace + 1)
		end
	end
	r.grace, r.hard = TUNE.Raid.Grace, 0
	r.state = { left = r.live and TUNE.Live.Time or TUNE.Saved.Time, ember = 0, taken = false }
	raids[r] = true
	for i, h in r.raiders do
		h.rs.RaidedFloor = h.rs.Floor
		move(h, beside(r.way, r.fire, i), r.level, true, r.live and r.defenders[1].rs or nil)
		if h.player then services.CampService:Record(h.player) end
	end
	task.spawn(function()
		local last = os.clock()
		while raids[r] do
			task.wait(STEP)
			local now = os.clock()
			local dt = math.min(now - last, 1)
			last = now
			if not raids[r] then return end
			local ok, err = pcall(tend, r, dt)
			if not ok then
				warn("[CampRaids] " .. tostring(err))
				close(r, "void")
			end
		end
	end)
end

-- ===== setting out ==========================================================

function CampRaids:Active(player: Player): boolean
	return raidOf[player] ~= nil or settingOut[services.RunManager:RunId(player)] == true
end

-- why this hero can't call a raid now; nil when they can
function CampRaids:WhyNot(player: Player): string?
	local rs = services.RunManager:GetRunState(player)
	if not rs then return "Not right now." end
	local members = services.RunManager:Members(player)
	local leader = services.PartyService:Leader(player)
	if not table.find(members, leader) then leader = members[1] end
	local s: Camps.Ready = {
		floor = rs.Floor, daily = rs.Contest ~= nil or rs.Daily ~= nil and rs.Daily ~= false, leads = leader == player,
		fight = services.RoomController:FightOn(player), asleep = services.CampService:AnyAsleep(services.RunManager:RunId(player)),
		busy = rs.Floor_ == nil or services.RunManager:IsMoving(player) or CampRaids:Active(player),
	}
	for _, p in members do
		local m = services.RunManager:GetRunState(p)
		if m.RaidedFloor == rs.Floor then s.raided = true end
		if m.Downed then s.down = true end
		if services.UpgradeService:IsChoosing(p) then s.choosing = true end
	end
	return Camps.whyNoRaid(s)
end

-- can the run `id` be raided live by heroes on `floor`?
local function isTarget(id: number, floor: number): boolean
	local folk = services.RunManager:MembersOf(id)
	local rs = folk[1] and services.RunManager:GetRunState(folk[1])
	if not rs or not rs.Floor_ then return false end
	local room = rs.Floor_.rooms[rs.Floor_.spawnRoomId]
	local t: Camps.Target = {
		floor = rs.Floor, daily = rs.Contest ~= nil or rs.Daily ~= nil and rs.Daily ~= false, on = true, since = math.huge,
		busy = services.RunManager:IsMoving(folk[1]) or not room or not room.camp or not room.entered,
	}
	for _, p in folk do
		local m = services.RunManager:GetRunState(p)
		if not services.CampService:RaidsOn(p) then t.on = false end
		if services.RoomController:FightOn(p) then t.fight = true end
		if CampRaids:Active(p) then t.away = true end
		if m.Downed then t.down = true end
		if services.UpgradeService:IsChoosing(p) then t.busy = true end
		t.since = math.min(t.since, os.clock() - (raidedAt[p.UserId] or -math.huge))
	end
	return Camps.canRaidLive(t, floor)
end

local function findCamps(player: Player): { any }
	local rs = services.RunManager:GetRunState(player)
	local members = services.RunManager:Members(player)
	local mine = services.RunManager:RunId(player)
	-- saved ones first in time, not in the list: reading them takes a moment
	local saved, friends, owed = services.CampService:SavedCamps(player, members, rs.Floor, TUNE.Raid.Offers)
	local list: { any } = {}
	local on = true
	for _, p in members do on = on and services.CampService:RaidsOn(p) end
	if on then
		for _, id in services.RunManager:RunIds() do
			if id == mine or not isTarget(id, rs.Floor) then continue end
			local folk = services.RunManager:MembersOf(id)
			local them = services.RunManager:GetRunState(folk[1])
			table.insert(list, {
				live = true, runId = id, floorData = them.Floor_, id = folk[1].UserId, name = Camps.cleanName(folk[1].DisplayName),
				class = them.ClassId, floor = them.Floor, heroes = #folk, tag = "live",
			})
		end
	end
	table.sort(list, function(a, b)
		if (a.id == owed) ~= (b.id == owed) then return a.id == owed end
		return math.abs(a.floor - rs.Floor) < math.abs(b.floor - rs.Floor)
	end)
	for _, rec in saved do
		local here = false
		for _, c in list do here = here or c.id == rec.id end
		if here then continue end
		local c = {
			rec = rec, id = rec.id, name = rec.name, class = rec.class, floor = rec.floor, heroes = 1,
			tag = rec.id == owed and "payback" or friends[rec.id] and "friend" or nil,
		}
		-- a debt is settled first
		if c.tag == "payback" then table.insert(list, 1, c) else table.insert(list, c) end
	end
	for i = #list, TUNE.Raid.Offers + 1, -1 do list[i] = nil end
	local names: { [string]: boolean } = {}
	for _, c in list do names[c.name] = true end
	while #list < TUNE.Raid.Offers do
		local rec = Camps.outlaw(rs.Floor, math.random, names)
		names[rec.name] = true
		table.insert(list, { rec = rec, id = 0, name = rec.name, class = rec.class, floor = rec.floor, heroes = 1, tag = "outlaw" })
	end
	return list
end

-- show the leader up to three camps
function CampRaids:Offer(player: Player)
	local why = CampRaids:WhyNot(player)
	if why then
		send(player, { kind = "camps", camps = {}, why = why })
		return
	end
	if asking[player] then return end
	asking[player] = true
	local rs = services.RunManager:GetRunState(player)
	local on = rs.Floor_
	local ok, list = pcall(findCamps, player)
	asking[player] = nil
	if not ok then
		warn("[CampRaids] camps: " .. tostring(list))
		list = {}
	end
	if not player.Parent or services.RunManager:GetRunState(player) ~= rs or rs.Floor_ ~= on then return end
	offers[player] = { on = on, list = list }
	local views = {}
	for i, c in list :: { any } do
		views[i] = { name = c.name, class = c.class, floor = c.floor, heroes = c.heroes, tag = c.tag }
	end
	send(player, { kind = "camps", camps = views })
end

function CampRaids:Choose(player: Player, n: number)
	local rs = services.RunManager:GetRunState(player)
	local o = offers[player]
	local c = o and rs and o.on == rs.Floor_ and o.list[n]
	if not c then return end
	local why = CampRaids:WhyNot(player)
	if why then
		tell(player, why)
		return
	end
	offers[player] = nil
	if c.live then CampRaids:RaidLive(player, c) else CampRaids:RaidSaved(player, c.rec) end
end

local function raidersOf(player: Player): { Hero }
	local out = {}
	for _, p in services.RunManager:Members(player) do table.insert(out, newHero(p, true)) end
	return out
end

-- Raid a saved camp. Building it yields; false when it came to nothing.
function CampRaids:RaidSaved(player: Player, rec: Camps.Record): boolean
	local rs = services.RunManager:GetRunState(player)
	local id, floorData = services.RunManager:RunId(player), rs.Floor_
	local level = Camps.raidFloor(rec.floor, rs.Floor)
	settingOut[id] = true
	local plot, origin = services.RunManager:TakePlot()
	local ok, site = pcall(function()
		return services.FloorGenerator:BuildCampsite(level, math.random(1, 2 ^ 30), origin)
	end)
	settingOut[id] = nil
	if not ok then warn("[CampRaids] build: " .. tostring(site)) end
	local why = CampRaids:WhyNot(player)
	if not ok or why or rs.Floor_ ~= floorData or services.RunManager:GetRunState(player) ~= rs then
		if ok then site.model:Destroy() end
		services.RunManager:GivePlot(plot)
		if services.RunManager:GetRunState(player) == rs then tell(player, why or "The way to that camp is lost.") end
		return false
	end

	local raiders = raidersOf(player)
	local fire: Vector3 = site.camp.fire
	local r: any = {
		live = false, runId = id, caller = player, rec = rec, level = level, plot = plot, site = site, raiders = raiders, defenders = {},
		fire = fire, way = site.way, props = {}, name = { [true] = rec.name },
	}
	begin(r)
	-- the owner's shade by the fire, foes of the floor round it
	local owner: any = table.clone(rec)
	owner.gold = 0
	local def = Shades.foe(owner, rec.id == 0 and rec.name or rec.name .. "'s Shade", level)
	def.MaxHealth *= Camps.shadeMult(rec.power)
	def.Damage *= Camps.shadeMult(rec.power)
	local shade = services.EnemyService:Spawn("Shade", fire + Vector3.new(0, 2, -5), level, id, { noElite = true, def = def })
	if shade then services.ShadeService.Dress(shade, { def = def, rec = owner, line = "guards this camp" }) end
	local pool = Enemies.poolForFloor(level)
	local n = Camps.guards(level, #raiders)
	for i = 1, n do
		local a = math.pi * (1 + (i - 0.5) / n) -- the side the raiders come from
		services.EnemyService:Spawn(pool[math.random(#pool)], fire + Vector3.new(math.cos(a) * 13, 2, math.sin(a) * 13), level, id)
	end
	if #guardsOf(r) == 0 then
		close(r, "void")
		return false
	end
	for _, h in raiders do
		tell(h.player, ("<b>%s's camp.</b> Take the ember and get out, or beat every guard."):format(rec.name), "Epic")
	end
	return true
end

-- open ground at the edge of a camp's room, as far from its heroes as can be
local function edgeOf(room: any, heroes: { Vector3 }): Vector3
	local fire = room.camp.fire
	local best, bestD = nil, -1
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { workspace.Enemies }
	for _, spot in room.spawnPoints do
		if ((spot - fire) * FLAT).Magnitude < 25 then continue end
		local hit = workspace:Raycast(spot + Vector3.new(0, 4, 0), Vector3.new(0, -14, 0), params)
		if not hit or hit.Normal.Y < 0.7 or math.abs(hit.Position.Y - fire.Y) > 2.5 then continue end
		local d = math.huge
		for _, at in heroes do d = math.min(d, (at - spot).Magnitude) end
		if d > bestD then best, bestD = hit.Position, d end
	end
	if best then return best end
	-- a doorway is always clear
	local door = room.doorCenters[room.doorways[1].dir]
	local inward = ((room.center - door) * FLAT).Unit
	return Vector3.new(door.X, fire.Y, door.Z) + inward * 10
end

-- The raid itself, from two sides that are ready (tests bring a stand-in for one).
function CampRaids:StartLive(raiders: { Hero }, defenders: { Hero }, room: any, level: number, caller: Player?): any
	local stand = {}
	for _, h in defenders do
		local _, root = bodyOf(h)
		if root then table.insert(stand, root.Position) end
	end
	local way = edgeOf(room, stand)
	local disc = Instance.new("Part")
	disc.Name = "WayBack"
	disc.Shape = Enum.PartType.Cylinder
	disc.Size = Vector3.new(0.3, 11, 11)
	disc.CFrame = CFrame.new(way + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.rad(90))
	disc.Color = Color3.fromRGB(110, 230, 255)
	disc.Material = Enum.Material.Neon
	disc.Transparency = 0.55
	disc.Anchored = true
	disc.CanCollide = false
	disc.CanQuery = false
	disc.CanTouch = false
	disc.Parent = workspace
	local r: any = {
		live = true, caller = caller, level = level, room = room, raiders = raiders, defenders = defenders,
		fire = room.camp.fire, way = way, props = { disc }, name = { [true] = defenders[1].name, [false] = raiders[1].name },
	}
	begin(r)
	for _, h in defenders do
		send(h.player, { kind = "horn" })
		tell(h.player, ("<b>Your camp is being raided by %s!</b>"):format(raiders[1].name), "Legendary")
	end
	for _, h in raiders do
		tell(h.player, ("<b>%s's camp.</b> Take the ember and get back out."):format(defenders[1].name), "Epic")
	end
	return r
end

function CampRaids:RaidLive(player: Player, c: any): boolean
	local rs = services.RunManager:GetRunState(player)
	local folk = services.RunManager:MembersOf(c.runId)
	local them = folk[1] and services.RunManager:GetRunState(folk[1])
	local on = true
	for _, p in services.RunManager:Members(player) do on = on and services.CampService:RaidsOn(p) end
	if not on or not them or them.Floor_ ~= c.floorData or not isTarget(c.runId, rs.Floor) then
		tell(player, "That camp can't be raided any more.")
		return false
	end
	services.CampService:WakeAll(c.runId, "raid")
	local raiders, defenders = raidersOf(player), {}
	for _, p in folk do
		table.insert(defenders, newHero(p, false))
		local id = p.UserId
		local now = os.clock()
		raidedAt[id] = now
		task.delay(TUNE.Live.Again + 5, function()
			if raidedAt[id] == now then raidedAt[id] = nil end
		end)
	end
	CampRaids:StartLive(raiders, defenders, them.Floor_.rooms[them.Floor_.spawnRoomId], them.Floor, player)
	return true
end

-- a defender elsewhere on the floor is brought to the fire
function CampRaids:Defend(player: Player)
	local r = raidOf[player]
	local h = r and r.heroOf[player]
	if not h or h.raider or h.out or services.RoomController:FightOn(player) then return end
	local _, root = bodyOf(h)
	if not root or (root.Position - r.fire).Magnitude <= 40 then return end
	local toward = ((r.room.center - r.fire) * FLAT).Unit
	move(h, beside(r.fire + toward * 6, r.way, 1), r.level, false)
	hold(h, 1)
end

-- ===== for tests =====

function CampRaids:Of(player: Player): any return raidOf[player] end
function CampRaids:Close(r: any, how: string) close(r, how) end
function CampRaids.NewHero(player: Player, raider: boolean): Hero return newHero(player, raider) end
function CampRaids:Count(): number
	local n = 0
	for _ in raids do n += 1 end
	return n
end

function CampRaids:Init(s)
	services = s
	ServerEvents.AbilityUsed:Connect(onAbility)
	Players.PlayerRemoving:Connect(function(player)
		-- (after RunManager has saved or ended the run, which leaves the raid too)
		task.defer(function()
			CampRaids:Leave(player)
			asking[player] = nil
		end)
	end)
end

return CampRaids
