--!strict
-- FoeSquads
-- Some foes come as a squad and fight as one. Behind a shield wall stand those
-- who shoot: the wall keeps itself between them and the hero. A drummer keeps
-- well back and hurries the gang in front. Fell the one the squad leans on and
-- the rest falter for a moment: that is how to beat them, or go round the wall.
--
-- RoomController asks Pick for a room's squad and Form once it stands there;
-- a foe's AI (EnemyService) asks Post where to be, on every thought.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(ReplicatedStorage.Shared.Util)

local FoeSquads = {}
local services

local CHANCE = 0.35   -- of the fight rooms with foes enough
local FALTER = 1.6    -- seconds the rest are dazed when the one they lean on falls
local HOLD = 15       -- how far from the hero a wall stands
local BEHIND = 8      -- and the shooters behind the wall
local BACK = 26       -- how far from the hero a drummer keeps
local CLOSE = 10      -- a hero nearer than this is fought, whatever the plan

-- `Lead`: the one the others lean on. `Wall`: they stand in front of the rest;
-- otherwise the lead keeps behind (a drummer)
type Squad = { Id: string, From: number, To: number, Lead: string, Wall: boolean, With: { string }, Say: string }
local SHIELDS = "A shield wall. Go round it, or fell the shield: the rest will falter."
local SQUADS: { Squad } = {
	{ Id = "archers", From = 8, To = 12, Lead = "ShieldBones", Wall = true, With = { "Archer", "Archer" }, Say = SHIELDS },
	{ Id = "drum", From = 9, To = 12, Lead = "GraveDrummer", Wall = false, With = { "Ghoul", "Ghoul", "Ghoul" }, Say = "A war drum. Get to the drummer: without it the rest falter." },
	{ Id = "rites", From = 11, To = 13, Lead = "ShieldBones", Wall = true, With = { "CryptPriest", "Cultist" }, Say = SHIELDS },
	{ Id = "hollow", From = 17, To = 20, Lead = "HollowArmor", Wall = true, With = { "Sorcerer", "PrismWatcher" }, Say = "The armor guards its sorcerer. Go round, or fell it: the rest will falter." },
	{ Id = "frost", From = 20, To = 24, Lead = "FrozenKnight", Wall = true, With = { "RimeArcher", "RimeArcher" }, Say = SHIELDS },
	{ Id = "ember", From = 26, To = 30, Lead = "AshKnight", Wall = true, With = { "Imp", "Imp", "Imp" }, Say = "The knight covers his imps. Go round, or fell him: they will falter." },
	{ Id = "tide", From = 34, To = 999, Lead = "OldDiver", Wall = true, With = { "TideCaller", "TideCaller" }, Say = "The diver covers his callers. Go round, or fell him: they will falter." },
}

type Band = { lead: Model?, wall: boolean, rest: { Model }, told: boolean }
local bandOf: { [Model]: Band } = setmetatable({}, { __mode = "k" }) :: any

-- the squad for a fight of `count` foes, or nil: { ids, squad }, the lead first
function FoeSquads.Pick(floor: number, count: number, rng, always: boolean?, only: string?): ({ string }?, any)
	-- (thrown for every room, so the dice stay the same whatever comes of it)
	local hit, which = rng:Float(0, 1) < CHANCE, rng:Float(0, 1)
	local fit = {}
	for _, s in SQUADS do
		if floor >= s.From and floor <= s.To and #s.With + 1 <= count and (not only or only == s.Id) then table.insert(fit, s) end
	end
	if #fit == 0 or not (hit or always) then return nil, nil end
	local s: Squad = fit[math.min(#fit, 1 + math.floor(which * #fit))]
	local ids = { s.Lead }
	for _, id in s.With do table.insert(ids, id) end
	return ids, s
end

local function alive(m: Model?): boolean
	local hum = m and m.Parent and not m:GetAttribute("Dead") and m:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum ~= false and (hum :: Humanoid).Health > 0
end

-- they stand in the room: from now on they fight as one
function FoeSquads.Form(foes: { Model }, squad: Squad, heroes: { Player })
	local lead = foes[1]
	if not lead or #foes < 2 then return end
	local band: Band = { lead = lead, wall = squad.Wall, rest = {}, told = false }
	for i, e in foes do
		bandOf[e] = band
		e:SetAttribute("Squad", squad.Id)
		if i > 1 then table.insert(band.rest, e) end
	end
	local hum = lead:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.Died:Once(function()
			band.lead = nil
			for _, e in band.rest do
				if alive(e) then services.CombatService.Stun(e, FALTER) end
			end
		end)
	end
	-- said once a run: after that they know
	for _, p in heroes do
		local rs = services.RunManager:GetRunState(p)
		if rs and not rs.MetSquad then
			rs.MetSquad = true
			Net:Get(Net.Names.Notify):FireClient(p, { text = squad.Say, rarity = "Rare" })
		end
	end
end

local FLAT = Vector3.new(1, 0, 1)

-- Where this foe wants to stand against a hero at `hero`, or nil to fight as any
-- other would. The second value: it is there, and only has to face the hero.
function FoeSquads.Post(model: Model, root: BasePart, hero: Vector3): (Vector3?, boolean)
	local band = bandOf[model]
	if not band or not alive(band.lead) then return nil, false end
	local lead = band.lead :: Model
	local leadRoot = lead.PrimaryPart
	local dist = Util.flatDistance(root.Position, hero)
	if not leadRoot or dist <= CLOSE then return nil, false end
	local to: Vector3
	if model == lead then
		-- the middle of those it covers (or drums for)
		local sum, n = Vector3.zero, 0
		for _, e in band.rest do
			if alive(e) and e.PrimaryPart then
				sum += e.PrimaryPart.Position
				n += 1
			end
		end
		if n == 0 then return nil, false end
		local away = (sum / n - hero) * FLAT
		if away.Magnitude < 1 then return nil, false end
		if band.wall then
			-- (shooters nearer than the wall would be: it stands close before them)
			to = hero + away.Unit * math.clamp(away.Magnitude - 5, CLOSE + 1, HOLD)
		else
			to = hero + away.Unit * BACK
		end
	else
		if not band.wall then return nil, false end -- the gang simply fights
		local line = (leadRoot.Position - hero) * FLAT
		if line.Magnitude < 1 then return nil, false end
		local i = table.find(band.rest, model) or 1
		local aside = (i - (#band.rest + 1) / 2) * 5
		local ahead = line.Unit
		to = leadRoot.Position + ahead * BEHIND + Vector3.new(-ahead.Z, 0, ahead.X) * aside
	end
	to = Vector3.new(to.X, root.Position.Y, to.Z)
	-- (once there it stays until the plan has moved a good way, or it would shuffle)
	local near = (model:GetAttribute("AtPost") and 5 or 2) + root.Size.X * 0.3
	local there = Util.flatDistance(root.Position, to) < near
	if there ~= (model:GetAttribute("AtPost") == true) then model:SetAttribute("AtPost", there or nil) end
	return to, there
end

function FoeSquads:Init(s)
	services = s
end

return FoeSquads
