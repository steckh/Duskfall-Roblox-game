--!strict
-- DropService
-- Spawns collectible orbs when enemies die: gold coins (always) and heart
-- crystals (sometimes), using the generated pickups in Assets/Pickups when the
-- place has them. Orbs bob/spin, and are collected by walking over them (touch).
-- Gold orbs award gold (the only gold source now); health orbs heal (there is
-- no passive regen; see also GameConfig.FloorHeal).
--
-- Each orb carries the run it belongs to (RunManager's group Id) or one hero's
-- UserId. A run's orb can be picked up by anyone in the party; its gold is paid
-- to every hero in full, while a heart heals the one who took it.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")
local CollectionService = game:GetService("CollectionService")

local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local ServerEvents = require(script.Parent.ServerEvents)

local DropService = {}
local services

-- tuning
local HEALTH_DROP_CHANCE = 0.02      -- chance an enemy also drops a health orb (rare on purpose)
local HEALTH_ORB_PCT = 0.12          -- heals 12% of max health
local BOSS_HEALTH_ORBS = 1           -- a boss leaves one heart
local ORB_LIFETIME = 25              -- seconds before an uncollected orb despawns
local PICKUP_RADIUS = 5
local MAGNET_RADIUS = 12              -- gold this close flies to its owner
local TweenService = game:GetService("TweenService")

local activeOrbs: { [BasePart]: any } = {}

-- who may collect this orb
local function ownersOf(id: number): { Player }
	local group = services.RunManager:MembersOf(id)
	if #group > 0 then return group end
	local p = Players:GetPlayerByUserId(id)
	return p and { p } or {}
end

function DropService:Init(s)
	services = s
	if not workspace:FindFirstChild("Orbs") then
		local f = Instance.new("Folder")
		f.Name = "Orbs"
		f.Parent = workspace
	end

	-- one heartbeat loop checks every orb for pickup. The bob and spin run on
	-- each client (Client/Bobber), so a moving orb costs no network traffic
	-- where each run's heroes stand, looked up once a frame however many orbs
	-- that run has lying about
	local standing: { [number]: { { player: Player, at: Vector3 } } } = {}
	local function heroesOf(id: number)
		local list = {}
		for _, p in ownersOf(id) do
			local root = Util.getRoot(p.Character)
			if root then table.insert(list, { player = p, at = root.Position }) end
		end
		standing[id] = list
		return list
	end
	RunService.Heartbeat:Connect(function()
		if next(activeOrbs) == nil then return end
		table.clear(standing)
		for orb, data in activeOrbs do
			if not orb.Parent then
				activeOrbs[orb] = nil
				continue
			end
			-- pickup check vs the owning player (an orb only moves once it flies)
			local at = data.flying and orb.Position or data.basePos
			for _, hero in standing[data.ownerId] or heroesOf(data.ownerId) do
				local owner = hero.player
				local d = (hero.at - at).Magnitude
				if d <= PICKUP_RADIUS then
					local rs = services.RunManager:GetRunState(owner)
					-- a downed hero can't take the heart they fell on
					if not (rs and rs.Downed and data.kind ~= "gold") then
						DropService:_collect(orb, data, owner)
						break
					end
				elseif data.kind == "gold" and d <= MAGNET_RADIUS and not data.flying then
					DropService:_fly(orb, data, owner)
					break
				end
			end
		end
	end)
end

-- the generated pickup (Assets/Pickups/<name>) as one part `size` studs across,
-- or nil when the place has none
local function pickupMesh(name: string, size: number): BasePart?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Pickups")
	local template = folder and folder:FindFirstChild(name)
	if not template then return nil end
	local model = template:Clone()
	local _, ext = model:GetBoundingBox()
	local longest = math.max(ext.X, ext.Y, ext.Z)
	if longest > 0 then model:ScaleTo(model:GetScale() * (size / longest)) end
	local mesh = model:FindFirstChildWhichIsA("BasePart", true)
	if mesh then mesh.Parent = nil end
	model:Destroy()
	return mesh
end

local function buildOrb(kind: string): BasePart
	local gold = kind == "gold"
	local color = gold and Color3.fromRGB(255, 205, 90) or Color3.fromRGB(240, 80, 90)
	local orb = pickupMesh(gold and "Coin" or "Heart", gold and 1.7 or 2)
	if not orb then
		local ball = Instance.new("Part")
		ball.Shape = Enum.PartType.Ball
		ball.Material = Enum.Material.Neon
		ball.Size = gold and Vector3.new(1.6, 1.6, 1.6) or Vector3.new(1.9, 1.9, 1.9)
		ball.Color = color
		orb = ball
	end
	local o = orb :: BasePart
	if not gold and o:IsA("MeshPart") then
		-- the heart reads best as a solid red crystal rather than its pale texture
		o.TextureID = ""
		o.Color = Color3.fromRGB(214, 46, 66)
		o.Material = Enum.Material.Glass
		o.Transparency = 0.1
		o.Reflectance = 0.15
	end
	o.Anchored = true
	o.CanCollide = false
	o.CanQuery = false
	o.CanTouch = false
	o.Name = gold and "GoldOrb" or "HealthOrb"

	-- a faint glow (a boss drops ten at once, so keep each one dim), plus a few
	-- motes so a pickup reads from across the room
	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = 0.5
	light.Range = 6
	light.Parent = o
	local motes = Instance.new("ParticleEmitter")
	motes.Color = ColorSequence.new(color)
	motes.LightEmission = 1
	motes.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.18), NumberSequenceKeypoint.new(1, 0) })
	motes.Transparency = NumberSequence.new(0.2)
	motes.Lifetime = NumberRange.new(0.6, 1.1)
	motes.Rate = 6
	motes.Speed = NumberRange.new(0.6, 1.4)
	motes.SpreadAngle = Vector2.new(180, 180)
	motes.Acceleration = Vector3.new(0, 1.5, 0)
	motes.Parent = o
	return o
