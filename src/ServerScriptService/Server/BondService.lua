--!strict
-- BondService
-- What friends in one run do for each other (data in Shared/Bonds):
--   bond boons  UpgradeService offers them (Pick), the hooks below work them
--   combos      two heroes' abilities on one foe (AbilityService calls Landed)
--   signals     a word at a place or a gesture, passed on to the party
-- A bond holds with the friend it was made with; if they leave, with another one,
-- and with nobody left it sleeps.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Bonds = require(ReplicatedStorage.Shared.Bonds)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Net = require(ReplicatedStorage.Shared.Net)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local Util = require(ReplicatedStorage.Shared.Util)
local ServerEvents = require(script.Parent.ServerEvents)

local BondService = {}
local services

local TUNE = Bonds.TUNE

-- foe -> what heroes did to it lately; gone with the foe
type Seen = { flame: { by: Player, untilT: number }?, hits: { [Player]: number }, last: { [Player]: { element: string, at: number, amount: number } }, combo: number }
local seen: { [Model]: Seen } = setmetatable({}, { __mode = "k" }) :: any
local relayAt: { [Player]: number } = {}
local oathAt: { [Player]: number } = {}
local guarded: { [Player]: number } = {}         -- Tether: until when
local blastAt: { [string]: number } = {}         -- run and combo -> when
local signalAt: { [Player]: number } = {}

local function seenOf(enemy: Model): Seen
	local s = seen[enemy]
	if not s then
		s = { flame = nil, hits = {}, last = {}, combo = -math.huge }
		seen[enemy] = s
	end
	return s
end

-- ===== who is bound to whom =====

local function bondOf(player: Player): string?
	local rs = services.RunManager:GetRunState(player)
	return rs and Bonds.held(rs.UpgradeStacks) or nil
end

-- the friend this hero's bond holds with now
function BondService:PartnerOf(player: Player): Player?
	local rs = services.RunManager:GetRunState(player)
	if not rs then return nil end
	local first: Player? = nil
	for _, p in services.RunManager:Members(player) do
		if p == player then continue end
		if p.UserId == rs.BondWith then return p end
		first = first or p
	end
	return first
end

-- are these two joined by `id`, whoever took it?
local function joined(a: Player, b: Player, id: string): boolean
	return (bondOf(a) == id and BondService:PartnerOf(a) == b) or (bondOf(b) == id and BondService:PartnerOf(b) == a)
end

-- everyone `player` is joined to by `id`
local function joinedTo(player: Player, id: string): { Player }
	local out = {}
	for _, p in services.RunManager:Members(player) do
		if p ~= player and joined(player, p, id) then table.insert(out, p) end
	end
	return out
end

-- a friend for a new bond: whoever has none yet, the nearest first
local function choosePartner(player: Player): Player?
	local root = Util.getRoot(player.Character)
	local best, bestScore = nil, math.huge
	for _, p in services.RunManager:Members(player) do
		if p == player then continue end
		local r = Util.getRoot(p.Character)
		local score = root and r and (r.Position - root.Position).Magnitude or 1e5
		for _, q in services.RunManager:Members(player) do
			local rs = services.RunManager:GetRunState(q)
			if q ~= player and rs and bondOf(q) and rs.BondWith == p.UserId then score += 1e4 end
		end
		if score < bestScore then best, bestScore = p, score end
	end
	return best
end

-- ===== the boons =====

-- a bond to put among a hero's choices, or nil (UpgradeService)
function BondService:Pick(player: Player, runState: any, exclude: { [string]: boolean }?, rng: any): any
	if not services.RunManager:IsCoop(player) or Bonds.held(runState.UpgradeStacks) then return nil end
	if runState.Level < Bonds.FROM_BOON * GameConfig.LevelsPerBoon or #services.RunManager:Members(player) < 2 then return nil end
	if rng:Float(0, 1) >= Bonds.CHANCE then return nil end
	local list = {}
	for _, b in Bonds.List do
		if not (exclude and exclude[b.Id]) then table.insert(list, Upgrades[b.Id]) end
	end
	return #list > 0 and rng:Pick(list) or nil
end

-- who the card says the bond would be with
function BondService:Offered(player: Player): string?
	local p = choosePartner(player)
	return p and p.DisplayName or nil
end

