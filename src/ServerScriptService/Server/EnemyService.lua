--!strict
-- EnemyService
-- Spawns enemy rigs, runs their AI (chase nearest player, melee or ranged
-- attacks), and handles death with kill credit + the "explode on kill" boon.
-- Enemy HP lives on its Humanoid.
--
-- Look: if ReplicatedStorage/Assets/Enemies has a model named after the enemy's
-- Id (generated meshes, kept in the place file), it is scaled to fit the enemy's
-- hitbox and welded on, and the hitbox is hidden. Enemies without one keep the
-- primitive rig built from code, so the game runs with no assets at all.
--
-- Bosses also get signature moves (see _runBoss): melee bosses slam the ground
-- after a ring telegraph, casters loose a fanned volley, and both enrage below
-- half health. The client draws the boss bar from the IsBoss/Enraged attributes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local PathfindingService = game:GetService("PathfindingService")

local Enemies = require(ReplicatedStorage.Shared.Enemies)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Contests = require(ReplicatedStorage.Shared.Contests)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local ServerEvents = require(script.Parent.ServerEvents)
local EnemyMoves = require(script.Parent.EnemyMoves)
local FoePowers = require(script.Parent.FoePowers)
local FoeSquads = require(script.Parent.FoeSquads)
local ProjectileStyles = require(ReplicatedStorage.Shared.ProjectileStyles)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local Prestige = require(ReplicatedStorage.Shared.Prestige)
local Stairs = require(ReplicatedStorage.Shared.Stairs)

local EnemyService = {}
local services

local aliveCount = 0

-- when an owner is "frozen" (choosing a level-up upgrade), their enemies idle
local frozenOwners: { [number]: boolean } = {}

-- the last hit on each flash still lit. Kept here, not on the Highlight, where
-- every hit would replicate to every player.
local flashes: { [Highlight]: number } = {}

-- A foe's effects go to the heroes near them: other runs stand in arenas far
-- away. Clients draw nothing past 260 studs from the camera and hear nothing
-- past 110, so this leaves plenty of room.
local FX_REACH = 450
function EnemyService:EffectNear(payload)
	local at = payload.cframe.Position
	local remote = Net:Get(Net.Names.PlayEffect)
	for _, player in Players:GetPlayers() do
		local root = Util.getRoot(player.Character)
		if not root or (root.Position - at).Magnitude <= FX_REACH then
			remote:FireClient(player, payload)
		end
	end
end

-- brief white flash so every hit reads, even in dark rooms
function EnemyService:FlashHit(model: Model)
	local hl = model:FindFirstChild("HitFlash") :: Highlight?
	if not hl then
		hl = Instance.new("Highlight")
		hl.Name = "HitFlash"
		hl.FillColor = Color3.new(1, 1, 1)
		hl.OutlineColor = Color3.new(1, 1, 1)
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.FillTransparency = 0.35
		hl.OutlineTransparency = 0.2
		hl.Parent = model
	end
	-- the client animator plays a flinch on every new HitSeq
	model:SetAttribute("HitSeq", ((model:GetAttribute("HitSeq") :: number?) or 0) + 1)
	local h = hl :: Highlight
	h.Enabled = true
	local stamp = os.clock()
	flashes[h] = stamp
	task.delay(0.12, function()
		if flashes[h] ~= stamp then return end -- hit again since: that one puts it out
		flashes[h] = nil
		if h.Parent then h.Enabled = false end
	end)
end

function EnemyService:SetOwnerFrozen(ownerUserId: number, frozen: boolean)
	frozenOwners[ownerUserId] = frozen and true or nil
end

-- Foes stand still while their hero picks a boon. In a party they only stop
-- when every hero on their feet is choosing; otherwise they leave the ones who
-- are choosing alone and fight on (see _nearestPlayer).
function EnemyService:IsOwnerFrozen(ownerUserId: number?): boolean
	-- every foe asks several times a second, and mostly nobody is choosing
	if ownerUserId == nil or next(frozenOwners) == nil then return false end
	local any = false
	for _, p in services.RunManager:MembersOf(ownerUserId) do
		local rs = services.RunManager:GetRunState(p)
		if rs and rs.Downed then continue end
		if not frozenOwners[p.UserId] then return false end
		any = true
	end
	return any
end

function EnemyService:Init(s)
	services = s
	EnemyMoves:Init(s, EnemyService)
	-- foes pass over flagstones and rubble instead of catching on the edges
	local PhysicsService = game:GetService("PhysicsService")
	for _, g in { "Foes", "LowDecor" } do
		if not PhysicsService:IsCollisionGroupRegistered(g) then PhysicsService:RegisterCollisionGroup(g) end
	end
	PhysicsService:CollisionGroupSetCollidable("Foes", "LowDecor", false)
	local folder = workspace:FindFirstChild("Enemies")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Enemies"
		folder.Parent = workspace
	end
end

-- Build a minimal enemy rig: body part + Humanoid. Humanoid lets us use MoveTo
-- and a built-in health bar, with no rig assets needed.
-- ===== visual designs =====================================================
-- Purely-decorative parts welded to the body so different enemies read at a
-- glance. Everything here is CanCollide=false + Massless=true, so it can never
-- affect AI, movement, collision, or death -- it is cosmetic only.
local DESIGN: { [string]: { string } } = {
	Skeleton = {"spikes"}, Archer = {"spikes"}, Brute = {"horns"}, Wraith = {"ghost"},
	Bat = {"wings"}, Spider = {"spider"}, Cultist = {"orb"}, Golem = {"spikes"},
	Sorcerer = {"orb"}, Revenant = {"spikes"},
	Imp = {"horns", "wings"}, Ghoul = {"spikes"}, Hellhound = {"horns"},
	Crystalback = {"spikes"}, Wisp = {"ghost", "orb"}, Necromancer = {"orb"},
	Troll = {"horns"}, Banshee = {"ghost"}, Wendigo = {"horns"}, Abomination = {"spikes"},
	Tunneler = {"spikes"}, BonePikeman = {"spikes"}, CryptPriest = {"orb"}, ShardSpider = {"spider"},
	GeodeBeetle = {"spikes"}, PrismWatcher = {"orb"}, MirrorWisp = {"ghost"}, MirrorImage = {"ghost"},
	FrostWolf = {"horns"}, Rimeghast = {"ghost"}, FrozenKnight = {"spikes"}, Yeti = {"horns"},
	EmberDrake = {"wings", "horns"}, AshKnight = {"spikes"}, LavaSerpent = {"spikes"}, ForgeBrute = {"horns"},
	VoidStalker = {"spikes"}, Duskcaller = {"ghost", "orb"},
	Boss_SlimeKing = {"crown"}, Boss_BoneLord = {"crown", "spikes"},
	Boss_SpiderQueen = {"spider", "crown"}, Boss_BruteChieftain = {"horns", "crown"},
	Boss_Lich = {"orb", "crown"}, Boss_Archmage = {"orb", "crown"},
	Boss_Titan = {"spikes", "crown"}, Boss_DuskWyrm = {"horns", "crown"},
	Boss_Nightmare = {"horns", "crown"},
	DrownedMiner = {"spikes"}, PitHand = {"spikes"}, BrineCrawler = {"spider"}, LureFish = {"orb"},
	BilgeEel = {"spikes"}, TideCaller = {"orb"}, OldDiver = {"horns"},
	Boss_Foreman = {"crown"}, Boss_Tide = {"horns", "crown"},
}