end

-- every orb of a kind looks the same, so it is measured, scaled and dressed
-- once and then copied (a foe dies every second or so)
local orbOf: { [string]: BasePart } = {}
local function makeOrb(kind: string, position: Vector3): BasePart
	local first = orbOf[kind] or buildOrb(kind)
	orbOf[kind] = first
	local o = first:Clone()
	o.Position = position
	o.Parent = workspace.Orbs
	return o
end

function DropService:_spawnOrb(kind: string, position: Vector3, ownerId: number, amount: number, scaled: boolean?)
	-- scatter slightly so multiple orbs don't stack perfectly
	local jitter = Vector3.new(math.random(-3, 3), 0, math.random(-3, 3))
	local pos = position + Vector3.new(0, 2.5, 0) + jitter
	local orb = makeOrb(kind, pos)
	orb:SetAttribute("BobAmp", 0.6)
	orb:SetAttribute("BobSpeed", 3)
	orb:SetAttribute("BobSpin", kind == "gold" and 3 or 1.5)
	CollectionService:AddTag(orb, "Bob")
	activeOrbs[orb] = {
		kind = kind, amount = amount, ownerId = ownerId, scaled = scaled,
		basePos = pos, born = os.clock(),
	}
	Debris:AddItem(orb, ORB_LIFETIME)
end

-- gold drawn to its owner: a short flight, then it's collected
function DropService:_fly(orb: BasePart, data, owner: Player)
	data.flying = true
	local root = Util.getRoot(owner.Character)
	if not root then return end
	orb.Anchored = true
	CollectionService:RemoveTag(orb, "Bob") -- the client's bob would hold it in place
	TweenService:Create(orb, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ Position = root.Position + Vector3.new(0, 1, 0) }):Play()
	task.delay(0.22, function()
		if activeOrbs[orb] == data then DropService:_collect(orb, data, owner) end
	end)
end

-- a cleared room hands over its loose gold (heart crystals still wait to be
-- picked up: healing is a choice)
function DropService:CollectGold(owner: Player)
	local runId = services.RunManager:RunId(owner)
	for orb, data in activeOrbs do
		if data.kind == "gold" and (data.ownerId == owner.UserId or data.ownerId == runId) and not data.flying and orb.Parent then
			DropService:_fly(orb, data, owner)
		end
	end