-- a bond was taken
function BondService:Taken(player: Player, runState: any, id: string)
	local friend = choosePartner(player)
	runState.BondWith = friend and friend.UserId or nil
	if not friend then return end
	local b = Bonds.ById[id]
	Net:Get(Net.Names.Notify):FireClient(friend, { text = ("<b>%s</b> bound themself to you: <b>%s</b>. %s"):format(player.DisplayName, b.Name, b.Desc), rarity = "Epic", icon = b.Icon })
	for _, p in { player, friend } do
		Net:Get(Net.Names.PlayEffect):FireClient(p, { name = "SetBonus", color = Bonds.COLOR })
	end
end

local function word(player: Player, text: string)
	local root = Util.getRoot(player.Character)
	Net:Get(Net.Names.CombatFeedback):FireClient(player, { kind = "ward", text = text, position = root and root.Position })
end

-- a hero's own hit on a foe: more of it, and whether it is a crit now
function BondService:OnHit(player: Player, enemy: Model, amount: number, opts: any): (number, boolean?)
	if not services.RunManager:IsCoop(player) then return amount, opts.isCrit end
	local s, now, crit = seenOf(enemy), os.clock(), opts.isCrit
	-- (bleeding and burning are still the hero's doing, but they are no new hit)
	if not opts.dot then s.hits[player] = now end
	for p, at in s.hits do
		if p ~= player and now - at <= TUNE.hunt.Window and joined(player, p, "HuntingPair") then
			amount *= 1 + TUNE.hunt.Bonus
			break
		end
	end
	local f = s.flame
	if f and not opts.dot and f.by ~= player and now < f.untilT and joined(player, f.by, "SharedFlame") then
		s.flame = nil
		if not crit then
			local rs = services.RunManager:GetRunState(player)
			amount *= rs and rs.DerivedStats.CritMult or 1.5
			crit = true
		end
	end
	return amount, crit
end

function BondService:Burned(player: Player, enemy: Model)
	if services.RunManager:IsCoop(player) then
		seenOf(enemy).flame = { by = player, untilT = os.clock() + TUNE.flame.Time }
	end
end

-- how much less damage Tether lets through
function BondService:Guard(player: Player): number
	return os.clock() < (guarded[player] or 0) and TUNE.tether.Guard or 0
end

-- a hero went down (CombatService)
function BondService:OnFall(player: Player)
	for _, p in services.RunManager:Members(player) do
		local rs = services.RunManager:GetRunState(p)
		if p ~= player and rs and not rs.Downed and bondOf(p) == "LastBreath" and BondService:PartnerOf(p) == player then
			services.AbilityService:Shave(p, 999)
			services.PathService:Buff(p, "LastBreath", { DamageMult = { mult = TUNE.breath.Damage } }, TUNE.breath.Time)
			word(p, "LAST BREATH")
		end
	end
end

local function onHurt(player: Player)
	local rs, hum = services.RunManager:GetRunState(player), Util.getHumanoid(player.Character)
	if not rs or rs.Downed or not hum or hum.Health <= 0 or hum.Health > hum.MaxHealth * TUNE.oath.Below then return end
	if not services.RunManager:IsCoop(player) then return end
	for _, p in joinedTo(player, "BloodOath") do
		local now = os.clock()
		if now - math.max(oathAt[player] or -math.huge, oathAt[p] or -math.huge) < TUNE.oath.Wait then continue end
		oathAt[player], oathAt[p] = now, now
		for _, h in { player, p } do
			services.PathService:Ward(h, TUNE.oath.Ward, TUNE.oath.Time)
			word(h, "BLOOD OATH")
		end
	end
end

local function onAbility(player: Player)
	if not services.RunManager:IsCoop(player) then return end
	for _, p in joinedTo(player, "Relay") do
		local now = os.clock()
		if now - (relayAt[p] or -math.huge) >= TUNE.relay.Wait then
			relayAt[p] = now
			services.AbilityService:Shave(p, TUNE.relay.Shave)
		end
	end
end

-- Tether: a cord of light between the two while they are close enough
local cords: { [string]: { Instance } } = {}
local function cord(a: BasePart, b: BasePart): { Instance }
	local a0, a1, beam = Instance.new("Attachment"), Instance.new("Attachment"), Instance.new("Beam")
	a0.Name, a1.Name, beam.Name = "BondCord", "BondCord", "BondCord"
	beam.Attachment0, beam.Attachment1 = a0, a1
	beam.Color, beam.LightEmission, beam.LightInfluence = ColorSequence.new(Bonds.COLOR), 1, 0
	beam.Width0, beam.Width1, beam.FaceCamera = 0.5, 0.5, true
	beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(0.5, 0.45), NumberSequenceKeypoint.new(1, 0.9) })
	beam.Texture, beam.TextureSpeed, beam.TextureLength = "rbxassetid://106509683976369", 0.6, 6
	a0.Parent, a1.Parent, beam.Parent = a, b, a
	return { a0, a1, beam }
