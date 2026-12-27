--!strict
-- SoulService
-- Server side of the Soul Tree (see Shared/SoulTree):
--   * awards Soul Shards: a boss's first defeat, and Soul Geodes mined in runs
--   * grows a geode on a floor now and then
--   * spends shards on nodes and ability ranks, and resets them (castle only)
--   * applies the tree to a run's modifiers and ability rank at run start
-- Shards are banked on the profile the moment they're earned, so dying never
-- loses them.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local SoulTree = require(ReplicatedStorage.Shared.SoulTree)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Abilities = require(ReplicatedStorage.Shared.Abilities)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local Paths = require(ReplicatedStorage.Shared.Paths)
local Net = require(ReplicatedStorage.Shared.Net)

local SoulService = {}
local services

local function soulOf(profile)
	profile.Soul = profile.Soul or SoulTree.newSoul()
	local s = profile.Soul
	s.Nodes = s.Nodes or {}
	s.Ability = s.Ability or {}
	s.Paths = s.Paths or {}
	-- the borrowed abilities from before paths: their shards come back
	for _, n in s.Slots or {} do
		for i = 1, math.min(n, #SoulTree.OLD_SLOT_COSTS) do s.Shards = (s.Shards or 0) + SoulTree.OLD_SLOT_COSTS[i] end
	end
	s.Slots = nil
	s.Bosses = s.Bosses or {}
	s.Shards = s.Shards or 0
	s.Earned = s.Earned or 0
	s.Geodes = s.Geodes or 0
	return s
end
SoulService.SoulOf = soulOf

local function notify(player: Player, text: string, rarity: string?)
	Net:Get(Net.Names.Notify):FireClient(player, { text = text, rarity = rarity or "Epic" })
end

local function grant(player: Player, amount: number)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local soul = soulOf(profile)
	soul.Shards += amount
	soul.Earned += amount
end

-- shards from the Store (counted apart from the ones earned in the dungeon)
function SoulService:GrantShards(player: Player, amount: number)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local soul = soulOf(profile)
	soul.Shards += amount
	soul.Bought = (soul.Bought or 0) + amount
end

-- ===== the payload the tree screen draws =====
local function payload(player: Player)
	local profile = services.DataService:Get(player)
	if not profile then return nil end
	local soul = soulOf(profile)
	local classId = services.RunManager:GetSelectedClass(player)
	local class = Classes[classId]
	-- the ability this hero actually carries (a Grimoire choice, or its own)
	local abilityId = class and class.Ability or ""
	if class and services.MonetizationService then
		abilityId = services.MonetizationService:AbilityFor(player, classId, class.Ability)
	end
	local ability = Abilities[abilityId]
	local nodes = {}
	for _, n in SoulTree.Nodes do
		local have = soul.Nodes[n.Id] or 0
		table.insert(nodes, {
			id = n.Id, name = n.Name, kind = n.Kind, icon = n.Icon, ranks = n.Ranks, cost = n.Cost, have = have,
			now = have > 0 and SoulTree.describe(n, have) or nil,
			next = have < n.Ranks and SoulTree.describe(n, have + 1) or nil,
			blocker = SoulTree.blocker(soul, n.Id),
			spentNeeded = n.Spent,
		})
	end
	local rank = soul.Ability[classId] or 0
	local ranks = {}
	for i, r in SoulTree.ABILITY_RANKS do
		table.insert(ranks, {
			name = r.Name, cost = r.Cost,
			text = i == 3 and (SoulTree.AWAKENED[abilityId] or "") or r.Text,
		})
	end
	-- the hero's paths, and how far each one is walked
	local paths = {}
	local mine = soul.Paths[classId] or {}
	for _, p in Paths.ByClass[classId] or {} do
		local function step(kind: string, name: string, text: string, icon: string, i: number, a: any?)
			return { kind = kind, name = name, text = text, icon = icon, cost = Paths.COSTS[i], key = Paths.KEYS[i],
				cooldown = a and a.Cooldown or nil, mana = a and a.ManaCost or nil }
		end
		local skill, mastery = Abilities[p.Skill] :: any, Abilities[p.Mastery] :: any
		table.insert(paths, {
			id = p.Id, name = p.Name, role = p.Role, color = p.Color, icon = p.Icon,
			steps = (mine.Steps or {})[p.Id] or 0, active = mine.Active == p.Id,
			list = {
				step("Calling", p.Calling, p.Text, p.Icon, 1),
				step("Skill", skill.Name, skill.Description, skill.Glyph, 2, skill),
				step("Mastery", mastery.Name, mastery.Description, mastery.Glyph, 3, mastery),
			},
		})
	end
	local bossTotal, bossDone = 0, 0
	local seen = {}
	for id, def in Enemies do
		if type(def) == "table" and def.IsBoss and not seen[id] then
			seen[id] = true
			bossTotal += 1
			if soul.Bosses[id] then bossDone += 1 end
		end
	end
	return {
		open = true,
		shards = soul.Shards, earned = soul.Earned, spent = SoulTree.spent(soul),
		geodes = soul.Geodes, bossesDone = bossDone, bossesTotal = bossTotal,
		bossShards = SoulTree.BOSS_SHARDS,
		nodes = nodes,
		classId = classId, className = class and class.Name or classId, classColor = class and class.Color,
		abilityName = ability and ability.Name or "Ability",
		abilityDesc = ability and ability.Description or "",
		abilityRank = rank, abilityRanks = ranks,
		paths = paths,
		spent = SoulTree.spent(soul),
	}
end

function SoulService:OpenFor(player: Player)
	local d = payload(player)
	if d then Net:Get(Net.Names.SoulData):FireClient(player, d) end
end

-- ===== spending =====
function SoulService:HandleAction(player: Player, action)
	if typeof(action) ~= "table" then return end
	-- the tree is tended in the castle, not mid-run
	if services.RunManager:GetRunState(player) then
		notify(player, "The Soul Tree can only be tended between runs.", "Common")
		return
	end
	local profile = services.DataService:Get(player)
	if not profile then return end
	local soul = soulOf(profile)
	local op = action.op
	if op == "node" and typeof(action.id) == "string" then
		local why = SoulTree.blocker(soul, action.id)
		if why then
			notify(player, why .. ".", "Common")
		else
			local node = SoulTree.ById[action.id]
			soul.Shards -= node.Cost
			soul.Nodes[node.Id] = (soul.Nodes[node.Id] or 0) + 1
		end
	elseif op == "ability" then
		local classId = services.RunManager:GetSelectedClass(player)
		local rank = soul.Ability[classId] or 0
		local nextRank = SoulTree.ABILITY_RANKS[rank + 1]
		if not nextRank then
			notify(player, "This ability is already Awakened.", "Common")
		elseif soul.Shards < nextRank.Cost then
			notify(player, "Not enough shards.", "Common")
		else
			soul.Shards -= nextRank.Cost
			soul.Ability[classId] = rank + 1
		end
	elseif op == "path" and typeof(action.id) == "string" then
		-- the next step of a path, or (walk) change to one already opened
		local path = Paths.ById[action.id]
		local classId = services.RunManager:GetSelectedClass(player)
		if not path or path.Class ~= classId then return end
		local mine = soul.Paths[classId] or { Steps = {} }
		soul.Paths[classId] = mine
		mine.Steps = mine.Steps or {}
		local at = mine.Steps[path.Id] or 0
		if action.walk then
			if at < 1 then return end
			mine.Active = path.Id
			notify(player, ("You walk the path of the <b>%s</b>."):format(path.Name), "Epic")
		else
			local cost = Paths.COSTS[at + 1]
			if not cost then
				notify(player, "You have mastered this path.", "Common")
			elseif soul.Shards < cost then
				notify(player, "Not enough shards.", "Common")
			else
				soul.Shards -= cost
				mine.Steps[path.Id] = at + 1
				mine.Active = path.Id
				local learned = Abilities[at == 1 and path.Skill or path.Mastery]
				notify(player, at == 0 and ("You walk the path of the <b>%s</b>."):format(path.Name)
					or ("Learned <b>%s</b> (key %s)."):format(learned.Name, Paths.KEYS[at + 1]), "Epic")
			end
		end
	elseif op == "reset" then
		-- a respec is a Robux purchase now (Soul Rewind); the product's
		-- receipt calls ResetTree. Nothing resets for free here.
		notify(player, "Resetting the tree takes a Soul Rewind.", "Common")
	end
	SoulService:OpenFor(player)
end

-- Soul Rewind (Robux): every shard spent comes back and the tree is bare
function SoulService:ResetTree(player: Player)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local soul = soulOf(profile)
	soul.Shards += SoulTree.spent(soul)
	soul.Nodes = {}
	soul.Ability = {}
	soul.Paths = {}
	notify(player, "<b>Soul Rewind.</b> Every shard is back in your hands.", "Legendary")
	SoulService:OpenFor(player)
end

-- ===== a run =====
function SoulService:ApplyToRun(profile, classId: string, modifiers)
	local soul = soulOf(profile)
	for id, r in soul.Nodes do
		local node = SoulTree.ById[id]
		if node and r > 0 then node.Apply(modifiers, math.min(r, node.Ranks)) end
	end
	local rank = soul.Ability[classId] or 0
	if rank >= 1 then modifiers.AbilityDamageMult *= SoulTree.ABILITY_DAMAGE end
	-- the calling of the path this hero walks
	local path, steps = Paths.of(soul, classId)
	if path and steps >= 1 then path.Apply(modifiers) end
	return rank
end

-- the abilities a run carries beyond the hero's own
function SoulService:ExtraAbilities(profile, classId: string): { string }
	return Paths.learned(soulOf(profile), classId)
end

-- the first time a player defeats each boss, the tree grows
function SoulService:OnBossKilled(player: Player, bossId: string?)
	if not bossId then return end
	local profile = services.DataService:Get(player)
	if not profile then return end
	local soul = soulOf(profile)
	if soul.Bosses[bossId] then return end
	soul.Bosses[bossId] = true
	grant(player, SoulTree.BOSS_SHARDS)
	local def = Enemies[bossId]
	notify(player, ("First victory over %s: <b>+%d Soul Shards</b>. Spend them at the Soul Tree after this run.")
		:format(def and def.Name or "a boss", SoulTree.BOSS_SHARDS), "Legendary")
end

-- ===== Soul Geodes =====
local function buildGeode(at: Vector3, parent: Instance): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "SoulGeode"
	local function part(props)
		local p = Instance.new("Part")
		p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false
		for k, v in props do (p :: any)[k] = v end
		p.Parent = model
		return p
	end
	local rock = part({ Name = "Rock", Size = Vector3.new(4.2, 2.2, 3.6), Material = Enum.Material.Basalt,
		Color = Color3.fromRGB(46, 40, 52), CFrame = CFrame.new(at + Vector3.new(0, 0.8, 0)) * CFrame.Angles(0, math.rad(20), math.rad(6)),
		CanCollide = true })
	local glow = Color3.fromRGB(150, 230, 255)
	local core = Color3.fromRGB(110, 170, 255)
	-- a cluster of crystals growing out of the rock
	local spikes = {
		{ Vector3.new(0, 2.6, 0), 3.6, 0, 0 }, { Vector3.new(1.1, 2, 0.4), 2.6, 0, -24 },
		{ Vector3.new(-1.0, 2, 0.5), 2.4, 14, 26 }, { Vector3.new(0.3, 1.8, -1.0), 2.2, -26, 8 },
		{ Vector3.new(-0.4, 1.7, 1.2), 1.8, 24, -10 },
	}
	for i, s in spikes do
		part({ Name = "Crystal" .. i, Size = Vector3.new(0.9, s[2], 0.9), Material = Enum.Material.Neon,
			Color = i == 1 and glow or core, Transparency = i == 1 and 0.05 or 0.3,
			CFrame = CFrame.new(at + s[1]) * CFrame.Angles(math.rad(s[3]), math.rad(i * 40), math.rad(s[4])) * CFrame.Angles(0, math.rad(45), 0) })
	end
	local heart = part({ Name = "Heart", Shape = Enum.PartType.Ball, Size = Vector3.new(1.3, 1.3, 1.3),
		Material = Enum.Material.Neon, Color = glow, Transparency = 0.2, CFrame = CFrame.new(at + Vector3.new(0, 2.4, 0)) })
	local light = Instance.new("PointLight")
	light.Color = glow; light.Range = 24; light.Brightness = 3.5; light.Shadows = false
	light.Parent = heart
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(Color3.new(1, 1, 1), glow)
	pe.LightEmission = 1; pe.LightInfluence = 0
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
	pe.Lifetime = NumberRange.new(1, 1.8); pe.Rate = 8; pe.Speed = NumberRange.new(0.6, 1.4)
	pe.SpreadAngle = Vector2.new(180, 180); pe.Acceleration = Vector3.new(0, 1.5, 0)
	pe.Parent = heart
	-- a soft beam of light up through the room, so it can be spotted from afar
	local beam = part({ Name = "Beacon", Size = Vector3.new(30, 0.8, 0.8), Material = Enum.Material.Neon, Color = glow,
		Transparency = 0.88, CFrame = CFrame.new(at + Vector3.new(0, 16, 0)) * CFrame.Angles(0, 0, math.rad(90)) })
	beam.CastShadow = false
	model.PrimaryPart = rock
	model.Parent = parent
	-- the heart breathes (on each client: Client/Bobber)
	heart:SetAttribute("BobAmp", 0.25)
	heart:SetAttribute("BobSpeed", 2.6)
	heart:SetAttribute("BobSpin", 0)
	heart:SetAttribute("Pulse", 0.3)
	game:GetService("CollectionService"):AddTag(heart, "Bob")
	return model, heart
end

-- a hero of the run mines the geode: shards are banked at once, for each
-- hero in the party
function SoulService:MineGeode(who: Player, model: Model)
	if not model.Parent or services.RunManager:RunId(who) ~= model:GetAttribute("OwnerUserId") then return end
	local mrs = services.RunManager:GetRunState(who)
	if not mrs or mrs.Downed then return end
	local floor = model:GetAttribute("Floor") or 1
	local heart = model:FindFirstChild("Heart") :: BasePart?
	local amount = floor >= SoulTree.GEODE_DEEP_FLOOR and SoulTree.GEODE_SHARDS_DEEP or SoulTree.GEODE_SHARDS
	-- (only the run is told: nobody else is anywhere near)
	local mined = { name = "GeodeMined", cframe = heart and heart.CFrame or model:GetPivot(), userId = who.UserId }
	for _, p in services.RunManager:Members(who) do
		Net:Get(Net.Names.PlayEffect):FireClient(p, mined)
		local profile = services.DataService:Get(p)
		if profile then soulOf(profile).Geodes += 1 end
		services.RunManager:NotePaid(p, "geode")
		grant(p, amount)
		notify(p, ("Soul Geode mined: <b>+%d Soul Shard%s</b>. It's yours to keep, even if you fall.")
			:format(amount, amount > 1 and "s" or ""), "Legendary")
	end
	model:Destroy()
end

-- called when a floor is built: maybe grow one geode in a room off the path
function SoulService:MaybeSpawnGeode(player: Player, runState, floorData, floor: number)
	-- one roll a floor: leaving the game and coming back rolls no second time (a
	-- geode that stood here unmined is here again)
	if services.RunManager:Paid(player, "geode") then return end
	local chance = SoulTree.geodeChance(floor, runState.Modifiers.GeodeChanceMult)
	if services.RunManager:Paid(player, "geodeRolled") then chance = services.RunManager:Paid(player, "geodeHere") and 1 or 0 end
	if runState.ForceGeode then chance = 1 end
	for _, p in services.RunManager:Members(player) do services.RunManager:NotePaid(p, "geodeRolled") end
	if math.random() >= chance then return end
	local candidates = {}
	for _, room in floorData.rooms or {} do
		if not room.isSpawn and not room.isExit then table.insert(candidates, room) end
	end
	if #candidates == 0 then return end
	local room = candidates[math.random(1, #candidates)]
	-- off the centre (where a shrine or chest may stand), on the real floor
	local ang = math.random() * math.pi * 2
	local at = room.center
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Include
	rp.FilterDescendantsInstances = { floorData.model }
	-- not on top of a rock or a crystal, where nobody could reach it
	local ground = room.center.Y + 1.5
	for i = 0, 11 do
		local a = ang + i * math.pi / 6
		local spot = room.center + Vector3.new(math.cos(a), 0, math.sin(a)) * ((room.size or 40) * 0.28)
		local hit = workspace:Raycast(spot + Vector3.new(0, 30, 0), Vector3.new(0, -60, 0), rp)
		at = Vector3.new(spot.X, ground, spot.Z)
		if hit and hit.Position.Y < ground + 1 then
			at = hit.Position
			break
		end
	end
	local model, heart = buildGeode(at, floorData.model or workspace)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Mine"
	prompt.ObjectText = "Soul Geode"
	prompt.HoldDuration = 1.2
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonR1 -- (X, its default, is the roll)
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = heart
	model:SetAttribute("OwnerUserId", services.RunManager:RunId(player))
	model:SetAttribute("Floor", floor)
	prompt.Triggered:Connect(function(who) SoulService:MineGeode(who, model) end)
	runState.GeodeFloor = floor
	for _, p in services.RunManager:Members(player) do services.RunManager:NotePaid(p, "geodeHere") end
	-- a hint that one is here, without saying where
	task.delay(2.5, function()
		if not model.Parent then return end
		for _, p in services.RunManager:Members(player) do notify(p, "Something hums with soul-light on this floor…", "Rare") end
	end)
end

function SoulService:Init(s)
	services = s
end

return SoulService