end

function DropService:_collect(orb: BasePart, data, owner: Player)
	activeOrbs[orb] = nil
	if data.kind == "gold" then
		for _, p in ownersOf(data.ownerId) do
			local runState = services.RunManager:GetRunState(p)
			-- gold from foes takes each hero's own gold bonuses
			local gold = math.max(1, math.floor(data.amount * (data.scaled and services.RunManager:GoldMult(p) or 1)))
			if runState then
				runState.Gold += gold
				ServerEvents.GoldCollected:Fire(p, gold)
			end
			Net:Get(Net.Names.CombatFeedback):FireClient(p, {
				kind = "pickup", orbKind = "gold", position = orb.Position, amount = gold,
			})
		end
	else -- health
		local hum = Util.getHumanoid(owner.Character)
		if hum then
			local heal = hum.MaxHealth * HEALTH_ORB_PCT
			hum.Health = math.min(hum.MaxHealth, hum.Health + heal)
		end
		Net:Get(Net.Names.CombatFeedback):FireClient(owner, {
			kind = "pickup", orbKind = "health", position = orb.Position, amount = math.floor(HEALTH_ORB_PCT * 100),
		})
	end

	orb:Destroy()
end

-- Called by RunManager when an enemy dies. position = where it fell. `scaled`
-- gold still takes the collector's gold bonuses (see _collect). goldAmount nil:
-- this foe's gold is held back (PactRules:Withhold).
function DropService:SpawnDrops(ownerId: number, position: Vector3, goldAmount: number?, isBoss: boolean, scaled: boolean?)
	local function amount(n: number): number
		return scaled and n or math.max(1, math.floor(n))
	end
	-- gold always drops (split bosses into a few orbs for a satisfying burst)
	if isBoss and goldAmount then
		local orbs = 6
		for _ = 1, orbs do
			DropService:_spawnOrb("gold", position, ownerId, amount(goldAmount / orbs), scaled)
		end
		for _ = 1, BOSS_HEALTH_ORBS do
			DropService:_spawnOrb("health", position, ownerId, 0)
		end
	else
		if goldAmount then DropService:_spawnOrb("gold", position, ownerId, amount(goldAmount), scaled) end
		if math.random() < HEALTH_DROP_CHANCE then
			DropService:_spawnOrb("health", position, ownerId, 0)
		end
	end
end

-- ===== weapon loot =====
-- A found weapon lies on the floor: its own model (Shared/WeaponModels)
-- turning slowly above a rarity-coloured beam, with a prompt to equip it for the
-- rest of the run. Only the run's owner can take it.
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local WeaponModels = require(ReplicatedStorage.Shared.WeaponModels)
local WeaponAuraFX = require(ReplicatedStorage.Shared.WeaponAuraFX)
local RARITY_COLOR = {
	Common = Color3.fromRGB(200, 200, 205), Uncommon = Color3.fromRGB(90, 220, 130),
	Rare = Color3.fromRGB(80, 150, 255), Epic = Color3.fromRGB(190, 110, 255),
	Legendary = Color3.fromRGB(255, 195, 70),
}
local weaponLoot: { [Model]: number } = {}