end
local function tendTethers()
	local live: { [string]: boolean } = {}
	for _, runId in services.RunManager:RunIds() do
		local members = services.RunManager:MembersOf(runId)
		if #members < 2 then continue end
		for i, a in members do
			for j = i + 1, #members do
				local b = members[j]
				if not joined(a, b, "Tether") then continue end
				local ra, rb = Util.getRoot(a.Character), Util.getRoot(b.Character)
				local sa, sb = services.RunManager:GetRunState(a), services.RunManager:GetRunState(b)
				if not ra or not rb or sa.Downed or sb.Downed or (ra.Position - rb.Position).Magnitude > TUNE.tether.Reach then continue end
				local untilT = os.clock() + 0.5
				guarded[a], guarded[b] = untilT, untilT
				local key = a.UserId .. ":" .. b.UserId
				live[key] = true
				local c = cords[key]
				if not c or c[1].Parent ~= ra or c[2].Parent ~= rb then
					if c then for _, x in c do x:Destroy() end end
					cords[key] = cord(ra, rb)
				end
			end
		end
	end
	for key, c in cords do
		if not live[key] then
			for _, x in c do x:Destroy() end
			cords[key] = nil
		end
	end
end

-- ===== combined abilities =====

local function near(enemy: Model, at: Vector3, radius: number): { Model }
	local out = {}
	for _, e in services.EnemyService:GetEnemiesNear(at, radius) do
		if e:GetAttribute("RunOwnerUserId") == enemy:GetAttribute("RunOwnerUserId") and not e:GetAttribute("Hazard") then table.insert(out, e) end
	end
	return out
end

-- an ability of `player` hurt `enemy` for `amount` (before the foe's own guard)
function BondService:Landed(player: Player, abilityId: string, enemy: Model, amount: number)
	local element = Bonds.ELEMENT[abilityId]
	if not element or amount <= 0 or not services.RunManager:IsCoop(player) or enemy:GetAttribute("Hazard") then return end
	local s, now = seenOf(enemy), os.clock()
	local made: any, first = nil, 0
	for p, l in s.last do
		if p ~= player and p.Parent and now - l.at <= Bonds.WINDOW then
			local c = Bonds.combine(element, l.element)
			if c then made, first = c, l.amount break end
		end
	end
	-- (many small hits of one ability count as its hardest)
	local mine = s.last[player]
	local hard = mine and mine.element == element and now - mine.at <= Bonds.WINDOW and math.max(mine.amount, amount) or amount
	s.last[player] = { element = element, at = now, amount = hard }
	local root = enemy.PrimaryPart
	if not made or not root or now - s.combo < Bonds.AGAIN then return end
	local wide = made.Radius > 0
	local key = services.RunManager:RunId(player) .. made.Id
	if wide and now - (blastAt[key] or -math.huge) < Bonds.AREA_AGAIN then return end
	if wide then blastAt[key] = now end
	s.combo = now
	for p in s.last do
		if p.Parent and (p == player or now - s.last[p].at <= Bonds.WINDOW) then services.FeatService:Combo(p, made.Id) end
	end
	-- both heroes' work, so the harder of the two decides
	local power, at = math.max(hard, first), root.Position
	local combat = services.CombatService
	local function hurt(e: Model, dmg: number)
		combat:ApplyDamageToEnemy(e, dmg, { attacker = player, dot = "combo" })
	end
	combat.PlayNear(at, { name = "Combo", id = made.Id, cframe = CFrame.new(at) })
	-- after the blow that made it has landed
	task.defer(function()
		if made.Kind == "strike" then
			hurt(enemy, power * made.Share)
		elseif made.Kind == "chain" then
			combat.Chain(enemy, player, power * made.Share, 3)
		else
			for _, e in near(enemy, at, made.Radius) do
				if made.Kind == "blast" then hurt(e, power * made.Share)
				elseif made.Kind == "burn" then combat.Dot(e, player, power * made.Share, 3, "burn")
				elseif made.Kind == "mark" then combat.Mark(e, made.Share, 5) end
			end
		end
	end)
end

-- ===== friends =====

local function friendOf(player: Player, other: Player): Bonds.Friend?
	local profile = services.DataService:Get(player)
	local list = profile and profile.Friends
	return type(list) == "table" and list[tostring(other.UserId)] or nil
end

-- one more boss ("B") or win ("W") that `player` and `other` share, on the player's side
local function count(player: Player, other: Player, what: string)
	local profile = services.DataService:Get(player)
	if not profile then return end
	if type(profile.Friends) ~= "table" then profile.Friends = {} end
	local list = profile.Friends
	local id = tostring(other.UserId)
	local f = list[id]
	if not f then
		-- the one not seen for longest makes room
		local n, oldest = 0, nil
		for k, v in list do
			n += 1
			if not oldest or (v.T or 0) < (list[oldest].T or 0) then oldest = k end
		end
		if n >= Bonds.FRIENDS_KEPT and oldest then list[oldest] = nil end
		f = {}
		list[id] = f
	end
	local _, was = Bonds.titleOf(f)
	f[what] = (f[what] or 0) + 1
	f.T = os.time()
	local title, rank = Bonds.titleOf(f)
	if title and rank > was then
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ("You and <b>%s</b> are <b>%s</b> now. The title stands by your name while you are in a party."):format(other.DisplayName, title.Name), rarity = "Legendary", icon = "heart",
		})
		Net:Get(Net.Names.PlayEffect):FireClient(player, { name = "SetBonus", color = Bonds.COLOR })
	end
	services.PartyService:Push(player)
