--!strict
-- EnemyService
-- Spawns enemy rigs (built from code so no pre-made models are required), runs
-- their AI (chase nearest player, melee or ranged attacks), and handles death
-- with kill credit + the "explode on kill" boon. Enemy HP lives on its Humanoid.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local Enemies = require(ReplicatedStorage.Shared.Enemies)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Util = require(ReplicatedStorage.Shared.Util)
local ServerEvents = require(script.Parent.ServerEvents)

local EnemyService = {}
local services

local aliveCount = 0

-- when an owner is "frozen" (choosing a level-up upgrade), their enemies idle
local frozenOwners: { [number]: boolean } = {}

function EnemyService:SetOwnerFrozen(ownerUserId: number, frozen: boolean)
	frozenOwners[ownerUserId] = frozen and true or nil
end

function EnemyService:IsOwnerFrozen(ownerUserId: number?): boolean
	return ownerUserId ~= nil and frozenOwners[ownerUserId] == true
end

function EnemyService:Init(s)
	services = s
	local folder = workspace:FindFirstChild("Enemies")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Enemies"
		folder.Parent = workspace
	end
	if not workspace:FindFirstChild("Projectiles") then
		local p = Instance.new("Folder")
		p.Name = "Projectiles"
		p.Parent = workspace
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
	Boss_SlimeKing = {"crown"}, Boss_BoneLord = {"crown", "spikes"},
	Boss_SpiderQueen = {"spider", "crown"}, Boss_BruteChieftain = {"horns", "crown"},
	Boss_Lich = {"orb", "crown"}, Boss_Archmage = {"orb", "crown"},
	Boss_Titan = {"spikes", "crown"}, Boss_DuskWyrm = {"horns", "crown"},
	Boss_Nightmare = {"horns", "crown"},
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

local function buildRig(def, scaledHealth: number): Model
	local model = Instance.new("Model")
	model.Name = def.Name

	local body = Instance.new("Part")
	body.Name = "HumanoidRootPart"
	body.Size = def.Size
	body.Color = def.Color
	body.Material = Enum.Material.SmoothPlastic
	body.Anchored = false
	body.CanCollide = true
	body.Parent = model

	-- simple "eyes" so facing is readable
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

	local hum = Instance.new("Humanoid")
	hum.MaxHealth = scaledHealth
	hum.Health = scaledHealth
	hum.WalkSpeed = def.MoveSpeed
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.DisplayWhenDamaged
	hum.Parent = model

	decorate(model, body, def)

	model.PrimaryPart = body
	return model
end

-- Spawn one enemy at a position, scaled to the floor.
function EnemyService:Spawn(enemyId: string, position: Vector3, floor: number, ownerUserId: number?): Model?
	local def = Enemies[enemyId]
	if not def then return nil end

	local diff = GameConfig.GetFloorDifficulty(floor)
	local health = def.MaxHealth * diff
	local damage = def.Damage * diff

	local model = buildRig(def, health)
	model:SetAttribute("EnemyId", enemyId)
	model:SetAttribute("IsBoss", def.IsBoss == true)
	model:SetAttribute("Damage", damage)
	model:SetAttribute("XPValue", def.XP)
	model:SetAttribute("GoldValue", def.Gold)
	model:SetAttribute("Floor", floor)
	model:SetAttribute("Ranged", def.Ranged == true)
	if ownerUserId then
		model:SetAttribute("RunOwnerUserId", ownerUserId)
	end

	model.PrimaryPart.CFrame = CFrame.new(position + Vector3.new(0, def.Size.Y, 0))
	model.Parent = workspace.Enemies
	CollectionService:AddTag(model, "Enemy")
	aliveCount += 1

	local hum = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local diedConn
	diedConn = hum.Died:Connect(function()
		diedConn:Disconnect()
		EnemyService:_onEnemyDied(model, def)
	end)

	EnemyService:_runAI(model, def, damage)
	return model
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
			services.RunManager:PlayEffectAll("Explosion", CFrame.new(root.Position))
		end
	end

	if def.IsBoss then
		ServerEvents.BossDied:Fire(model, killer)
	end
	ServerEvents.EnemyDied:Fire(model, killer, {
		xp = model:GetAttribute("XPValue") or 0,
		gold = model:GetAttribute("GoldValue") or 0,
		isBoss = def.IsBoss == true,
	})

	-- brief death fade then cleanup
	task.delay(0.15, function()
		if model.Parent then model:Destroy() end
	end)