function DropService:SpawnWeapon(ownerId: number, position: Vector3, weaponId: string)
	local w = Weapons[weaponId]
	if not w then return end
	local color = RARITY_COLOR[w.Rarity] or RARITY_COLOR.Common
	local model = Instance.new("Model")
	model.Name = "WeaponLoot"

	-- the very weapon a hero would carry (its parts are welded to `body`)
	local built = WeaponModels.build(weaponId, 3.2)
	local aura = Weapons.auraOf(weaponId)
	if aura then WeaponAuraFX.onWeapon(built, aura, false) end
	local body = built.PrimaryPart :: BasePart
	for _, p in built:GetChildren() do p.Parent = model end
	built:Destroy()
	body.Name = "Item"
	body.Anchored = true
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false

	-- a soft pillar of light, the classic "loot here" read
	local beam = Instance.new("Part")
	beam.Name = "Beam"
	beam.Shape = Enum.PartType.Cylinder
	beam.Size = Vector3.new(14, 0.55, 0.55)
	beam.Material = Enum.Material.Neon
	beam.Color = color
	beam.Transparency = 0.86
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.CFrame = CFrame.new(position + Vector3.new(0, 6, 0)) * CFrame.Angles(0, 0, math.rad(90))
	beam.Parent = model

	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = 1.2
	light.Range = 12
	light.Parent = body

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Equip"
	local tr = Weapons.traitOf(weaponId)
	local sig = Weapons.signatureOf(weaponId)
	prompt.ObjectText = ("%s (%s) · %s%s%s%s"):format(w.Name, w.Rarity, Weapons.statLine(weaponId), tr and (" · " .. tr.Name) or "",
		sig and (" · " .. sig.Name) or "", aura and (" · " .. aura.Name .. " aura") or "")
	-- what its aura does, readable from up close
	if aura then
		local bb = Instance.new("BillboardGui")
		bb.Name = "AuraNote"
		bb.Size = UDim2.fromOffset(300, 54)
		bb.StudsOffsetWorldSpace = Vector3.new(0, 3.4, 0)
		bb.MaxDistance = 16
		bb.LightInfluence = 0
		local note = Instance.new("TextLabel")
		note.BackgroundTransparency = 1
		note.Size = UDim2.fromScale(1, 1)
		note.Font = Enum.Font.BuilderSansBold
		note.TextSize = 14
		note.TextWrapped = true
		note.TextYAlignment = Enum.TextYAlignment.Bottom
		note.TextColor3 = aura.Color2
		note.TextStrokeTransparency = 0.3
		note.Text = ("%s: %s"):format(aura.Name, aura.Text)
		note.Parent = bb
		bb.Parent = body
	end
	prompt.HoldDuration = 0.25
	prompt.KeyboardKeyCode = Enum.KeyCode.F  -- E already interacts with rooms
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonR1 -- (X, its default, is the roll)
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = body
	prompt.Triggered:Connect(function(player)
		if player.UserId ~= ownerId or not model.Parent then return end
		local rs = services.RunManager:GetRunState(player)
		if rs and rs.Downed then return end
		model:Destroy()
		weaponLoot[model] = nil
		services.RunManager:EquipWeapon(player, weaponId)
	end)

	-- (each player's own device hides the prompts of other heroes' weapons: Client/LootPrompts)
	prompt:SetAttribute("Owner", ownerId)
	prompt:AddTag("LootPrompt")

	model.PrimaryPart = body
	model.Parent = workspace.Orbs
	weaponLoot[model] = ownerId

	-- turn slowly where it fell (animated on each client by Client/Bobber)
	body.CFrame = CFrame.new(position + Vector3.new(0, 2.2, 0)) * CFrame.Angles(0, 0, math.rad(20))
	body:SetAttribute("BobAmp", 0.25)
	body:SetAttribute("BobSpeed", 2)
	body:SetAttribute("BobSpin", 0.9)
	body:SetAttribute("BobTilt", 20)
	CollectionService:AddTag(body, "Bob")
end

-- Clear what lies near a spot that is about to go (a raided camp). Gold that
-- was earned there is paid to `owner`'s run first.
function DropService:ClearNear(at: Vector3, radius: number, owner: Player?)
	for orb, data in table.clone(activeOrbs) do
		if (data.basePos - at).Magnitude <= radius then
			if owner and data.kind == "gold" and orb.Parent then
				DropService:_collect(orb, data, owner)
			else
				activeOrbs[orb] = nil
				orb:Destroy()
			end
		end
	end
	for model in weaponLoot do
		if (model:GetPivot().Position - at).Magnitude <= radius then
			weaponLoot[model] = nil
			model:Destroy()
		end
	end
end

-- clear a player's orbs when their run ends
function DropService:ClearForOwner(ownerId: number)
	for orb, data in activeOrbs do
		if data.ownerId == ownerId then
			activeOrbs[orb] = nil
			if orb.Parent then orb:Destroy() end
		end
	end
	for model, id in weaponLoot do
		if id == ownerId then
			weaponLoot[model] = nil
			if model.Parent then model:Destroy() end
		end
	end
end

return DropService