local function deco(body: BasePart, size: Vector3, color: Color3, cf: CFrame, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = false
	p.CanCollide = false
	p.Massless = true
	p.CFrame = body.CFrame * cf
	p.Parent = body.Parent
	local w = Instance.new("WeldConstraint")
	w.Part0 = body
	w.Part1 = p
	w.Parent = body
	return p
end

local function decorate(model: Model, body: BasePart, def)
	local tags = DESIGN[def.Id]
	if not tags then return end
	local s = def.Size
	for _, tag in tags do
		if tag == "horns" then
			local hc = Color3.fromRGB(40, 36, 34)
			deco(body, Vector3.new(s.X * 0.12, s.Y * 0.5, s.X * 0.12), hc, CFrame.new(-s.X * 0.28, s.Y * 0.55, -s.Z * 0.2) * CFrame.Angles(math.rad(20), 0, math.rad(-18)))
			deco(body, Vector3.new(s.X * 0.12, s.Y * 0.5, s.X * 0.12), hc, CFrame.new(s.X * 0.28, s.Y * 0.55, -s.Z * 0.2) * CFrame.Angles(math.rad(20), 0, math.rad(18)))
		elseif tag == "wings" then
			local wc = def.Color:Lerp(Color3.new(0, 0, 0), 0.35)
			deco(body, Vector3.new(s.X * 0.9, s.Y * 0.7, 0.2), wc, CFrame.new(-s.X * 0.7, s.Y * 0.1, 0) * CFrame.Angles(0, math.rad(30), 0))
			deco(body, Vector3.new(s.X * 0.9, s.Y * 0.7, 0.2), wc, CFrame.new(s.X * 0.7, s.Y * 0.1, 0) * CFrame.Angles(0, math.rad(-30), 0))
		elseif tag == "spider" then
			local lc = def.Color:Lerp(Color3.new(0, 0, 0), 0.3)
			for i = 0, 3 do
				local z = (i - 1.5) * (s.Z * 0.35)
				deco(body, Vector3.new(s.X * 1.1, 0.3, 0.3), lc, CFrame.new(-s.X * 0.5, -s.Y * 0.1, z) * CFrame.Angles(0, 0, math.rad(35)))
				deco(body, Vector3.new(s.X * 1.1, 0.3, 0.3), lc, CFrame.new(s.X * 0.5, -s.Y * 0.1, z) * CFrame.Angles(0, 0, math.rad(-35)))
			end
		elseif tag == "orb" then
			local o = deco(body, Vector3.new(s.X * 0.4, s.X * 0.4, s.X * 0.4), def.Color:Lerp(Color3.new(1, 1, 1), 0.4), CFrame.new(0, s.Y * 0.75, 0), Enum.Material.Neon)
			o.Shape = Enum.PartType.Ball
		elseif tag == "spikes" then
			local sc = def.Color:Lerp(Color3.new(1, 1, 1), 0.2)
			for i = 0, 2 do
				deco(body, Vector3.new(0.3, s.Y * 0.4, 0.3), sc, CFrame.new((i - 1) * s.X * 0.3, s.Y * 0.6, 0) * CFrame.Angles(math.rad(12 * (i - 1)), 0, 0))
			end
		elseif tag == "ghost" then
			local gc = def.Color:Lerp(Color3.new(0, 0, 0), 0.2)
			local tail = deco(body, Vector3.new(s.X * 0.7, s.Y * 0.6, s.Z * 0.7), gc, CFrame.new(0, -s.Y * 0.6, 0))
			tail.Transparency = 0.35
		elseif tag == "crown" then
			local cc = Color3.fromRGB(255, 210, 90)
			for i = 0, 5 do
				local ang = math.rad(i * 60)
				deco(body, Vector3.new(0.4, s.Y * 0.25, 0.4), cc, CFrame.new(0, s.Y * 0.62, 0) * CFrame.Angles(0, ang, 0) * CFrame.new(0, 0, -s.X * 0.42), Enum.Material.Neon)
			end
		end
	end
end

-- a generated model fitted to a hitbox of size `target` standing at the origin,
-- its parts welded to the biggest one ("VisualRoot"); nil if it has no parts
local function fitVisual(template: Model, target: Vector3): Model?
	local vis = template:Clone()
	vis.Name = "Visual"
	-- fit inside the hitbox, whatever way the mesh is turned horizontally
	local _, size = vis:GetBoundingBox()
	local scale = math.min(
		target.Y / math.max(size.Y, 0.01),
		math.max(target.X, target.Z) / math.max(size.X, size.Z, 0.01)
	)
	if math.abs(scale - 1) > 0.02 then vis:ScaleTo(vis:GetScale() * scale) end

	-- stand it on the hitbox's floor, facing the hitbox's front (-Z)
	local boxCF, boxSize = vis:GetBoundingBox()
	local pivotFromBox = boxCF:ToObjectSpace(vis:GetPivot())
	vis:PivotTo(CFrame.new(0, -target.Y / 2 + boxSize.Y / 2, 0) * pivotFromBox)

	-- the biggest part hangs off the hitbox on a Motor6D, so the client can
	-- animate it (Transform) without touching the physics; the rest weld to it
	local main: BasePart? = nil
	for _, d in vis:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = true
			if not main or d.Size.Magnitude > main.Size.Magnitude then main = d end
		end
	end
	if not main then return nil end
	main.Name = "VisualRoot"
	for _, d in vis:GetDescendants() do
		if d:IsA("BasePart") and d ~= main then
			local w = Instance.new("WeldConstraint")
			w.Part0 = main
			w.Part1 = d
			w.Parent = d
		end
	end
	return vis
end

-- Fitted visuals by model and size: a room of foes spawns in one frame, so the
-- measuring, scaling and welding is done once per kind and cloned after that.
local fitted: { [string]: { template: Model, vis: Model } } = {}

-- hang a generated model on the hitbox; returns false if none exists
local function attachVisual(body: BasePart, def): boolean
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Enemies")
	local name = def.Visual or def.Id
	local template = folder and folder:FindFirstChild(name)
	if not template or not template:IsA("Model") then return false end

	local key = name .. "|" .. tostring(def.Size)
	local fit = fitted[key]
	if not fit or fit.template ~= template then
		local made = fitVisual(template, def.Size)
		if not made then return false end
		fit = { template = template, vis = made }
		fitted[key] = fit
	end
	local vis = fit.vis:Clone()
	vis:PivotTo(body.CFrame * vis:GetPivot())
	local main = vis:FindFirstChild("VisualRoot", true) :: BasePart

	local joint = Instance.new("Motor6D")
	joint.Name = "VisualJoint"
	joint.Part0 = body
	joint.Part1 = main
	joint.C0 = body.CFrame:ToObjectSpace(main.CFrame)
	joint.Parent = body
	vis.Parent = body.Parent
	body.Transparency = 1
	return true
end

local function buildRig(def, scaledHealth: number): Model
	local model = Instance.new("Model")
	model.Name = def.Name
	-- comes and goes as one: otherwise every player gets every foe's Humanoid and
	-- attributes, and their changes, from runs thousands of studs away
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic

	local body = Instance.new("Part")
	body.Name = "HumanoidRootPart"
	body.Size = def.Size
	body.Color = def.Color
	body.Material = Enum.Material.SmoothPlastic
	body.Anchored = false
	body.CanCollide = true
	body.CollisionGroup = "Foes"
	body.Parent = model

	local hum = Instance.new("Humanoid")
	hum.MaxHealth = scaledHealth
	hum.Health = scaledHealth
	hum.WalkSpeed = def.MoveSpeed
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.DisplayWhenDamaged
	hum.Parent = model
	model.PrimaryPart = body
	-- how far from the centre a hit still counts: generous, more so for small
	-- foes (the server sees them a moment behind what the player sees)
	local half = math.max(def.Size.X, def.Size.Z) * 0.5
	model:SetAttribute("HitRadius", math.max(3.2, half + 1.2))

	if def.IsBoss then
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		-- light from above in its own colour so the boss reads in the darkest
		-- caves (from inside the body it would wash the mesh out)
		local above = Instance.new("Attachment")
		above.Name = "BossGlowAt"
		above.Position = Vector3.new(0, def.Size.Y * 0.9, -def.Size.Z * 0.4)
		above.Parent = body
		local glow = Instance.new("PointLight")
		glow.Name = "BossGlow"
		glow.Color = def.Color:Lerp(Color3.new(1, 1, 1), 0.35)
		glow.Brightness = 0.7
		glow.Range = math.max(def.Size.X, def.Size.Y) * 2
		glow.Parent = above
	end

	if attachVisual(body, def) then
		return model
	end
	if def.Shade then -- each client gives it a hero's body (ShadeBody)
		body.Transparency = 1
		return model
	end

	-- primitive fallback: simple "eyes" so facing is readable
	local face = Instance.new("Part")
	face.Size = Vector3.new(def.Size.X * 0.8, def.Size.Y * 0.2, 0.2)
	face.Color = Color3.fromRGB(20, 20, 20)
	face.Anchored = false
	face.CanCollide = false
	face.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = body
	weld.Part1 = face
	weld.Parent = body
	face.CFrame = body.CFrame * CFrame.new(0, def.Size.Y * 0.2, -def.Size.Z / 2)

	decorate(model, body, def)
	return model
end

EnemyService.BuildRig = buildRig -- allies wear the same rigs (PathService)

-- ===== elites =================================================================
-- From floor 3 a few enemies spawn as elites: tougher, worth triple XP and
-- gold, likelier to drop a weapon, and carrying one affix that changes how
-- they fight. A nameplate in the affix colour and an aura mark them.
local AFFIXES = {
	Swift = { color = Color3.fromRGB(90, 200, 255), text = "Swift" },
	Regenerating = { color = Color3.fromRGB(110, 230, 120), text = "Regenerating" },
	Volatile = { color = Color3.fromRGB(255, 120, 50), text = "Volatile" },
	Shielded = { color = Color3.fromRGB(200, 200, 255), text = "Shielded" },
	Frenzied = { color = Color3.fromRGB(255, 70, 90), text = "Frenzied" },
	-- deeper affixes (floor 8+)
	Splitting = { color = Color3.fromRGB(190, 120, 255), text = "Splitting" },
	Vampiric = { color = Color3.fromRGB(200, 30, 60), text = "Vampiric" },
}
local AFFIX_IDS = { "Swift", "Regenerating", "Volatile", "Shielded", "Frenzied" }
local DEEP_AFFIX_IDS = { "Swift", "Regenerating", "Volatile", "Shielded", "Frenzied", "Splitting", "Vampiric" }

local function eliteChance(floor: number): number
	if floor < 3 then return 0 end
	return math.min(0.03 + floor * 0.008, 0.15)
end

local function makeElite(model: Model, def, affixId: string)
	local affix = AFFIXES[affixId]
	local hum = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local body = model.PrimaryPart :: BasePart
	model:SetAttribute("Elite", affixId)
	hum.MaxHealth *= 2.2
	hum.Health = hum.MaxHealth
	model:SetAttribute("Damage", (model:GetAttribute("Damage") :: number) * 1.25)
	model:SetAttribute("XPValue", (model:GetAttribute("XPValue") :: number) * 3)
	model:SetAttribute("GoldValue", (model:GetAttribute("GoldValue") :: number) * 3)

	local plate = Instance.new("BillboardGui")
	plate.Name = "EliteTag"
	plate.Size = UDim2.fromOffset(220, 26)
	plate.StudsOffset = Vector3.new(0, def.Size.Y / 2 + 2.6, 0)
	plate.MaxDistance = 90
	plate.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 15
	label.TextColor3 = affix.color
	label.TextStrokeTransparency = 0.35
	label.Text = affix.text .. " " .. def.Name
	label.Parent = plate
	plate.Parent = body

	local aura = Instance.new("ParticleEmitter")
	aura.Name = "EliteAura"
	aura.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	aura.Color = ColorSequence.new(affix.color)
	aura.LightEmission = 0.8
	aura.Size = NumberSequence.new(0.5, 0)
	aura.Transparency = NumberSequence.new(0.2, 1)
	aura.Lifetime = NumberRange.new(0.6, 1)
	aura.Rate = 14
	aura.Speed = NumberRange.new(1, 2.5)
	aura.SpreadAngle = Vector2.new(180, 180)
	aura.Parent = body
	local light = Instance.new("PointLight")
	light.Name = "EliteLight"
	light.Color = affix.color
	light.Brightness = 0.8
	light.Range = math.max(def.Size.X, def.Size.Y) + 6
	light.Parent = body

	if affixId == "Swift" then
		model:SetAttribute("SpeedMult", 1.45)
		model:SetAttribute("CooldownMult", 0.7)
		hum.WalkSpeed = def.MoveSpeed * 1.45
	elseif affixId == "Shielded" then
		model:SetAttribute("DamageTakenMult", 0.55)
	elseif affixId == "Regenerating" then
		task.spawn(function()
			while model.Parent and hum.Health > 0 do
				task.wait(0.5)
				if hum.Health > 0 and not EnemyService:IsOwnerFrozen(model:GetAttribute("RunOwnerUserId")) then
					hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * 0.0125)
				end
			end
		end)
	elseif affixId == "Frenzied" then
		local conn
		conn = hum.HealthChanged:Connect(function(h)
			if h <= 0 then conn:Disconnect() return end
			if h <= hum.MaxHealth * 0.5 and not model:GetAttribute("Frenzy") then
				model:SetAttribute("Frenzy", true)
				model:SetAttribute("DamageMult", 1.3)
				model:SetAttribute("CooldownMult", 0.6)
				model:SetAttribute("SpeedMult", 1.35)
				hum.WalkSpeed = def.MoveSpeed * 1.35
				EnemyService:EffectNear({ name = "BossEnrage", cframe = body.CFrame })
				conn:Disconnect()
			end
		end)
	end