end

-- a run's heroes, on the count they share
function BondService:Together(folk: { Player }, what: string)
	for _, a in folk do
		for _, b in folk do
			if a ~= b then count(a, b, what) end
		end
	end
end

-- what the party window says of a friend
function BondService:FriendInfo(player: Player, other: Player): (string?, string?)
	local f = friendOf(player, other)
	local title = Bonds.titleOf(f)
	return title and title.Name or nil, f and Bonds.nextTitle(f) or nil
end

-- the title by a hero's name: the best one they hold with someone of their party
function BondService:TitleFor(player: Player): string?
	local best, top = nil, 0
	for _, other in services.PartyService:Members(player) do
		if other ~= player then
			local title, rank = Bonds.titleOf(friendOf(player, other))
			if title and rank > top then best, top = title.Name, rank end
		end
	end
	return best
end

-- ===== signals =====

-- who hears it: the run, or the party, or whoever is near in the castle
local function hears(player: Player, at: Vector3): { Player }
	if services.RunManager:GetRunState(player) then return services.RunManager:Members(player) end
	local out = {}
	for _, p in services.CombatService.Watchers(at) do
		if not services.RunManager:GetRunState(p) then table.insert(out, p) end
	end
	return out
end

local function signal(player: Player, id: any, at: any)
	local s = typeof(id) == "string" and Bonds.SIGNAL[id] or nil
	local root = Util.getRoot(player.Character)
	if not s or not root then return end
	local now = os.clock()
	if now - (signalAt[player] or -math.huge) < Bonds.SIGNAL_WAIT then return end
	signalAt[player] = now
	local spot = root.Position
	if s.Say and typeof(at) == "Vector3" and at == at and (at - spot).Magnitude <= Bonds.SIGNAL_REACH then spot = at end
	-- (help is wanted where the hero is)
	if s.Id == "help" then spot = root.Position end
	for _, p in hears(player, root.Position) do
		Net:Get(Net.Names.Signal):FireClient(p, { id = s.Id, at = spot, by = player.UserId, name = player.DisplayName })
	end
end

function BondService:Init(sv)
	services = sv
	ServerEvents.PlayerDamaged:Connect(onHurt)
	ServerEvents.AbilityUsed:Connect(onAbility)
	ServerEvents.BossDied:Connect(function(enemy: Model)
		local owner = enemy:GetAttribute("RunOwnerUserId")
		if owner then BondService:Together(services.RunManager:MembersOf(owner), "B") end
	end)
	-- (each hero of the run has a win of their own)
	ServerEvents.RunWon:Connect(function(player: Player)
		for _, p in services.RunManager:Members(player) do
			if p ~= player then count(player, p, "W") end
		end
	end)
	Net:Get(Net.Names.Signal).OnServerEvent:Connect(signal)
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			relayAt[player], oathAt[player], guarded[player], signalAt[player] = nil, nil, nil, nil
			for _, s in seen do s.hits[player] = nil s.last[player] = nil end
		end)
	end)
	task.spawn(function()
		while true do
			task.wait(0.25)
			local ok, err = pcall(tendTethers)
			if not ok then warn("[BondService] " .. tostring(err)) end
			for key, at in blastAt do
				if os.clock() - at > 10 then blastAt[key] = nil end
			end
		end
	end)
end

return BondService
