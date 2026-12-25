--!strict
-- AudioController (client)
-- All of Duskfall's sound: short effects for combat and pickups, a music bed that
-- follows where the hero is (hub, the biome's depth, a boss fight) and a quiet
-- ambience layer that grows darker as the dungeon gets wilder.
--
-- Built on the Audio API: every AudioPlayer is wired to one AudioDeviceOutput.
-- Effects are 2D with distance-based volume from the local hero, which reads
-- well with the overhead camera. Each effect keeps a small pool of players so
-- the same sound can overlap itself.
--
-- Sounds are licensed library audio from the Creator Store (Pro Sound Effects,
-- APM Music, DistroKid), free to use in any experience.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Theme = require(ReplicatedStorage.Shared.Theme)

local AudioController = {}

local player = Players.LocalPlayer

local function asset(id: number): string
	return "rbxassetid://" .. tostring(id)
end

-- name -> { id, volume, pitch jitter, pool size, base speed }
type Sfx = { id: number, vol: number, jitter: number, pool: number, speed: number? }
local SFX: { [string]: Sfx } = {
	Swing = { id = 9113305631, vol = 0.45, jitter = 0.12, pool = 4, speed = 1.25 },
	Hit = { id = 9113573976, vol = 0.6, jitter = 0.15, pool = 6 },
	Crit = { id = 9113573976, vol = 0.95, jitter = 0.05, pool = 3, speed = 0.75 },
	Hurt = { id = 9113573976, vol = 0.8, jitter = 0.05, pool = 2, speed = 0.6 },
	Block = { id = 9119072660, vol = 0.6, jitter = 0.08, pool = 3 },
	Coin = { id = 9125445719, vol = 0.35, jitter = 0.15, pool = 4, speed = 1.3 },
	Heal = { id = 9116394545, vol = 0.45, jitter = 0.05, pool = 2, speed = 1.2 },
	Chime = { id = 9116394876, vol = 0.55, jitter = 0, pool = 2 },
	Whoosh = { id = 9120734010, vol = 0.35, jitter = 0.1, pool = 3, speed = 1.4 },
	Slam = { id = 9113573976, vol = 1, jitter = 0.05, pool = 3, speed = 0.4 },
	Roar = { id = 9113980644, vol = 0.8, jitter = 0.05, pool = 2 },
	Magic = { id = 9116395089, vol = 0.45, jitter = 0.1, pool = 2, speed = 0.8 },
}

-- music beds (looped, crossfaded)
local MUSIC = {
	Hub = { id = 120857837616269, vol = 0.35 }, -- "Hearth"
	Shallow = { id = 121329066160375, vol = 0.3 }, -- "CORRIDORS"
	Deep = { id = 1848159364, vol = 0.32 }, -- "Darkness On The Edge Of Time"
	Boss = { id = 1838626086, vol = 0.42 }, -- "Hell Ride (Light No Choir)"
}
local AMBIENCE = {
	Shallow = { id = 9114625745, vol = 0.18 }, -- eerie wind
	Deep = { id = 9113048986, vol = 0.22 }, -- afterworld rumble and whispers
}

local output: AudioDeviceOutput
local folder: Folder
local pools: { [string]: { players: { AudioPlayer }, next: number } } = {}

local function wire(src: Instance, dst: Instance)
	local w = Instance.new("Wire")
	w.SourceInstance = src
	w.TargetInstance = dst
	w.Parent = src
end

local function newPlayer(id: number, name: string): AudioPlayer
	local p = Instance.new("AudioPlayer")
	p.Name = name
	p.Asset = asset(id)
	p.Parent = folder
	wire(p, output)
	return p
end

-- volume scale for an effect at a world position (nil = full volume)
local function falloff(pos: Vector3?): number
	if not pos then return 1 end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local from = root and root.Position or Workspace.CurrentCamera.Focus.Position
	local d = (pos - from).Magnitude
	if d <= 20 then return 1 end
	return math.clamp(1 - (d - 20) / 90, 0, 1)
end

-- Play a named effect. `pos` attenuates by distance; `vol`/`speed` scale it.
function AudioController:Play(name: string, pos: Vector3?, vol: number?, speed: number?)
	local def = SFX[name]
	local pool = pools[name]
	if not def or not pool then return end
	local v = def.vol * falloff(pos) * (vol or 1) * ((player:GetAttribute("OptSfx") :: number?) or 1)
	if v <= 0.02 then return end
	local p = pool.players[pool.next]
	pool.next = pool.next % #pool.players + 1
	p:Stop()
	p.TimePosition = 0
	p.Volume = v
	p.PlaybackSpeed = (def.speed or 1) * (speed or 1) * (1 + (math.random() * 2 - 1) * def.jitter)
	p:Play()
end

-- ===== music and ambience =====

type Bed = { player: AudioPlayer, target: number, base: number, cur: number } -- cur: the volume now
local beds: { [string]: Bed } = {}
local currentMusic: string? = nil
local currentAmbience: string? = nil

local function makeBed(key: string, id: number, vol: number)
	local p = newPlayer(id, key)
	p.Looping = true
	p.Volume = 0
	beds[key] = { player = p, target = 0, base = vol, cur = 0 }
end

local function setLayer(prefix: string, key: string?)
	for k, bed in beds do
		if string.sub(k, 1, #prefix) == prefix then
			bed.target = (key and k == prefix .. key) and bed.base or 0
			if bed.target > 0 and not bed.player.IsPlaying then
				bed.player.TimePosition = 0
				bed.player:Play()
			end
		end
	end
end

local function setMusic(key: string?)
	if key == currentMusic then return end
	currentMusic = key
	setLayer("M_", key)
end

local function setAmbience(key: string?)
	if key == currentAmbience then return end
	currentAmbience = key
	setLayer("A_", key)
end

local inRun = false
local floor = 0
local duck = 1 -- music multiplier (the intro narration ducks it)

function AudioController:SetDuck(m: number)
	duck = m
end

local function bossNearby(): boolean
	local enemies = Workspace:FindFirstChild("Enemies")
	if not enemies then return false end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return false end
	for _, m in enemies:GetChildren() do
		if m:IsA("Model") and m:GetAttribute("IsBoss") == true and not m:GetAttribute("Dead") then
			local pp = m.PrimaryPart
			if pp and (pp.Position - root.Position).Magnitude < 160 then return true end
		end
	end
	return false
end

local function pickBeds()
	if not inRun then
		setMusic("Hub")
		setAmbience(nil)
		return
	end
	local wild = Theme.biomeFor(math.max(floor, 1)).Wild
	setMusic(bossNearby() and "Boss" or (wild >= 0.6 and "Deep" or "Shallow"))
	setAmbience(wild >= 0.6 and "Deep" or "Shallow")
end

function AudioController:OnFloorChanged(d)
	inRun = true
	floor = d.floor or floor
	pickBeds()
end

function AudioController:SetInRun(v: boolean)
	inRun = v
	if not v then floor = 0 end
	pickBeds()
end

-- ===== hooks from other controllers =====

function AudioController:OnCombatFeedback(d)
	local k = d.kind
	if k == "damage" then
		-- effect ticks (bleed, burn, chain) stay quiet
		if not d.dot then self:Play(d.blocked and "Block" or (d.crit and "Crit" or "Hit"), d.position) end
	elseif k == "hurt" then
		self:Play("Hurt")
	elseif k == "block" then
		self:Play("Block", d.position)
	elseif k == "dodge" then
		self:Play("Whoosh", d.position)
	elseif k == "pickup" then
		self:Play(d.orbKind == "gold" and "Coin" or "Heal", d.position)
	end
end

local EFFECT_SOUNDS: { [string]: { string } } = {
	SlamImpact = { "Slam" },
	RockFall = { "Slam" },
	Explosion = { "Slam" },
	Meteor = { "Slam" },
	BossEnrage = { "Roar" },
	Summon = { "Magic" },
	Blink = { "Whoosh" },
	Dash = { "Whoosh" },
	Whirlwind = { "Whoosh" },
	Shadowstep = { "Whoosh", "Magic" },
	FrostNova = { "Magic", "Slam" },
	Leap = { "Whoosh" },
	Flurry = { "Swing" },
	Fan = { "Block" },
	SoulHarvest = { "Whoosh", "Magic" },
	Souls = { "Heal" },
	Storm = { "Magic" },
	Lightning = { "Slam" },
	Meteorite = { "Slam" },
	GeodeMined = { "Chime", "Magic" },
	LastStand = { "Chime" },
	LevelUp = { "Chime" },
	Phoenix = { "Chime", "Magic" },
	SetBonus = { "Chime" },
	Lob = { "Whoosh" }, -- and the rest of FoeEffects
	Lash = { "Swing" },
	Burrow = { "Whoosh" },
	Mend = { "Magic" },
	Beam = { "Magic" },
	Breath = { "Whoosh" },
	Wave = { "Slam" },
	Shatter = { "Block" },
	Swing = { "Swing" },
	Roll = { "Whoosh" },
}

function AudioController:OnEffect(d)
	local list = EFFECT_SOUNDS[d.name]
	if not list then return end
	-- the local hero's own swing is played by the input path, not the relay
	if (d.name == "Swing" or d.name == "Roll") and d.userId == player.UserId then return end
	local pos = d.position or (d.cframe and d.cframe.Position) or nil
	for _, n in list do
		self:Play(n, pos)
	end
end

function AudioController:Init(ctx)
	folder = Instance.new("Folder")
	folder.Name = "DuskfallAudio"
	folder.Parent = SoundService
	output = Instance.new("AudioDeviceOutput")
	output.Parent = folder

	for name, def in SFX do
		local list = {}
		for i = 1, def.pool do
			table.insert(list, newPlayer(def.id, name .. i))
		end
		pools[name] = { players = list, next = 1 }
	end
	for k, m in MUSIC do makeBed("M_" .. k, m.id, m.vol) end
	for k, a in AMBIENCE do makeBed("A_" .. k, a.id, a.vol) end

	-- the local hero's swings, chained onto EquipmentController's trigger
	local prev = ctx.triggerSwing
	ctx.triggerSwing = function(...)
		AudioController:Play("Swing")
		if prev then return prev(...) end
	end
	ctx.audio = AudioController

	-- fade beds toward their targets; recheck for bosses twice a second
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		local level = duck * ((player:GetAttribute("OptMusic") :: number?) or 1)
		local most = dt * 0.35
		for _, bed in beds do
			local p = bed.player
			local target = bed.target * level
			-- a bed that has reached its level is left alone
			if bed.cur ~= target then
				local gap = target - bed.cur
				bed.cur = math.abs(gap) <= most and target or bed.cur + math.sign(gap) * most
				p.Volume = bed.cur
			end
			if bed.target == 0 and bed.cur <= 0.001 and p.IsPlaying then p:Stop() end
		end
		acc += dt
		if acc > 0.5 then
			acc = 0
			if inRun then pickBeds() end
		end
	end)
	pickBeds()
end

return AudioController