end

local nextUID = 0

-- Spawn one enemy at a position, scaled to the floor. opts.noElite keeps it
-- plain (minions, scripted spawns); opts.def is a foe not in the table (shades).
function EnemyService:Spawn(enemyId: string, position: Vector3, floor: number, ownerUserId: number?, opts: { noElite: boolean?, forceElite: boolean?, rng: any?, def: any?, goal: string? }?): Model?
	local def = opts and opts.def or Enemies[enemyId]
	if not def then return nil end

	local diff = GameConfig.GetFloorDifficulty(floor)
	-- past the last new boss the old ones come round again, no weaker than it was
	local deep = def.IsBoss and floor > Enemies.LAST_CAST and Enemies.Boss_Tide or nil
	local health = def.IsBoss and math.max(def.MaxHealth, deep and deep.MaxHealth or 0) * GameConfig.GetBossHealthScale(floor) or def.MaxHealth * diff
	local damage = math.max(def.Damage, deep and deep.Damage or 0) * GameConfig.GetFloorDamageScale(floor)
	-- Pacts of the Deep chosen for the owner's run
	local pacts: { [string]: boolean } = {}
	local eliteMult = 1
	local rule: Contests.Rule? = nil
	local rush = false
	if ownerUserId and services and services.RunManager then
		local members = services.RunManager:MembersOf(ownerUserId)
		local rs = members[1] and services.RunManager:GetRunState(members[1])
		if rs and rs.Pacts then pacts = rs.Pacts end
		rule = rs and rs.Rule and Contests.ById[rs.Rule] or nil -- (the Weekly Descent's)
		rush = rs ~= nil and rs.Rush == true
		-- a party meets foes for its average rank, so nobody carries the whole weight
		local ranks = 0
		for _, p in members do
			local m = services.RunManager:GetRunState(p)
			ranks += m and m.Prestige or 0
		end
		local rank = #members > 0 and ranks / #members or 0
		health *= 1 + Prestige.FOE_HEALTH * rank
		damage *= 1 + Prestige.FOE_DAMAGE * rank
		-- tougher for each friend along; a party still kills faster than one
		health *= 1 + GameConfig.PartyHealthPerHero * math.max(0, #members - 1)
		if members[1] and services.RunManager:OnDarkFloor(members[1]) then
			local dark = Stairs.TUNE.Foes
			health *= dark.Health
			damage *= dark.Damage
			eliteMult = dark.Elite
		end
	end
	if rule then
		health *= rule.Health or 1
		damage *= rule.Damage or 1
		if rule.Size then
			-- (a boss keeps to its hall)
			def = table.clone(def)
			def.Size *= def.IsBoss and 1 + (rule.Size - 1) * 0.4 or rule.Size
		end
	end
	if rush then
		local h, d = Contests.rushEase(floor)
		health *= h
		damage *= d
	end
	if pacts.Hardened then health *= 1.4 end
	if pacts.Sharpened then damage *= 1.3 end

	local model = buildRig(def, health)
	model:SetAttribute("EnemyId", enemyId)
	model:SetAttribute("Tint", def.Color) -- death bursts take the enemy's colour
	model:SetAttribute("IsBoss", def.IsBoss == true)
	model:SetAttribute("Damage", damage)
	-- bosses pay the same on every floor; room foes share a floor's worth
	local share = def.IsBoss and 1 or GameConfig.RoomRewardScale(floor)
	model:SetAttribute("XPValue", def.XP * share)
	model:SetAttribute("GoldValue", def.Gold * share)
	model:SetAttribute("Floor", floor)
	model:SetAttribute("Ranged", def.Ranged == true)
	if def.Shade then
		model:SetAttribute("ShadeClass", def.Shade.class)
		model:SetAttribute("ShadeLook", def.Shade.look)
		model:SetAttribute("ShadeWeapon", def.Shade.weapon)
		model:SetAttribute("ShadeGear", def.Shade.gear)
	end
	nextUID += 1
	model:SetAttribute("UID", nextUID)
	if ownerUserId then
		model:SetAttribute("RunOwnerUserId", ownerUserId)
	end
	-- a room's own dice (opts.rng) make a daily's elites the same for everyone;
	-- they are always thrown, so one foe never shifts the next one's
	local dice = opts and opts.rng
	local roll = dice and dice:Float(0, 1) or math.random()
	local which = dice and dice:Int(0, 9999) or math.random(0, 9999)
	if ownerUserId and not def.IsBoss and not def.Minion and not (opts and opts.noElite)
		and ((opts and opts.forceElite) or roll < eliteChance(floor) * (pacts.Teeming and 3 or 1) * eliteMult) then
		local pool = floor >= 8 and DEEP_AFFIX_IDS or AFFIX_IDS
		makeElite(model, def, pool[which % #pool + 1])
	end
	if pacts.Restless then
		model:SetAttribute("SpeedMult", ((model:GetAttribute("SpeedMult") :: number?) or 1) * 1.2)
	end
	if rule and rule.Speed then
		model:SetAttribute("SpeedMult", ((model:GetAttribute("SpeedMult") :: number?) or 1) * rule.Speed)
	end
	if rule and rule.Cooldown then
		model:SetAttribute("CooldownMult", ((model:GetAttribute("CooldownMult") :: number?) or 1) * rule.Cooldown)
	end
	if pacts.Wrath and def.IsBoss then
		model:SetAttribute("Enraged", true)
	end

	-- PivotTo moves every part; welds aren't live until the model is in the
	-- workspace, so moving only the root would leave the visual mesh behind
	model:PivotTo(CFrame.new(position + Vector3.new(0, def.Size.Y, 0)))
	model.Parent = workspace.Enemies
	-- the server moves every foe. Left to itself Roblox hands one to the hero
	-- beside it, whose device could then hold it still or throw it about
	if model.PrimaryPart and model.PrimaryPart:CanSetNetworkOwnership() then
		model.PrimaryPart:SetNetworkOwner(nil)
	end
	CollectionService:AddTag(model, "Enemy")
	aliveCount += 1

	local hum = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local diedConn
	diedConn = hum.Died:Connect(function()
		diedConn:Disconnect()
		EnemyService:_onEnemyDied(model, def)
	end)

	damage = model:GetAttribute("Damage") :: number
	if opts and opts.goal then model:SetAttribute("Goal", opts.goal) end -- before its first thought
	FoePowers.begin(model, def, opts ~= nil and opts.noElite == true)
	EnemyService:_runAI(model, def, damage)
	if def.IsBoss then EnemyService:_runBoss(model, def, damage) end
	return model
end

-- an enemy raised or split off by another: same floor, owner and room, and it
-- counts toward clearing that room
function EnemyService:SpawnMinion(parent: Model, enemyId: string, position: Vector3): Model?
	local floor = (parent:GetAttribute("Floor") :: number?) or 1
	local owner = parent:GetAttribute("RunOwnerUserId") :: number?
	local e = EnemyService:Spawn(enemyId, position, floor, owner, { noElite = true })
	if not e then return nil end
	e:SetAttribute("SummonerUID", parent:GetAttribute("UID"))
	if parent:GetAttribute("Brood") then -- what pays nothing makes nothing that pays
		e:SetAttribute("Brood", true)
		e:SetAttribute("XPValue", 0)
		e:SetAttribute("GoldValue", 0)
	end
	local roomId = parent:GetAttribute("RoomId")
	if roomId then
		e:SetAttribute("RoomId", roomId)
		local plr = services.RunManager:OwnerOf(owner)
		if plr then services.RoomController:AddToRoom(plr, roomId, 1) end
	end
	return e
end

function EnemyService:_onEnemyDied(model: Model, def)
	aliveCount = math.max(0, aliveCount - 1)
	local killerId = model:GetAttribute("LastAttackerUserId")
	local killer = killerId and Players:GetPlayerByUserId(killerId) or nil
	local root = model.PrimaryPart

	-- explode-on-kill boon
	if killer and root then
		local runState = services.RunManager:GetRunState(killer)
		if runState and runState.Modifiers.ExplodeOnKillChance > 0
			and math.random() < runState.Modifiers.ExplodeOnKillChance then
			local boom = def.MaxHealth * GameConfig.GetFloorDifficulty(model:GetAttribute("Floor") or 1) * 0.5
			for _, other in EnemyService:GetEnemiesNear(root.Position, 12) do
				if other ~= model then
					services.CombatService:ApplyDamageToEnemy(other, boom, { attacker = killer })
				end
			end
			EnemyService:EffectNear({ name = "Explosion", cframe = CFrame.new(root.Position) })
		end
	end

	-- splitters burst into Slimelets; they join the room before this death is
	-- counted, so the room can't clear in between
	if def.Behavior == "split" and root then
		for i = 1, 2 do
			local a = i * math.pi + math.random()
			EnemyService:SpawnMinion(model, "Slimelet", root.Position + Vector3.new(math.cos(a) * 2.5, 0, math.sin(a) * 2.5))
		end
	end

	-- what the depths' own foes leave behind (spores, fire), or take with them
	local ok, err = pcall(FoePowers.died, model, def)
	if not ok then warn("[EnemyService] " .. tostring(err)) end

	-- Splitting elites break into two lesser copies at half health (worth nothing)
	if model:GetAttribute("Elite") == "Splitting" and root and not def.IsBoss then
		local id = model:GetAttribute("EnemyId") :: string?
		for i = 1, 2 do
			local a = i * math.pi + math.random()
			local e = id and EnemyService:SpawnMinion(model, id, root.Position + Vector3.new(math.cos(a) * 3, 0, math.sin(a) * 3))
			local h = e and e:FindFirstChildOfClass("Humanoid")
			if e and h then
				h.Health = h.MaxHealth * 0.5
				e:SetAttribute("XPValue", 0)
				e:SetAttribute("GoldValue", 0)
			end
		end
	end

	-- Volatile elites go off a moment after dying
	if model:GetAttribute("Elite") == "Volatile" and root then
		local center = root.Position - Vector3.new(0, def.Size.Y / 2, 0)
		local radius = def.Size.X + 9
		local dmg = ((model:GetAttribute("Damage") :: number?) or def.Damage) * 1.5
		EnemyService:EffectNear({ name = "SlamWarn", cframe = CFrame.new(center), radius = radius, time = 0.9 })
		task.delay(0.9, function()
			EnemyService:EffectNear({ name = "Explosion", cframe = CFrame.new(center + Vector3.new(0, 2, 0)) })
			for _, player in Players:GetPlayers() do
				local proot = Util.getRoot(player.Character)
				if proot and Util.flatDistance(proot.Position, center) <= radius
					and math.abs(proot.Position.Y - center.Y) < 9 then
					services.CombatService:ApplyDamageToPlayer(player, dmg, center)
				end
			end
		end)
	end

	if def.IsBoss then
		ServerEvents.BossDied:Fire(model, killer)
	end
	-- a foe out of a nest (RoomGoals) only leaves its room: no pay, no kill
	local bus = model:GetAttribute("Brood") and services.RoomGoals.BroodDied or ServerEvents.EnemyDied
	bus:Fire(model, killer, {
		xp = model:GetAttribute("XPValue") or 0,
		gold = model:GetAttribute("GoldValue") or 0,
		isBoss = def.IsBoss == true,
		isElite = model:GetAttribute("Elite") ~= nil,
	})

	-- hold the body still for the client's collapse animation, then clean up
	model:SetAttribute("Dead", true)
	if root then
		root.Anchored = true
		root.CanCollide = false
		root.CanQuery = false
	end
	task.delay(def.IsBoss and 1.6 or 0.8, function()
		if model.Parent then model:Destroy() end
	end)
end

-- AI: chase nearest alive player; attack when in range and off cooldown.
-- ===== line of sight =====
-- Walls block what a foe can see, shoot and hit. The ray ignores heroes,
-- foes, orbs and anything that doesn't collide (props, effects, loot).
local losParams = RaycastParams.new()
losParams.FilterType = Enum.RaycastFilterType.Exclude
losParams.RespectCanCollide = true
local losStamp = -1
function EnemyService:LOSParams(): RaycastParams
	if os.clock() - losStamp > 0.5 then
		losStamp = os.clock()
		local list = {}
		for _, p in Players:GetPlayers() do
			if p.Character then table.insert(list, p.Character) end
		end
		-- (every foe lives in the Enemies folder)
		for _, n in { "Enemies", "Orbs" } do
			local f = workspace:FindFirstChild(n)
			if f then table.insert(list, f) end
		end
		losParams.FilterDescendantsInstances = list
	end
	return losParams
end

function EnemyService:HasLineOfSight(from: Vector3, to: Vector3): boolean
	local d = to - from
	if d.Magnitude < 1 then return true end
	return workspace:Raycast(from, d, EnemyService:LOSParams()) == nil
end

-- ===== pressure on a hero who camps =====
-- Foes hunting a hero who keeps to one spot speed up and use their specials
-- sooner until the hero moves on. Kept per hero and fed by the foes hunting
-- them, so it only builds during a fight.
type Camp = { anchor: Vector3, held: number, at: number, toldRun: any }
local camps: { [Player]: Camp } = {}
Players.PlayerRemoving:Connect(function(player) camps[player] = nil end)

local function isCamping(player: Player, pos: Vector3): boolean
	local now = os.clock()
	local rs = services.RunManager:GetRunState(player)
	-- only for those who fight from afar: a melee hero has to stand and trade
	local weapon = rs and Weapons[rs.WeaponId]
	if weapon and weapon.Type == "Melee" then
		camps[player] = nil
		return false
	end
	local c = camps[player]
	if not c then
		c = { anchor = pos, held = 0, at = now, toldRun = nil }
		camps[player] = c
	end
	if now - c.at > GameConfig.CampForget or (rs and rs.Downed)
		or Util.flatDistance(pos, c.anchor) > GameConfig.CampRadius then
		c.anchor, c.held = pos, 0
	else
		-- small steps only, so time spent frozen on a boon pick doesn't count
		c.held += math.min(now - c.at, 0.4)
	end
	c.at = now
	if c.held < GameConfig.CampTime then return false end
	-- say why once a run
	if rs and c.toldRun ~= rs then
		c.toldRun = rs
		Net:Get(Net.Names.Notify):FireClient(player, { text = "The dark closes in: keep moving", rarity = "Epic" })
	end
	return true
end

-- a spot a foe can walk straight to: no wall on the way, a floor under it
local function openSpot(from: Vector3, spot: Vector3): boolean
	return EnemyService:HasLineOfSight(from, spot)
		and workspace:Raycast(spot, Vector3.new(0, -16, 0), EnemyService:LOSParams()) ~= nil
end

-- the point `radius` studs from `center` at world angle `a`, at height `y`
local function ringPoint(center: Vector3, a: number, radius: number, y: number): Vector3
	return Vector3.new(center.X + math.cos(a) * radius, y, center.Z + math.sin(a) * radius)
end

local function bearingFrom(center: Vector3, pos: Vector3): number
	return math.atan2(pos.Z - center.Z, pos.X - center.X)
end

function EnemyService:_runAI(model: Model, def, damage: number)
	task.spawn(function()
		-- a boss rises and roars before it fights (EnemyAnimator)
		if def.IsBoss then task.wait(2) end
		local hum = model:FindFirstChildOfClass("Humanoid") :: Humanoid
		local root = model.PrimaryPart
		if not root then return end -- it died before it got to think
		local nextAttack = 0
		local ranged = def.Ranged == true
		local attackRange = def.AttackRange
		-- every attack is telegraphed: AttackSeq tells the client to play the
		-- wind-up, and the hit lands after it (if the target is still in reach)
		local windup = def.IsBoss and 0.45 or GameConfig.FoeWindup((model:GetAttribute("Floor") :: number?) or 1)
		local behavior = def.Behavior
		local opener = EnemyMoves.OPENS[behavior or ""] == true
		local nextSpecial = os.clock() + (opener and 0.6 + math.random() * 0.8 or 2 + math.random() * 3)
		local function dmgNow(): number
			return damage * ((model:GetAttribute("DamageMult") :: number?) or 1) * services.Lamps:Dim(model)
		end
		-- a drummer's beat (FoePowers) hurries foes for a few seconds
		local function rallied(): boolean
			return os.clock() < ((model:GetAttribute("RalliedUntil") :: number?) or 0)
		end
		local function cooldown(): number
			return def.AttackCooldown * ((model:GetAttribute("CooldownMult") :: number?) or 1) * (rallied() and 0.7 or 1)
		end
		-- eyes a little above the middle of the body
		local eyeUp = def.Size and math.min(def.Size.Y * 0.25, 3) or 1
		local function sees(troot: BasePart): boolean
			return EnemyService:HasLineOfSight(root.Position + Vector3.new(0, eyeUp, 0), troot.Position + Vector3.new(0, 1, 0))
		end
		-- out of sight: walk a path around the walls instead of into them
		local size = def.Size or Vector3.new(4, 5, 4)
		local pathObj: Path? = nil -- made when first needed: most foes never lose sight
		local wps, wpi, repathAt = nil, 0, 0
		local searchedAt = 0
		-- where the last search that found no way ran from and to
		local noWayFrom: Vector3?, noWayTo: Vector3? = nil, nil
		-- where the foe was last told to stand
		local stoodAt: Vector3? = nil
		local function go(to: Vector3)
			stoodAt = nil
			hum:MoveTo(to)
		end
		-- stop here. Said again only once something has pushed the foe along, as
		-- each new spot replicates to every player.
		local function stand()
			local here = root.Position
			if stoodAt and (here - stoodAt).Magnitude < 0.5 then return end
			stoodAt = here
			hum:MoveTo(here)
		end
		local function chase(troot: BasePart, see: boolean)
			if see then
				wps = nil
				go(troot.Position)
				return
			end
			local due = os.clock() >= repathAt
			-- no way there a moment ago and neither has moved: the answer is the
			-- same, so don't search again on every thought
			local hopeless = not due and noWayFrom ~= nil and noWayTo ~= nil
				and (root.Position - noWayFrom).Magnitude < 2
				and (troot.Position - noWayTo).Magnitude < 2
			if due or (not wps and not hopeless and os.clock() - searchedAt >= 0.5) then
				repathAt = os.clock() + 1
				searchedAt = os.clock()
				local path = pathObj
				if not path then
					path = PathfindingService:CreatePath({
						AgentRadius = math.clamp(math.max(size.X, size.Z) * 0.5, 1.5, 6),
						AgentHeight = math.clamp(size.Y, 3, 20),
						AgentCanJump = true,
					})
					pathObj = path
				end
				local from, to = root.Position, troot.Position
				local ok = pcall(function() (path :: Path):ComputeAsync(from, to) end)
				noWayFrom, noWayTo = nil, nil
				if ok and (path :: Path).Status == Enum.PathStatus.Success then
					wps, wpi = (path :: Path):GetWaypoints(), 2
				else
					wps = nil
					if ok then noWayFrom, noWayTo = from, to end
				end
			end
			local wp = wps and wps[wpi]
			if wp and Util.flatDistance(root.Position, wp.Position) < 3 and wps[wpi + 1] then
				wpi += 1
				wp = wps[wpi]
			end
			if wp then
				if wp.Action == Enum.PathWaypointAction.Jump then hum.Jump = true end
				go(wp.Position)
			else
				go(troot.Position)
			end
		end
		-- melee foes come in from different sides instead of queueing in one line:
		-- each heads for its own bearing around the hero, then closes in
		local side = math.rad(20 + math.random() * 35) * (math.random() < 0.5 and -1 or 1)
		local bearing: number? = nil
		local flankTo: Vector3? = nil
		local flankAt = 0
		local function approach(troot: BasePart, dist: number)
			local ring = attackRange + 8
			if def.IsBoss or dist <= ring then
				bearing, flankTo, flankAt = nil, nil, 0
				chase(troot, true)
				return
			end
			if os.clock() >= flankAt then
				flankAt = os.clock() + 0.6
				local from = bearingFrom(troot.Position, root.Position)
				-- the hero moved a lot: pick a fresh side rather than run round them
				if not bearing or math.abs((bearing - from + math.pi) % (2 * math.pi) - math.pi) > math.rad(75) then
					bearing = from + side
				end
				local spot = ringPoint(troot.Position, bearing :: number, math.min(dist * 0.6, ring), root.Position.Y)
				if openSpot(root.Position, spot) and EnemyService:HasLineOfSight(spot, troot.Position) then
					flankTo = spot
				else
					-- blocked there: straight in for now, the other side next
					bearing, flankTo, side = nil, nil, -side
				end
			end
			if flankTo then
				wps = nil
				go(flankTo)
			else
				chase(troot, true)
			end
		end
		-- ranged foes don't shoot from one spot for long: they circle to a new
		-- angle that still has a clear shot. True while on the way there.
		local holdAt, holdSince = root.Position, os.clock()
		local strafeTo: Vector3? = nil
		local strafeUntil = 0
		local strafeSide = math.random() < 0.5 and -1 or 1
		local function strafe(troot: BasePart, dist: number, pressed: boolean): boolean
			local now = os.clock()
			if strafeTo then
				if now < strafeUntil and Util.flatDistance(root.Position, strafeTo) > 2.5 then
					go(strafeTo)
					return true
				end
				strafeTo = nil
				holdAt, holdSince = root.Position, now
			end
			if Util.flatDistance(root.Position, holdAt) > 5 then
				holdAt, holdSince = root.Position, now
				return false
			end
			if now - holdSince < (pressed and 1.6 or 3.2) then return false end
			local from = bearingFrom(troot.Position, root.Position)
			local radius = math.clamp(dist, attackRange * 0.65, attackRange * 0.9)
			for _ = 1, 2 do
				local a = from + strafeSide * math.rad(30 + math.random() * 30)
				local spot = ringPoint(troot.Position, a, radius, root.Position.Y)
				if openSpot(root.Position, spot)
					and EnemyService:HasLineOfSight(spot + Vector3.new(0, eyeUp, 0), troot.Position + Vector3.new(0, 1, 0)) then
					strafeTo, strafeUntil = spot, now + 2.5
					go(spot)
					return true
				end
				strafeSide = -strafeSide
			end
			holdSince = now - (pressed and 0.8 or 2.4) -- boxed in: look again in 0.8s
			return false
		end
		-- caught on something: hop, and take the path around for a while
		local movedFrom, movedAt = root.Position, os.clock()
		local detourUntil = 0
		local function unstick(wantsToMove: boolean)
			local now = os.clock()
			if not wantsToMove or hum.WalkSpeed <= 0 or Util.flatDistance(root.Position, movedFrom) > 1.5 then
				movedFrom, movedAt = root.Position, now
			elseif now - movedAt > 1.2 then
				movedAt = now
				detourUntil = now + 2
				wps, searchedAt = nil, 0
				if not def.IsBoss then hum.Jump = true end
			end
		end
		-- a foe shot from far off goes for whoever did it, and hurries
		local lastHealth = hum.Health
		local sniper: Player? = nil
		local angryUntil = 0
		local function noticeSniper()
			local h = hum.Health
			if h < lastHealth then
				local id = model:GetAttribute("LastAttackerUserId") :: number?
				local p = id and Players:GetPlayerByUserId(id)
				local proot = p and Util.getRoot(p.Character)
				if proot and Util.flatDistance(root.Position, proot.Position) > GameConfig.SnipeRange then
					sniper, angryUntil = p, os.clock() + GameConfig.SnipeMemory
				end
			end
			lastHealth = h
		end
		local function sniperRoot(): BasePart?
			local p = sniper
			if not p or os.clock() >= angryUntil then return nil end
			local rs = services.RunManager:GetRunState(p)
			if not rs or not rs.Alive or rs.Downed or services.UpgradeService:IsChoosing(p) then return nil end
			-- only a hero of this foe's own run
			if not table.find(services.RunManager:MembersOf(model:GetAttribute("RunOwnerUserId")), p) then return nil end
			return Util.getRoot(p.Character)
		end
		-- walking speed with a rush on top. Leaves a slowed foe to the slow, and a
		-- boss rooted by its own move (speed 0) where it is.
		local function setPace(mult: number)
			if model:GetAttribute("Slowed") or (def.IsBoss and hum.WalkSpeed == 0) then return end
			local base = def.MoveSpeed * ((model:GetAttribute("SpeedMult") :: number?) or 1)
				* (def.IsBoss and model:GetAttribute("Enraged") and 1.3 or 1)
			local want = math.max(base, math.min(base * mult * (rallied() and 1.25 or 1), GameConfig.FoeRushCap))
				* services.Lamps:Pace(model) -- slower in a Lamplighter's light
			if math.abs(hum.WalkSpeed - want) > 0.05 then hum.WalkSpeed = want end
		end
		local function telegraph(): boolean
			model:SetAttribute("AttackSeq", ((model:GetAttribute("AttackSeq") :: number?) or 0) + 1)
			task.wait(windup)
			return model.Parent ~= nil and hum.Health > 0
				and not EnemyService:IsOwnerFrozen(model:GetAttribute("RunOwnerUserId"))
				and os.clock() >= ((model:GetAttribute("StunnedUntil") :: number?) or 0)
		end

		while model.Parent and hum.Health > 0 do
			-- while the owner is choosing a level-up upgrade, freeze in place
			if EnemyService:IsOwnerFrozen(model:GetAttribute("RunOwnerUserId")) then
				stand()
				task.wait(0.1)
				continue
			end
			-- staggered by a weapon: stand dazed
			if os.clock() < ((model:GetAttribute("StunnedUntil") :: number?) or 0) then
				stand()
				task.wait(0.1)
				continue
			end
			-- a room's goal (RoomGoals) can have it asleep, or after the lamp
			local goal = model:GetAttribute("Goal")
			if goal == "asleep" then
				stand()
				task.wait(0.2)
				continue
			end
			-- a chest that isn't one yet, or whatever else it does between moves
			if FoePowers.think(model, def, root, hum) then
				stand()
				task.wait(0.18)
				continue
			end
			local lamp: BasePart? = goal == "lamp" and services.RoomGoals:LampFor(model) or nil
			if lamp then
				local gap = Util.flatDistance(root.Position, lamp.Position)
				setPace(1)
				unstick(gap > attackRange)
				if gap > attackRange * 0.8 then
					chase(lamp, os.clock() >= detourUntil and sees(lamp))
				else
					stand()
				end
				if gap <= attackRange and os.clock() >= nextAttack then
					nextAttack = os.clock() + cooldown() + windup
					if telegraph() and Util.flatDistance(root.Position, lamp.Position) <= attackRange * 1.25 then
						services.RoomGoals:StrikeLamp(model)
					end
				end
				task.wait(0.18)
				continue
			end
			local target: Player?, troot: BasePart? = nil, nil
			local fight = services.ArgusTargeting:FightOf(model) -- nil unless switched on, in co-op
			local how = "legacy"
			if fight then
				noticeSniper()
				local far = sniperRoot()
				local lastSeen: Vector3? = nil
				how, target, troot, lastSeen = services.ArgusTargeting:Choose(fight, model, sees, far and sniper or nil)
				if how ~= "legacy" and not target then
					if far then
						target, troot = sniper, far
					elseif lastSeen then
						setPace(1)
						unstick(true)
						chase({ Position = lastSeen } :: any, false)
					else
						stand()
					end
				end
			end
			if how == "legacy" then
				target, troot = EnemyService:_nearestPlayer(root.Position, model:GetAttribute("RunOwnerUserId"))
			end
			if target and troot then
				local dist = Util.flatDistance(root.Position, troot.Position)
				-- shot from afar: go for the shooter, unless another hero is in its face
				noticeSniper()
				local farRoot = sniperRoot()
				if farRoot and (sniper == target or dist > 14) then
					target, troot = sniper :: Player, farRoot
					dist = Util.flatDistance(root.Position, farRoot.Position)
				else
					farRoot = nil
				end
				local pressed = dist <= GameConfig.CampReach and isCamping(target, troot.Position)
				setPace(farRoot and GameConfig.SnipeSpeedMult or (pressed and GameConfig.CampSpeedMult or 1))
				local see = sees(troot)
				-- one of a squad keeps its place in it (FoeSquads)
				local post: Vector3?, there = nil, false
				if see and not farRoot then post, there = FoeSquads.Post(model, root, troot.Position) end
				unstick(not there and dist > attackRange + 1)

				-- special move when it is ready, the hero is in sight and the situation fits
				if see and behavior and behavior ~= "split"
					and os.clock() >= nextSpecial - (pressed and GameConfig.CampSpecialHeadstart or 0)
					and EnemyMoves.try(behavior, model, def, root, hum, dmgNow(), troot, dist) then
					nextSpecial = os.clock() + (EnemyMoves.COOLDOWN[behavior] or 6) * ((model:GetAttribute("CooldownMult") :: number?) or 1)
					nextAttack = math.max(nextAttack, os.clock() + 0.5)
					stoodAt = nil -- the move steered the body itself
					task.wait(0.1)
					continue
				end

				if post and not there and not openSpot(root.Position, post) then post = nil end
				if post and there then
					stand()
					local look = (troot.Position - root.Position) * Vector3.new(1, 0, 1)
					if look.Magnitude > 1 and look.Unit:Dot(root.CFrame.LookVector) < 0.97 then
						model:PivotTo(CFrame.lookAt(root.Position, root.Position + look))
					end
				elseif post then
					wps, strafeTo = nil, nil
					go(post)
				end

				if ranged and not see then
					-- no clear shot: come round the wall first
					chase(troot, false)
				elseif ranged then
					-- keep some distance and shoot, from a new angle every few
					-- seconds; one that was sniped comes well into range
					if post then
						-- where its squad wants it
					elseif dist > attackRange * (farRoot and 0.75 or 1) then
						strafeTo = nil
						go(troot.Position)
					elseif strafe(troot, dist, pressed) then
						-- on the way to a new angle
					elseif dist < attackRange * 0.6 then
						-- back away
						local away = (root.Position - troot.Position)
						go(root.Position + Vector3.new(away.X, 0, away.Z).Unit * 6)
					else
						stand()
					end
					if dist <= attackRange and os.clock() >= nextAttack then
						nextAttack = os.clock() + cooldown() + windup
						stand() -- plant the feet: the wind-up reads better
						if not telegraph() or not troot.Parent or not sees(troot) then continue end
						local dir = (troot.Position - root.Position).Unit
						services.ProjectileService:FireEnemyProjectile({ by = root,
							origin = root.Position + Vector3.new(0, 1, 0),
							direction = dir, speed = 80, range = attackRange + 10,
							damage = dmgNow(), style = def.Shot or ProjectileStyles.forEnemy(def.Id),
							color = def.Color:Lerp(Color3.new(1, 1, 1), 0.25),
						})
					end
				else
					-- melee: walk in (round walls when needed) and hit on contact
					if post then
						-- where its squad wants it
					elseif see and os.clock() >= detourUntil then
						approach(troot, dist)
					else
						chase(troot, false)
					end
					if see and dist <= attackRange and os.clock() >= nextAttack then
						nextAttack = os.clock() + cooldown() + windup
						if not telegraph() or not troot.Parent then continue end
						-- a little forgiving: stepping back out of reach dodges it
						if Util.flatDistance(root.Position, troot.Position) <= attackRange * 1.25 and sees(troot) then
							services.CombatService:ApplyDamageToPlayer(target, dmgNow(), root.Position)
							-- Vampiric elites drink from every blow that lands
							if model:GetAttribute("Elite") == "Vampiric" and hum.Health > 0 then
								hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * 0.08)
							end
						end
					end
				end
			end
			task.wait(0.18)
		end
	end)
end

-- ===== boss signature moves =====
local SLAM_WARN = 1.1  -- seconds the ring shows before the slam lands

local function effectAll(payload)
	EnemyService:EffectNear(payload)
end

-- ground slam: a ring shows where it will land, then everyone inside is hit
local function slam(model: Model, def, root: BasePart, hum: Humanoid, damage: number)
	local ground = root.Position - Vector3.new(0, def.Size.Y / 2, 0)
	local radius = def.SlamRadius or def.Size.X * 1.6 + 8
	hum.WalkSpeed = 0
	effectAll({ name = "SlamWarn", cframe = CFrame.new(ground), radius = radius, time = SLAM_WARN })
	-- start the body's wind-up so its strike lands with the slam
	task.wait(SLAM_WARN - 0.45)
	if not model.Parent or hum.Health <= 0 then return end
	model:SetAttribute("AttackSeq", ((model:GetAttribute("AttackSeq") :: number?) or 0) + 1)
	task.wait(0.45)
	if not model.Parent or hum.Health <= 0 then return end
	effectAll({ name = "SlamImpact", cframe = CFrame.new(ground), radius = radius })
	for _, player in Players:GetPlayers() do
		local proot = Util.getRoot(player.Character)
		if proot and Util.flatDistance(proot.Position, ground) <= radius
			and math.abs(proot.Position.Y - ground.Y) < 10 then
			services.CombatService:ApplyDamageToPlayer(player, damage * 1.4, ground)
		end
	end
	task.wait(0.35)
	hum.WalkSpeed = def.MoveSpeed * ((model:GetAttribute("Enraged") and 1.3) or 1) * (1 - ((model:GetAttribute("Slowed") :: number?) or 0))
end

-- volley: a fan of bolts at the target
local function volley(model: Model, def, root: BasePart, hum: Humanoid, damage: number, troot: BasePart)
	model:SetAttribute("AttackSeq", ((model:GetAttribute("AttackSeq") :: number?) or 0) + 1)
	task.wait(0.45)
	if not model.Parent or hum.Health <= 0 or not troot.Parent then return end
	local count = model:GetAttribute("Enraged") and 9 or 5
	local aim = (troot.Position - root.Position) * Vector3.new(1, 0, 1)
	if aim.Magnitude < 0.1 then return end
	local base = CFrame.lookAt(Vector3.zero, aim)
	for i = 1, count do
		local a = math.rad(-36 + 72 * (i - 1) / (count - 1))
		services.ProjectileService:FireEnemyProjectile({ by = root,
			origin = root.Position + Vector3.new(0, def.Size.Y * 0.2, 0),
			direction = (base * CFrame.Angles(0, a, 0)).LookVector,
			speed = 55, range = def.AttackRange + 20, damage = damage * 0.6,
			color = def.Color:Lerp(Color3.new(1, 1, 1), 0.3),
		})
	end
end

function EnemyService:_runBoss(model: Model, def, damage: number)
	task.spawn(function()
		local hum = model:FindFirstChildOfClass("Humanoid") :: Humanoid
		local root = model.PrimaryPart :: BasePart
		local nextMove = os.clock() + 5
		local useSignature = false
		local halved = false -- (its hall wakes once: Shared/Hazards.HALLS)
		while model.Parent and hum.Health > 0 do
			task.wait(0.2)
			if EnemyService:IsOwnerFrozen(model:GetAttribute("RunOwnerUserId")) then continue end
			if not halved and hum.Health <= hum.MaxHealth * 0.5 then
				halved = true
				services.Hazards:Wake(model:GetAttribute("RunOwnerUserId"), model:GetAttribute("RoomId"))
			end
			-- below half health: faster, and the special comes round more often
			if not model:GetAttribute("Enraged") and hum.Health <= hum.MaxHealth * 0.5 then
				model:SetAttribute("Enraged", true)
				hum.WalkSpeed = def.MoveSpeed * 1.3
				effectAll({ name = "BossEnrage", cframe = root.CFrame })
			end
			-- a hero camping one spot gets the next special 1.5s sooner
			if os.clock() < nextMove - 1.5 then continue end
			local target, troot = nil, nil
			local fight = services.ArgusTargeting:FightOf(model)
			local how = "legacy"
			if fight then
				how, target, troot = services.ArgusTargeting:Choose(fight, model, function(r: BasePart)
					return EnemyService:HasLineOfSight(root.Position, r.Position + Vector3.new(0, 1, 0))
				end, nil)
			end
			if how == "legacy" then
				target, troot = EnemyService:_nearestPlayer(root.Position, model:GetAttribute("RunOwnerUserId"))
			end
			if os.clock() < nextMove and not (target and troot and isCamping(target, troot.Position)) then continue end
			if not troot or Util.flatDistance(root.Position, troot.Position) > 90 then continue end
			-- a ranged boss needs a clear shot; it tries again shortly
			if def.Ranged and not EnemyService:HasLineOfSight(root.Position, troot.Position + Vector3.new(0, 1, 0)) then continue end
			nextMove = os.clock() + (model:GetAttribute("Enraged") and 5 or 7.5)
			local dealt = damage * services.Lamps:Dim(model)
			-- every other special is the boss's own signature move
			useSignature = not useSignature
			if useSignature and EnemyMoves.hasSignature(def.Id) then
				EnemyMoves.signature(def.Id, model, def, root, hum, dealt, troot)
			elseif def.Ranged then
				volley(model, def, root, hum, dealt, troot)
			else
				slam(model, def, root, hum, dealt)
			end
		end
	end)
end

-- a run's foes only look at that run's heroes, however full the server is
function EnemyService:_nearestPlayer(pos: Vector3, ownerUserId: number?): (Player?, BasePart?)
	local best, bestRoot, bestDist = nil, nil, math.huge
	for _, player in ownerUserId and services.RunManager:MembersOf(ownerUserId) or Players:GetPlayers() do
		local runState = services.RunManager:GetRunState(player)
		if not runState or not runState.Alive then continue end
		-- with friends still fighting, leave the fallen and the choosing be
		if (runState.Downed or services.UpgradeService:IsChoosing(player)) and services.RunManager:IsCoop(player) then continue end
		local root = Util.getRoot(player.Character)
		if not root then continue end
		local d = Util.flatDistance(pos, root.Position)
		if d < bestDist then
			best, bestRoot, bestDist = player, root, d
		end
	end
	return best, bestRoot
end

-- `hazards`: with the kegs and crystals of Hazards, for a weapon's own swing.
-- Nothing that picks a target by itself should pick those
function EnemyService:GetEnemiesNear(pos: Vector3, radius: number, hazards: boolean?): { Model }
	local out = {}
	for _, enemy in CollectionService:GetTagged("Enemy") do
		-- distance first: most foes in the server belong to other runs
		-- (nothing reaches one that has dug itself under)
		local root = enemy.PrimaryPart
		if root and (root.Position - pos).Magnitude <= radius and not enemy:GetAttribute("Buried")
			and (hazards or not enemy:GetAttribute("Hazard")) then
			local hum = enemy:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then table.insert(out, enemy) end
		end
	end
	return out
end

function EnemyService:ClearAll()
	for _, enemy in CollectionService:GetTagged("Enemy") do
		enemy:Destroy()
	end
	aliveCount = 0
end

return EnemyService