end

-- AI: chase nearest alive player; attack when in range and off cooldown.
function EnemyService:_runAI(model: Model, def, damage: number)
	task.spawn(function()
		local hum = model:FindFirstChildOfClass("Humanoid") :: Humanoid
		local root = model.PrimaryPart
		local nextAttack = 0
		local ranged = def.Ranged == true
		local attackRange = def.AttackRange

		while model.Parent and hum.Health > 0 do
			-- while the owner is choosing a level-up upgrade, freeze in place
			if EnemyService:IsOwnerFrozen(model:GetAttribute("RunOwnerUserId")) then
				hum:MoveTo(root.Position)  -- stop moving
				task.wait(0.1)
				continue
			end
			local target, troot = EnemyService:_nearestPlayer(root.Position)
			if target and troot then
				local dist = Util.flatDistance(root.Position, troot.Position)

				if ranged then
					-- keep some distance and shoot
					if dist > attackRange then
						hum:MoveTo(troot.Position)
					elseif dist < attackRange * 0.6 then
						-- back away
						local away = (root.Position - troot.Position)
						hum:MoveTo(root.Position + Vector3.new(away.X, 0, away.Z).Unit * 6)
					else
						hum:MoveTo(root.Position) -- stop
					end
					if dist <= attackRange and os.clock() >= nextAttack then
						nextAttack = os.clock() + def.AttackCooldown
						local dir = (troot.Position - root.Position).Unit
						services.ProjectileService:FireEnemyProjectile({
							origin = root.Position + Vector3.new(0, 1, 0),
							direction = dir, speed = 80, range = attackRange + 10,
							damage = damage,
						})
					end
				else
					-- melee: walk in and hit on contact
					hum:MoveTo(troot.Position)
					if dist <= attackRange and os.clock() >= nextAttack then
						nextAttack = os.clock() + def.AttackCooldown
						services.CombatService:ApplyDamageToPlayer(target, damage, root.Position)
					end
				end
			end
			task.wait(0.18)
		end
	end)
end

function EnemyService:_nearestPlayer(pos: Vector3): (Player?, BasePart?)
	local best, bestRoot, bestDist = nil, nil, math.huge
	for _, player in Players:GetPlayers() do
		local runState = services.RunManager:GetRunState(player)
		if not runState or not runState.Alive then continue end
		local root = Util.getRoot(player.Character)
		if not root then continue end
		local d = Util.flatDistance(pos, root.Position)
		if d < bestDist then
			best, bestRoot, bestDist = player, root, d
		end
	end
	return best, bestRoot
end

function EnemyService:GetEnemiesNear(pos: Vector3, radius: number): { Model }
	local out = {}
	for _, enemy in CollectionService:GetTagged("Enemy") do
		local root = enemy.PrimaryPart
		local hum = enemy:FindFirstChildOfClass("Humanoid")
		if root and hum and hum.Health > 0 then
			if (root.Position - pos).Magnitude <= radius then
				table.insert(out, enemy)
			end
		end
	end
	return out
end

function EnemyService:CountAlive(): number
	local n = 0
	for _, enemy in CollectionService:GetTagged("Enemy") do
		local hum = enemy:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 then n += 1 end
	end
	return n
end

function EnemyService:ClearAll()
	for _, enemy in CollectionService:GetTagged("Enemy") do
		enemy:Destroy()
	end
	aliveCount = 0
end

return EnemyService
