--!strict
-- DropService
-- Spawns collectible orbs when enemies die: gold orbs (always) and health orbs
-- (sometimes). Orbs bob/spin, and are collected by walking over them (touch).
-- Gold orbs award gold (the only gold source now); health orbs heal (the only
-- in-run healing now, since passive regen has been removed).
--
-- Each orb is tagged with its run owner so only that player can collect it,
-- keeping solo-per-player runs isolated.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local ServerEvents = require(script.Parent.ServerEvents)

local DropService = {}
local services

-- tuning
local HEALTH_DROP_CHANCE = 0.28      -- chance an enemy also drops a health orb
local HEALTH_ORB_PCT = 0.12          -- heals 12% of max health
local BOSS_HEALTH_ORBS = 4           -- bosses always drop several health orbs
local ORB_LIFETIME = 25              -- seconds before an uncollected orb despawns
local PICKUP_RADIUS = 5

local activeOrbs: { [BasePart]: any } = {}

function DropService:Init(s)
	services = s
	if not workspace:FindFirstChild("Orbs") then
		local f = Instance.new("Folder")
		f.Name = "Orbs"
		f.Parent = workspace
	end

	-- single heartbeat loop drives all orb bobbing + pickup checks
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		for orb, data in activeOrbs do
			if not orb.Parent then
				activeOrbs[orb] = nil
				continue
			end
			-- bob + spin
			local bob = math.sin((now - data.born) * 3) * 0.6
			orb.CFrame = CFrame.new(data.basePos + Vector3.new(0, bob, 0))
				* CFrame.Angles(0, (now - data.born) * 2, 0)

			-- pickup check vs the owning player
			local owner = Players:GetPlayerByUserId(data.ownerId)
			if owner then
				local root = Util.getRoot(owner.Character)
				if root and (root.Position - orb.Position).Magnitude <= PICKUP_RADIUS then
					DropService:_collect(orb, data, owner)
				end
			end
		end
	end)
end

local function makeOrb(kind: string, position: Vector3, ownerId: number, amount: number): BasePart
	local orb = Instance.new("Part")
	orb.Shape = Enum.PartType.Ball
	orb.Anchored = true
	orb.CanCollide = false
	orb.CanQuery = false
	orb.Material = Enum.Material.Neon
	orb.Size = (kind == "gold") and Vector3.new(1.6, 1.6, 1.6) or Vector3.new(1.9, 1.9, 1.9)
	orb.Color = (kind == "gold") and Color3.fromRGB(255, 205, 90) or Color3.fromRGB(90, 230, 130)
	orb.Position = position
	orb.Name = (kind == "gold") and "GoldOrb" or "HealthOrb"

	-- soft glow
	local light = Instance.new("PointLight")
	light.Color = orb.Color
	light.Brightness = 2
	light.Range = 9
	light.Parent = orb

	orb.Parent = workspace.Orbs
	return orb
end

function DropService:_spawnOrb(kind: string, position: Vector3, ownerId: number, amount: number)
	-- scatter slightly so multiple orbs don't stack perfectly
	local jitter = Vector3.new(math.random(-3, 3), 0, math.random(-3, 3))
	local pos = position + Vector3.new(0, 2.5, 0) + jitter
	local orb = makeOrb(kind, pos, ownerId, amount)
	activeOrbs[orb] = {
		kind = kind, amount = amount, ownerId = ownerId,
		basePos = pos, born = os.clock(),
	}
	Debris:AddItem(orb, ORB_LIFETIME)
end

function DropService:_collect(orb: BasePart, data, owner: Player)
	activeOrbs[orb] = nil
	local runState = services.RunManager:GetRunState(owner)

	if data.kind == "gold" then
		if runState then
			local gold = data.amount
			runState.Gold += gold
			ServerEvents.GoldCollected:Fire(owner, gold)
		end
		Net:Get(Net.Names.CombatFeedback):FireClient(owner, {
			kind = "pickup", orbKind = "gold", position = orb.Position, amount = data.amount,
		})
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

-- Called by RunManager when an enemy dies. position = where it fell.
function DropService:SpawnDrops(ownerId: number, position: Vector3, goldAmount: number, isBoss: boolean)
	-- gold always drops (split bosses into a few orbs for a satisfying burst)
	if isBoss then
		local orbs = 6
		for _ = 1, orbs do
			DropService:_spawnOrb("gold", position, ownerId, math.max(1, math.floor(goldAmount / orbs)))
		end
		for _ = 1, BOSS_HEALTH_ORBS do
			DropService:_spawnOrb("health", position, ownerId, 0)
		end
	else
		DropService:_spawnOrb("gold", position, ownerId, math.max(1, goldAmount))
		if math.random() < HEALTH_DROP_CHANCE then
			DropService:_spawnOrb("health", position, ownerId, 0)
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
end

return DropService
