--!strict
-- EquipmentController
-- Dresses every hero in the server with their gear and animates how they hold
-- and use it. All of it is cosmetic and built on each client; combat is
-- server-authoritative.
--
-- Gear: the weapon sits in the closed right fist (a bow in the left, a book at
-- the belt); daggers come in pairs, one in each hand. Which one follows the character's WeaponId attribute (its look comes
-- from Shared/WeaponModels, its aura from Shared/WeaponAuraFX); how it is held
-- follows WeaponFamily, or HeroFamily in the castle.
--
-- Poses are layered over the default walk and idle every PreSimulation step
-- (after the Animator has written the joints). The moves themselves are data, in
-- HeroMoves:
--   carry    how a big weapon is carried in the castle
--   stance   the weapon held ready in a run
--   aim      shooters keep their weapon up while the shots keep coming
--   swing    the attack, two or three in turn for most weapons
--   ability  whole-body moves for class abilities
-- When a weapon has a second grip the free arm is worked out from it, so the
-- hand stays on the haft or the string whatever the other arm does.
-- Swing length follows the weapon's real attack interval (the server publishes
-- AttackInterval on the character), and the slash arc follows the blade's path.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Cosmetics = require(ReplicatedStorage.Shared.Cosmetics)
local Mastery = require(ReplicatedStorage.Shared.Mastery)

local player = Players.LocalPlayer
local EquipmentController = {}
local ctx

local rad = math.rad

local Weapons = require(ReplicatedStorage.Shared.Weapons)
local WeaponModels = require(ReplicatedStorage.Shared.WeaponModels)
local WeaponAuraFX = require(ReplicatedStorage.Shared.WeaponAuraFX)
local PerfController = require(script.Parent.PerfController)
local HeroBody = require(script.Parent.HeroBody)
local BeastForm = require(script.Parent.BeastForm)
local FxKit = require(script.Parent.FxKit)
local HeroMoves = require(script.Parent.HeroMoves)
local LanternSwing = require(script.Parent.LanternSwing)

local function makePart(name, size, color, material): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.Metal
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.Anchored = false
	return p
end

local function weld(a: BasePart, b: BasePart, c0: CFrame): Motor6D
	local m = Instance.new("Motor6D")
	m.Part0 = a
	m.Part1 = b
	m.C0 = c0
	m.Parent = b
	return m
end

-- Per weapon family: how long it is in studs, the way it is held and used (see
-- HeroMoves.STYLES), and whether the other hand carries a second one.
type Grip = { len: number, style: string, dual: boolean? }
local GRIPS: { [string]: Grip } = {
	Sword = { len = 3.3, style = "blade" },
	Mace = { len = 3.2, style = "club" },
	Axe = { len = 3.6, style = "axe" },
	Dagger = { len = 2.0, style = "twin", dual = true },
	Spear = { len = 6.6, style = "spear" },
	Scythe = { len = 5.6, style = "scythe" },
	Staff = { len = 5.6, style = "staff" },
	Wand = { len = 2.0, style = "wand" },
	Bow = { len = 4.4, style = "bow" },
	Crossbow = { len = 3, style = "crossbow" },
	Gun = { len = 2.0, style = "gun" },
	Tome = { len = 0.72, style = "tome" },
	Lantern = { len = 3.2, style = "lantern" },
	Claw = { len = 1.9, style = "claw", dual = true },
}
local STYLES = HeroMoves.STYLES

-- a run's weapon wins; in the Hub the selected hero's weapon is shown
local function familyOf(char: Model): string
	local f = char:GetAttribute("WeaponFamily") or char:GetAttribute("HeroFamily")
	return (type(f) == "string" and GRIPS[f]) and f or "Sword"
end
-- the exact weapon, when it is one of that family (it always is, once the
-- server has set both attributes)
local function weaponOf(char: Model, family: string): string?
	local id = char:GetAttribute("WeaponId")
	if type(id) == "string" and Weapons[id] and Weapons.familyOf(id) == family then return id end
	return nil
end

-- ===== gear ================================================================

-- where a hand holds things: +Y out of the thumb side of the fist, -Z on along
-- the forearm. A body without closed hands holds them in the palm.
local function fistOf(hand: BasePart): CFrame
	local a = hand:FindFirstChild("Grip")
	if a and a:IsA("Attachment") then return a.CFrame end
	return HeroBody.grip(hand) * CFrame.new(0, -0.3, 0) * CFrame.Angles(rad(-90), 0, 0)
end

local function buildWeapon(char: Model, hand: BasePart, family: string, weaponId: string?, name: string?): Model
	local model = Instance.new("Model")
	model.Name = name or "EquippedWeapon"
	local g = GRIPS[family] or GRIPS.Sword
	if g.style == "tome" then
		-- a book in a leather sling at the left hip, spine forward, cover out
		local hips = (HeroBody.part(char, "LowerTorso") or hand) :: BasePart
		local built = WeaponModels.build(weaponId, g.len, family)
		local body = built.PrimaryPart :: BasePart
		local s = body.Size
		local at = CFrame.new(-(hips.Size.X / 2 + 0.07), hips.Size.Y / 2 - s.Y * 0.5 - 0.16, -0.12)
			* CFrame.Angles(rad(6), 0, rad(-7)) * CFrame.Angles(0, rad(-90), 0)
		weld(hips, body, at)
		built.Parent = model
		local hide = Color3.fromRGB(82, 54, 36)
		for _, x in { -0.22, 0.22 } do
			local strap = makePart("Strap", Vector3.new(0.1, s.Y * 1.04 + 0.08, s.Z * 1.08 + 0.02), hide, Enum.Material.Leather)
			strap.Parent = model
			weld(body, strap, CFrame.new(x * s.X / 0.72, 0.03, 0))
			-- the loop up to the belt
			local loop = makePart("Loop", Vector3.new(0.1, 0.3, 0.07), hide, Enum.Material.Leather)
			loop.Parent = model
			weld(body, loop, CFrame.new(x * s.X / 0.72, s.Y / 2 + 0.15, 0.07))
		end
		model.Parent = char
		return model
	end

	local style = STYLES[g.style]
	local built = WeaponModels.build(weaponId, g.len * (family == "Claw" and BeastForm.on(char) and 1.45 or 1), family)
	local body = built.PrimaryPart :: BasePart
	local long = math.max(body.Size.Y, body.Size.Z)
	local held = (style.at or Vector3.zero) * long
	local grip = style.part and built:FindFirstChild(style.part)
	if grip and grip:IsA("BasePart") then held = body.CFrame:PointToObjectSpace(grip.Position) end
	-- a blade's edge faces the knuckles, and it leans a little out of the fist
	-- (a claw for the left hand is the right one turned over: its blades bend to the palm)
	local turned = style.flat and (family == "Claw" and name and CFrame.Angles(0, 0, math.pi) or CFrame.new()) or CFrame.Angles(rad(-(style.tilt or 0)), rad(90), 0)
	weld(hand, body, fistOf(hand) * turned * CFrame.new(-held))
	built.Parent = model

	model.Parent = char
	return model
end

-- ===== poses ===============================================================

type Pose = HeroMoves.Pose
local rotOf, sample, blend = HeroMoves.rot, HeroMoves.sample, HeroMoves.blend
local SWINGS, ARCS, ABILITY_ANIMS = HeroMoves.SWINGS, HeroMoves.ARCS, HeroMoves.ABILITIES
local ZERO: HeroMoves.Rot = { 0, 0, 0 }

local JOINTS = {
	rs = { "RightUpperArm", "RightShoulder" }, re = { "RightLowerArm", "RightElbow" }, rw = { "RightHand", "RightWrist" },
	ls = { "LeftUpperArm", "LeftShoulder" }, le = { "LeftLowerArm", "LeftElbow" }, lw = { "LeftHand", "LeftWrist" },
	waist = { "UpperTorso", "Waist" }, neck = { "Head", "Neck" }, root = { "LowerTorso", "Root" },
	rh = { "RightUpperLeg", "RightHip" }, lh = { "LeftUpperLeg", "LeftHip" },
	rk = { "RightLowerLeg", "RightKnee" }, lk = { "LeftLowerLeg", "LeftKnee" },
}

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

-- ===== slash arc ===========================================================
-- A thin glowing blade sweeps the swing's arc in front of the hero, and two
-- Trails between its pivot and tip paint a crescent that fades out.
-- A blade that has faded is kept for the next swing.
local REACH = 6.5
local ARC_SPARE = 6
local spareBlades: { any } = {}
local function makeBlade(): any
	local blade = Instance.new("Part")
	blade.Name = "SwingBlade"
	blade.Anchored = true; blade.CanCollide = false; blade.CanQuery = false; blade.CanTouch = false
	blade.Material = Enum.Material.Neon
	blade.Color = Color3.fromRGB(255, 240, 214)
	blade.Transparency = 1
	blade.Size = Vector3.new(0.2, 0.2, REACH)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0, REACH * 0.15)
	a0.Parent = blade
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, 0, -REACH / 2)
	a1.Parent = blade

	local glow = Instance.new("Trail")
	glow.Attachment0 = a0; glow.Attachment1 = a1
	glow.Lifetime = 0.28; glow.MinLength = 0
	glow.LightEmission = 1; glow.LightInfluence = 0; glow.FaceCamera = false
	glow.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
	glow.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0.05) })
	glow.Parent = blade
	local core = Instance.new("Trail")
	core.Attachment0 = a0; core.Attachment1 = a1
	glow.Texture, glow.TextureMode = FxKit.Tex.streak, Enum.TextureMode.Stretch -- torn air behind the edge
	core.Lifetime = 0.18; core.MinLength = 0
	core.LightEmission = 1; core.LightInfluence = 0; core.FaceCamera = false
	core.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.7, 0.45), NumberSequenceKeypoint.new(1, 1),
	})
	core.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 0.05) })
	core.Parent = blade
	return { part = blade, glow = glow, core = core }
end
local function putAway(kit: any)
	if #spareBlades < ARC_SPARE and kit.part.Parent then
		kit.glow:Clear()
		kit.core:Clear()
		kit.part.Parent = nil
		table.insert(spareBlades, kit)
	else
		kit.part:Destroy()
	end
end

local function spawnArc(root: BasePart, arc, duration: number, color: ColorSequence?, coreTint: Color3?)
	local kit = table.remove(spareBlades) or makeBlade()
	local blade, glow, core = kit.part, kit.glow, kit.core
	glow.Color = color or ColorSequence.new(Color3.fromRGB(240, 150, 70))
	core.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), coreTint or Color3.fromRGB(255, 206, 140))

	local PIVOT = CFrame.new(0, 1.1, -0.6)
	local TILT = CFrame.Angles(0, 0, rad(arc.tilt)) * CFrame.new(0, arc.rise or 0, 0)
	local function at(t: number): CFrame
		local theta = rad(arc.from + (arc.to - arc.from) * t)
		return PIVOT * TILT * CFrame.Angles(0, theta, 0) * CFrame.new(0, 0, -REACH / 2)
	end
	blade.CFrame = root.CFrame * at(0)
	blade.Parent = workspace
	glow.Enabled = true
	core.Enabled = true

	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		if not root.Parent then
			conn:Disconnect()
			glow.Enabled = false
			core.Enabled = false
			putAway(kit)
			return
		end
		local raw = (os.clock() - t0) / duration
		if raw >= 1 then
			blade.CFrame = root.CFrame * at(1)
			conn:Disconnect()
			glow.Enabled = false
			core.Enabled = false
			task.delay(0.35, putAway, kit)
			return
		end
		blade.CFrame = root.CFrame * at(1 - (1 - raw) * (1 - raw))
	end)
end

-- ===== per-character rig ===================================================

-- the second grip of the weapon in hand: `at` in the weapon's own frame, `main`
-- where the holding hand is on it, `weapon` from that hand to the weapon
type Second = { left: boolean, weapon: CFrame, at: Vector3, main: Vector3, axis: Vector3, pull: Vector3,
	string: { nock: Attachment, rest: Vector3 }?, arrow: { Motor6D }?, arrowAt: CFrame?,
	drawn: number?, shown: boolean?, -- how the string and arrow were last set
	arms: any }                      -- both arms' fixed offsets (see armsOf)

type Rig = {
	char: Model,
	family: string,
	root: BasePart?,
	joints: { [string]: any }?, -- the avatar's joints by key; nil = look them up again
	retryAt: number?,           -- some joints were missing: try again then
	slot: number,               -- spreads the heroes posed at a lower rate over the frames
	wait: number,               -- time since the last pose
	owner: Player?,             -- nil for a hero on show in a menu
	shade: boolean?,            -- a foe with a hero's body: nothing else moves its joints
	stride: number?,            -- how far through its step
	downed: RBXScriptConnection?, -- listens on the owner, who outlives the character
	goneAt: number?,            -- out of the world since then
	base: Pose?,                -- the last base pose, and what it was made from
	baseStyle: any,
	baseAim: number?,
	baseStance: number?,
	refreshing: boolean?,
	dressQueued: boolean?,
	equipQueued: boolean?,
	swingAt: number,
	swingKind: string?,
	swingTime: number,
	combo: number,
	lastSwing: number,
	stance: number,
	abilityKind: string?,
	abilityAt: number,
	abilityDist: number,
	arcDone: boolean,
	rollAt: number,
	freezeUntil: number,
	hurtAt: number,
	aimUntil: number,   -- a shooter keeps aiming until then
	aim: number,
	second: Second?,    -- the weapon's second grip, for the free hand
	hang: LanternSwing.Hang?, -- a lantern on its chain
}
local rigs: { [Model]: Rig } = {}
local stepRoll: (Rig, number) -> boolean

local JOINT_NAMES: { [string]: boolean } = {}
for _, spec in JOINTS do JOINT_NAMES[spec[2]] = true end

-- the avatar's joint for a pose key. Looked up once: setup() clears the list
-- whenever one of these joints comes or goes (the avatar can reload)
local function joint(rig: Rig, key: string): any
	local all = rig.joints
	if not all then
		local found: { [string]: any } = {}
		rig.retryAt = nil
		for k, spec in JOINTS do
			local p = rig.char:FindFirstChild(spec[1])
			local m = p and p:FindFirstChild(spec[2])
			if m and (m:IsA("Motor6D") or m:IsA("AnimationConstraint")) then
				found[k] = m
			else
				rig.retryAt = os.clock() + 0.5
			end
		end
		rig.joints = found
		all = found
	end
	return (all :: any)[key]
end

local function rootOf(rig: Rig): BasePart?
	local root = rig.root
	if not root or root.Parent ~= rig.char then
		root = rig.char:FindFirstChild("HumanoidRootPart") :: BasePart?
		rig.root = root
	end
	return root
end

-- ===== armor ===============================================================
-- The character's GearLook attribute ("Helm=Iron:Rare:SetId;Chest=...") is
-- set by the server from the hero's worn gear. The rarity (or set) colours the
-- shimmer of a Legendary or set piece.
local RARITY_TRIM = {
	Common = Color3.fromRGB(150, 140, 125), Uncommon = Color3.fromRGB(110, 200, 110),
	Rare = Color3.fromRGB(90, 160, 255), Epic = Color3.fromRGB(180, 100, 255), Legendary = Color3.fromRGB(255, 196, 70),
}
local SET_TRIM = {
	LanternWarden = Color3.fromRGB(246, 196, 98), Gravecloak = Color3.fromRGB(150, 140, 200),
	Emberforged = Color3.fromRGB(255, 120, 60), Duskwoven = Color3.fromRGB(170, 110, 255),
	Ossuary = Color3.fromRGB(226, 216, 190), Packrunner = Color3.fromRGB(150, 190, 120),
	Thunderborn = Color3.fromRGB(120, 200, 255), GuildRegalia = Color3.fromRGB(255, 214, 110),
	Frostbound = Color3.fromRGB(160, 230, 255), Bloodsworn = Color3.fromRGB(210, 50, 70),
	Starlit = Color3.fromRGB(200, 180, 255), Deepdelver = Color3.fromRGB(200, 150, 90),
}

local function parseLook(text: any): { [string]: { look: string, rarity: string, set: string? } }
	local out = {}
	if type(text) ~= "string" then return out end
	for slot, look, rarity, set in string.gmatch(text, "(%w+)=(%w+):(%w+):(%w*)") do
		out[slot] = { look = look, rarity = rarity, set = set ~= "" and set or nil }
	end
	return out
end

-- the hero's own modelled body, with the worn gear on top (see HeroBody)
local function dress(char: Model)
	local body = HeroBody.wear(char, char:GetAttribute("HeroOutfit") :: string?)
	BeastForm.apply(char, body)
	-- (nothing of what they wear shows on the beast)
	HeroBody.gear(char, BeastForm.on(char) and {} or parseLook(char:GetAttribute("GearLook")), function(w)
		return (w.set and SET_TRIM[w.set]) or RARITY_TRIM[w.rarity] or RARITY_TRIM.Common
	end)
end

-- ===== cosmetics: aura and trail ===========================================
-- Looks only, set by the server as CosmeticAura / CosmeticTrail attributes.
local function buildAura(char: Model)
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end
	for _, n in { "CosmeticAura", "CosmeticAuraLight" } do
		local old = root:FindFirstChild(n)
		if old then old:Destroy() end
	end
	local oldShell = char:FindFirstChild("CosmeticAuraShell")
	if oldShell then oldShell:Destroy() end
	local it = Cosmetics.ITEMS[char:GetAttribute("CosmeticAura") or ""]
	if not it or it.Free or not it.Rate then return end
	-- an invisible shell around the body: particles start on its surface, so
	-- they drift around the hero instead of hiding inside the torso
	local shell = Instance.new("Part")
	shell.Name = "CosmeticAuraShell"
	shell.Size = Vector3.new(3.6, 5.4, 3)
	shell.Transparency = 1
	shell.CanCollide = false; shell.CanQuery = false; shell.CanTouch = false
	shell.Massless = true
	shell.CastShadow = false
	shell.CFrame = root.CFrame * CFrame.new(0, -0.4, 0)
	local w = Instance.new("WeldConstraint"); w.Part0 = root; w.Part1 = shell; w.Parent = shell
	shell.Parent = char
	local pe = Instance.new("ParticleEmitter")
	pe.Shape = Enum.ParticleEmitterShape.Box
	pe.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	pe.Name = "CosmeticAura"
	pe.Texture = it.Texture or "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = Cosmetics.sequence(it)
	local smoky = it.Texture ~= nil and it.Texture:find("smoke") ~= nil
	pe.LightEmission = smoky and 0.2 or 1
	pe.Rate = (it.Rate or 6) * 2
	pe.Lifetime = NumberRange.new(1.4, 2.4)
	pe.Speed = NumberRange.new((it.Speed or 1) * 0.6, (it.Speed or 1) * 1.4)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Acceleration = Vector3.new(0, it.Rise or 1, 0)
	pe.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.25, smoky and 1.4 or 0.7), NumberSequenceKeypoint.new(1, 0),
	})
	pe.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(0.25, smoky and 0.45 or 0), NumberSequenceKeypoint.new(1, 1),
	})
	pe.LightInfluence = 0
	pe.Brightness = smoky and 1 or 2
	pe.Rotation = NumberRange.new(0, 360)
	pe.RotSpeed = NumberRange.new(-40, 40)
	pe.Parent = shell
	local light = Instance.new("PointLight")
	light.Name = "CosmeticAuraLight"
	light.Color = it.Colors[1]
	light.Brightness = smoky and 0.3 or 1
	light.Range = 10
	light.Parent = root
end

local function buildTrail(char: Model)
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end
	for _, n in { "CosmeticTrail", "CosmeticTrailA0", "CosmeticTrailA1" } do
		local old = root:FindFirstChild(n)
		if old then old:Destroy() end
	end
	local it = Cosmetics.ITEMS[char:GetAttribute("CosmeticTrail") or ""]
	if not it or it.Free then return end
	local a0 = Instance.new("Attachment"); a0.Name = "CosmeticTrailA0"; a0.Position = Vector3.new(0, 0.9, 0.3); a0.Parent = root
	local a1 = Instance.new("Attachment"); a1.Name = "CosmeticTrailA1"; a1.Position = Vector3.new(0, -2.2, 0.3); a1.Parent = root
	local tr = Instance.new("Trail")
	tr.Name = "CosmeticTrail"
	tr.Attachment0 = a0; tr.Attachment1 = a1
	tr.Color = Cosmetics.sequence(it)
	tr.Lifetime = 0.45
	tr.MinLength = 0.15
	tr.LightEmission = 0.7
	tr.LightInfluence = 0.2
	tr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) })
	tr.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0.2) })
	tr.Parent = root
end

-- Rare and better weapons glow in their rarity colour; Epic and up also shed sparks
local GLOW = {
	Rare = Color3.fromRGB(90, 160, 255), Epic = Color3.fromRGB(180, 100, 255),
	Legendary = Color3.fromRGB(255, 196, 70), Relic = Color3.fromRGB(255, 150, 60),
}
local function addGlow(model: Model, glow: string?)
	local color = glow and GLOW[glow]
	if not color then return end
	local best = WeaponAuraFX.mainPart(model)
	if not best then return end
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = glow == "Rare" and 6 or 9
	light.Brightness = glow == "Rare" and 0.6 or 1.1
	light.Parent = best
	if glow == "Rare" then return end
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	pe.LightEmission = 1
	pe.LightInfluence = 0
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.22), NumberSequenceKeypoint.new(1, 0) })
	pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	pe.Lifetime = NumberRange.new(0.5, 0.9)
	pe.Rate = glow == "Epic" and 5 or 10
	pe.Speed = NumberRange.new(0.3, 1)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Acceleration = Vector3.new(0, glow == "Relic" and 3 or 1, 0)
	pe.Shape = Enum.ParticleEmitterShape.Box
	pe.Parent = best
end

-- A shine worn on the weapon: its outline lit in one colour, a glint now and
-- then from the second rank on. Only on a kind that has the shine's rank.
local function addShine(model: Model, char: Model, family: string, low: boolean)
	local it = Cosmetics.ITEMS[char:GetAttribute("CosmeticShine") or ""]
	if not it or not it.Rank or Mastery.read(char:GetAttribute("WeaponMastery"), family) < it.Rank then return end
	local edge = Instance.new("Highlight")
	edge.Name = "Shine"
	edge.Adornee = model
	edge.DepthMode = Enum.HighlightDepthMode.Occluded
	edge.FillColor, edge.FillTransparency = it.Colors[1], it.Rank >= 3 and 0.9 or 0.94
	edge.OutlineColor, edge.OutlineTransparency = it.Colors[1], it.Rank >= 2 and 0.05 or 0.35
	edge.Parent = model
	local at = WeaponAuraFX.mainPart(model)
	if low or not at or not it.Rate then return end
	local pe = Instance.new("ParticleEmitter")
	pe.Name = "ShineGlint"
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = Cosmetics.sequence(it)
	pe.LightEmission, pe.LightInfluence, pe.Brightness = 1, 0, 2
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.3, 0.34), NumberSequenceKeypoint.new(1, 0) })
	pe.Lifetime, pe.Rate, pe.Speed = NumberRange.new(0.35, 0.6), it.Rate, NumberRange.new(0, 0.2)
	pe.Rotation, pe.LockedToPart = NumberRange.new(0, 90), true
	pe.Shape, pe.ShapeStyle = Enum.ParticleEmitterShape.Box, Enum.ParticleEmitterShapeStyle.Surface
	pe.Parent = at
end

-- Where the free hand goes on the weapon. A bow gets a string that can be drawn
-- and an arrow to put on it.
local function secondGrip(model: Model, hand: BasePart, g: Grip, left: boolean): Second?
	local off = STYLES[g.style].off
	local built = model:FindFirstChild("Weapon")
	local body = built and (built :: Model).PrimaryPart
	local w = body and body:FindFirstChildOfClass("Motor6D")
	if not off or not body or not w then return nil end
	local long = math.max(body.Size.Y, body.Size.Z)
	local toWeapon = (w :: Motor6D).C0 * (w :: Motor6D).C1:Inverse()
	local out: Second = { left = not left, weapon = toWeapon, at = off.at * long, axis = off.axis, pull = (off.pull or Vector3.zero) * long,
		main = (toWeapon:Inverse() * fistOf(hand)).Position }
	local cord = g.style == "bow" and (built :: Model):FindFirstChild("String")
	if cord and cord:IsA("BasePart") then
		-- the string's two ends, along its longest side
		local size = cord.Size
		local along = size.X >= size.Y and size.X >= size.Z and Vector3.new(size.X / 2, 0, 0)
			or (size.Y >= size.Z and Vector3.new(0, size.Y / 2, 0) or Vector3.new(0, 0, size.Z / 2))
		local function point(at: Vector3): Attachment
			local a = Instance.new("Attachment")
			a.Position = at
			a.Parent = body
			return a
		end
		local top, bottom = body.CFrame:PointToObjectSpace(cord.CFrame * along), body.CFrame:PointToObjectSpace(cord.CFrame * -along)
		out.at = Vector3.new(0, out.main.Y, (top.Z + bottom.Z) / 2)
		local nock = point(out.at)
		for _, at in { top, bottom } do
			local b = Instance.new("Beam")
			b.Attachment0, b.Attachment1 = point(at), nock
			b.Width0, b.Width1, b.FaceCamera, b.Segments = 0.045, 0.045, true, 1
			b.Color = ColorSequence.new(cord.Color)
			b.LightEmission, b.LightInfluence = cord.Material == Enum.Material.Neon and 1 or 0, cord.Material == Enum.Material.Neon and 0 or 1
			b.Transparency = NumberSequence.new(0)
			b.Parent = body
		end
		cord.Transparency = 1
		out.string = { nock = nock, rest = out.at }
		out.arrow = {}
		local reach = out.at.Z + 0.95 -- nock to head
		for _, p in {
			{ Vector3.new(0.06, 0.06, reach), Color3.fromRGB(150, 116, 80), Enum.Material.Wood, 0 },
			{ Vector3.new(0.13, 0.05, 0.26), Color3.fromRGB(200, 204, 214), Enum.Material.Metal, -reach / 2 - 0.08 },
			{ Vector3.new(0.03, 0.22, 0.34), Color3.fromRGB(196, 70, 60), Enum.Material.Fabric, reach / 2 - 0.24 },
		} do
			local part = makePart("Arrow", p[1] :: Vector3, p[2] :: Color3, p[3] :: Enum.Material)
			part.Transparency = 1
			part.Parent = model
			local m = weld(body, part, CFrame.new())
			m:SetAttribute("Ahead", (p[4] :: number) - reach / 2)
			table.insert(out.arrow :: any, m)
		end
	end
	return out
end

local function equip(rig: Rig)
	local char = rig.char
	for _, name in { "EquippedWeapon", "EquippedOffhand", "EquippedShield" } do
		local old = char:FindFirstChild(name)
		if old then old:Destroy() end
	end
	local hand = (HeroBody.part(char, "RightHand") or char:FindFirstChild("Right Arm")) :: BasePart?
	local offHand = (HeroBody.part(char, "LeftHand") or char:FindFirstChild("Left Arm")) :: BasePart?
	if not hand then return end
	rig.family = familyOf(char)
	local id = weaponOf(char, rig.family)
	local g = GRIPS[rig.family] or GRIPS.Sword
	-- a weapon with an aura shows that, any other Rare or better one its glow
	local aura = id and Weapons.auraOf(id) or nil
	local glow = char:GetAttribute("WeaponGlow")
	local low = PerfController.low()
	local function finish(model: Model)
		if aura then WeaponAuraFX.onWeapon(model, aura, low) FxKit.repaint(model) else addGlow(model, glow) end
		addShine(model, char, rig.family, low)
	end
	local style = STYLES[g.style]
	local left = style.hand == "Left"
	if left and offHand then hand, offHand = offHand, hand end
	for _, side in { "Right", "Left" } do HeroBody.closeHand(char, side, not style.open) end
	rig.second, rig.hang = nil, nil
	local ok, main = pcall(buildWeapon, char, hand, rig.family, id)
	if ok and main then
		pcall(finish, main)
		local ok3, second = pcall(secondGrip, main, hand, g, left)
		if ok3 then rig.second = second else warn("[Equipment] " .. tostring(second)) end
		if g.style == "lantern" then rig.hang = LanternSwing.find(main, low) end
	else
		warn("[Equipment] " .. tostring(main))
	end
	if g.dual and offHand then
		local ok2, off = pcall(buildWeapon, char, offHand, rig.family, id, "EquippedOffhand")
		if ok2 and off then pcall(finish, off) end
	end
	-- the ring on the ground is for a hero in a run, on their feet
	local plr = Players:GetPlayerFromCharacter(char)
	WeaponAuraFX.clearBody(char)
	if aura and plr and char:GetAttribute("WeaponFamily") and not plr:GetAttribute("Downed") then
		pcall(WeaponAuraFX.onBody, char, aura, low)
		FxKit.repaint(char:FindFirstChild("WeaponAuraBody"))
	end
end

-- a swap changes several attributes at once: rebuild once, after the last
local function refresh(rig: Rig)
	if rig.refreshing then return end
	rig.refreshing = true
	task.defer(function()
		rig.refreshing = false
		if rig.dressQueued then
			rig.dressQueued = false
			local before = HeroBody.of(rig.char)
			pcall(dress, rig.char)
			if HeroBody.of(rig.char) ~= before then rig.equipQueued = true end -- a new body has new hands
		end
		if rig.equipQueued then
			rig.equipQueued = false
			if rig.char.Parent then equip(rig) end
		end
	end)
end
local function queueEquip(rig: Rig)
	rig.equipQueued = true
	refresh(rig)
end
local function queueDress(rig: Rig)
	rig.dressQueued = true
	refresh(rig)
end

-- a spark of the spell in the raised palm
local function palmGlow(char: Model, time: number)
	local hand = HeroBody.part(char, "RightHand")
	if not hand then return end
	local id = weaponOf(char, "Tome")
	local aura = id and Weapons.auraOf(id) or nil
	local color = aura and aura.Color or Color3.fromRGB(190, 150, 255)
	local orb = makePart("PalmGlow", Vector3.new(0.2, 0.2, 0.2), color, Enum.Material.Neon)
	orb.Shape = Enum.PartType.Ball
	orb.CastShadow = false
	orb.Transparency = 0.25
	weld(hand, orb, HeroBody.grip(hand) * CFrame.new(0, -0.4, 0))
	if not PerfController.low() then
		local light = Instance.new("PointLight")
		light.Color, light.Range, light.Brightness, light.Parent = color, 9, 2, orb
	end
	orb.Parent = char
	local TweenService = game:GetService("TweenService")
	TweenService:Create(orb, TweenInfo.new(time * 0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = Vector3.new(0.5, 0.5, 0.5) }):Play()
	task.delay(time * 0.55, function()
		if orb.Parent then TweenService:Create(orb, TweenInfo.new(0.16), { Size = Vector3.new(0.1, 0.1, 0.1), Transparency = 1 }):Play() end
	end)
	game:GetService("Debris"):AddItem(orb, time * 0.55 + 0.2)
end

-- a fight cuts a wave or a bow short; a real skill keeps the body
local function dropEmote(rig: Rig)
	if rig.abilityKind and rig.abilityKind:sub(1, 5) == "Emote" then rig.abilityKind = nil end
end

local function playSwing(rig: Rig)
	local now = os.clock()
	dropEmote(rig)
	local g = GRIPS[rig.family] or GRIPS.Sword
	local style = STYLES[g.style]
	local order = style.combo
	local interval = (rig.char:GetAttribute("AttackInterval") :: number?) or 0.45
	-- the combo carries on while attacks keep coming, and starts over after a pause
	if now - rig.lastSwing > interval + 0.6 then rig.combo = 0 end
	rig.combo = rig.combo % #order + 1
	rig.lastSwing = now
	rig.swingKind = order[rig.combo]
	rig.swingAt = now
	rig.swingTime = math.clamp(interval * 0.9, 0.24, 0.6)
	rig.arcDone = false
	if style.aim then rig.aimUntil = now + interval + 0.55 end
	if g.style == "tome" then palmGlow(rig.char, rig.swingTime) end
end

-- ===== dodge roll: a forward somersault around the hips =====
local ROLL_TIME = 0.36
local ROLL_TUCK: { [string]: HeroMoves.Rot } = {
	rh = { 85, 0, 0 }, lh = { 85, 0, 0 }, rk = { -115, 0, 0 }, lk = { -115, 0, 0 },
	rs = { 70, -20, 0 }, ls = { 70, 20, 0 }, re = { 95, 0, 0 }, le = { 95, 0, 0 },
	neck = { -30, 0, 0 },
}

-- returns true while the roll owns the pose
stepRoll = function(rig: Rig, now: number): boolean
	local a = (now - rig.rollAt) / ROLL_TIME
	if a < 0 or a >= 1 then return false end
	local e = smooth(a)
	-- tuck in over the first fifth, open out over the last fifth
	local w = math.min(1, a / 0.2, (1 - a) / 0.2)
	for key, r in ROLL_TUCK do
		local j = joint(rig, key)
		if j then j.Transform = j.Transform:Lerp(rotOf(r), w) end
	end
	local root = joint(rig, "root")
	if root then
		root.Transform = CFrame.new(0, -1.3 * math.sin(math.pi * a), 0) * CFrame.Angles(-2 * math.pi * e, 0, 0) * root.Transform
	end
	return true
end

-- The fixed offsets along both arms of the hero's body, as reachSecond needs
-- them. A body's joints stay for its life, so they are read once per body.
local function armsOf(char: Model, sec: Second): any
	local body = HeroBody.of(char)
	if body and sec.arms and sec.arms.body == body then return sec.arms end
	local model = body or char
	-- one arm: its joints as offsets, with the pose in between
	local function arm(side: string): (any, any, any, BasePart?)
		local a, b, c = model:FindFirstChild(side .. "UpperArm"), model:FindFirstChild(side .. "LowerArm"), model:FindFirstChild(side .. "Hand")
		return a and a:FindFirstChild(side .. "Shoulder"), b and b:FindFirstChild(side .. "Elbow"), c and c:FindFirstChild(side .. "Wrist"), c :: BasePart?
	end
	local free, busy = sec.left and "Left" or "Right", sec.left and "Right" or "Left"
	local s0, e0, w0 = arm(busy)
	local s1, e1, w1, hand = arm(free)
	local grip = hand and hand:FindFirstChild("Grip")
	if not (s0 and e0 and w0 and s1 and e1 and w1 and grip) then return nil end
	local upper, lower, fist = s1.C1:Inverse() * e1.C0, e1.C1:Inverse() * w1.C0, w1.C1:Inverse() * (grip :: Attachment).CFrame
	local out = {
		body = body,
		-- the busy arm, shoulder to weapon
		shoulder = s0.C0, elbow = s0.C1:Inverse() * e0.C0, wrist = e0.C1:Inverse() * w0.C0, weapon = w0.C1:Inverse() * sec.weapon,
		-- the free arm, shoulder to fist
		from = s1.C0, upper = upper, lower = lower, fist = fist,
		far = (upper.Position.Magnitude + lower.Position.Magnitude) * 0.98 + fist.Position.Magnitude * 0.6,
	}
	if body then sec.arms = out end
	return out
end

-- The free arm, worked out from where the weapon's second grip has ended up.
local function reachSecond(rig: Rig, pose: Pose, w: number)
	local sec = rig.second
	if not sec then return end
	local draw = (pose.draw or 0) * w
	local shown = (pose.arrow or 0) * w > 0.5
	-- the string and arrow only when they move: held still, they are as they were
	if sec.string and (sec.drawn ~= draw or sec.shown ~= shown) then
		sec.drawn, sec.shown = draw, shown;
		(sec.string :: any).nock.Position = (sec.string :: any).rest + sec.pull * draw
		for _, m in sec.arrow :: any do
			local part = m.Part1
			if part then
				part.Transparency = shown and 0 or 1
				m.C0 = CFrame.new(sec.at + sec.pull * draw + Vector3.new(0, 0, m:GetAttribute("Ahead")))
			end
		end
	end
	local hold = (pose.grip or 0) * w
	if hold < 0.01 then return end
	local arms = armsOf(rig.char, sec)
	if not arms then return end
	local js, je, jw = joint(rig, sec.left and "rs" or "ls"), joint(rig, sec.left and "re" or "le"), joint(rig, sec.left and "rw" or "lw")
	local ks, ke, kw = joint(rig, sec.left and "ls" or "rs"), joint(rig, sec.left and "le" or "re"), joint(rig, sec.left and "lw" or "rw")
	if not (js and je and jw and ks and ke and kw) then return end
	local weapon = arms.shoulder * js.Transform * arms.elbow * je.Transform * arms.wrist * jw.Transform * arms.weapon
	-- slide along the haft toward the other hand when it is out of reach
	local at = sec.at + sec.pull * draw
	local target = weapon * at
	if not sec.string then
		for i = 1, 6 do
			if (target - arms.from.Position).Magnitude <= arms.far then break end
			target = weapon * at:Lerp(sec.main, i / 8)
		end
	end
	local ts, te, tw = HeroMoves.reach(arms.from, arms.upper, arms.lower, arms.fist, target, weapon:VectorToWorldSpace(sec.axis), ks.Transform.Rotation)
	ks.Transform = ks.Transform:Lerp(ts, hold)
	ke.Transform = ke.Transform:Lerp(te, hold)
	kw.Transform = kw.Transform:Lerp(tw, hold)
end

-- ease toward a target, and arrive
local function ease(v: number, to: number, k: number): number
	v += (to - v) * math.min(1, k)
	return math.abs(to - v) < 0.002 and to or v
end

-- the base pose: how this kind of weapon is carried, held ready, or aimed. Made
-- anew only while the stance or the aim is changing. Not to be written to.
local function basePose(rig: Rig, style: HeroMoves.Style): Pose
	local old = rig.base
	if old and rig.baseStyle == style and rig.baseAim == rig.aim and rig.baseStance == rig.stance then return old end
	local ready = style.aim and blend(style.stance, style.aim :: Pose, rig.aim) or style.stance
	local base = style.carry and blend(style.carry :: Pose, ready, rig.stance) or blend(ready, ready, 0)
	rig.base, rig.baseStyle, rig.baseAim, rig.baseStance = base, style, rig.aim, rig.stance
	return base
end

local function stepRig(rig: Rig, dt: number, now: number, inWorld: boolean)
	local char = rig.char
	local g = GRIPS[rig.family] or GRIPS.Sword
	local style = BeastForm.on(char) and STYLES.beast or STYLES[g.style]
	if rig.retryAt and now >= rig.retryAt then rig.joints = nil end

	-- armed stance fades in while in a run (Hub heroes walk relaxed)
	local armed = char:GetAttribute("WeaponFamily") ~= nil
	rig.stance = ease(rig.stance, armed and 1 or 0, dt * 6)
	local aiming = style.aim ~= nil and now < rig.aimUntil
	rig.aim = ease(rig.aim, aiming and 1 or 0, dt * (aiming and 24 or 7))
	local base = basePose(rig, style)

	local pose: Pose = base
	local full = 0    -- how much a move owns the arms
	local spin, carry = 0, CFrame.new()
	if rig.abilityKind then
		-- a class ability owns the whole body while it plays
		local anim = ABILITY_ANIMS[rig.abilityKind]
		local a = anim and (now - rig.abilityAt) / anim.time or 1
		if a >= 1 or a < 0 then
			rig.abilityKind = nil
		elseif anim then
			pose = sample(anim.keys, a, base)
			full = 1
			if style.flat then pose.rw, pose.lw = ZERO, ZERO end -- a barrel follows the forearm
			if anim.spin then
				local s = math.clamp((a - anim.spin.from) / (anim.spin.to - anim.spin.from), 0, 1)
				spin = 2 * math.pi * anim.spin.turns * smooth(s)
			end
			-- the leap: from the take-off spot behind (+Z) up and over to here
			if anim.leap and rig.abilityDist > 0 then
				local s = math.clamp(a / anim.leap.land, 0, 1)
				carry = CFrame.new(0, anim.leap.lift * math.sin(math.pi * s), rig.abilityDist * (1 - smooth(s)))
			end
		end
	elseif rig.swingKind then
		local a = (math.max(now, rig.freezeUntil) - rig.swingAt) / rig.swingTime
		if a >= 1 then
			rig.swingKind = nil
		else
			pose = sample(SWINGS[rig.swingKind], math.max(a, 0), base)
			full = 1
			local arc = ARCS[rig.swingKind]
			if arc and not rig.arcDone and a >= arc.at then
				rig.arcDone = true
				local root = rootOf(rig)
				if root then
					-- the hero's slash colour (a cosmetic)
					local look = Cosmetics.ITEMS[char:GetAttribute("CosmeticSlash") or ""]
					local seq = look and Cosmetics.sequence(look) or nil
					local tint = look and look.Colors[1]:Lerp(Color3.new(1, 1, 1), 0.45) or nil
					local time = math.max(0.1, rig.swingTime * arc.span)
					-- claws leave a line for each blade
					for i = 1, (arc :: any).lines and not PerfController.low() and (arc :: any).lines or 1 do
						local a = table.clone(arc) :: any
						a.rise = (arc :: any).lines and (i - 2) * 0.5 or 0
						task.spawn(spawnArc, root, a, time, seq, tint)
					end
				end
			end
		end
	end

	if not rig.abilityKind and stepRoll(rig, now) then
		if rig.hang then LanternSwing.step(rig.hang, true, dt) end
		return
	end
	if pose == base then pose = table.clone(base) end -- written to below

	-- life on top of the pose: breathing in the stance, a lean into a run, and a
	-- recoil when hit
	local function add(key: string, dx: number, dy: number?, dz: number?)
		local r = pose[key] or ZERO
		pose[key] = { r[1] + dx, r[2] + (dy or 0), r[3] + (dz or 0) }
	end
	local root = rootOf(rig)
	local v = root and root.AssemblyLinearVelocity or Vector3.zero
	local speed = Vector3.new(v.X, 0, v.Z).Magnitude
	local idle = rig.stance * (1 - full)
	if idle > 0.01 then
		local b = math.sin(now * 2.2) * idle
		add("rs", 2 * b); add("ls", 2 * b); add("neck", -1.2 * b); add("waist", 0.8 * b)
	end
	if full < 1 or rig.swingKind then
		local lean = math.clamp(speed / 26, 0, 1) * 7 * rig.stance
		if lean > 0.2 then add("waist", lean); add("neck", -lean * 0.5) end
		local h = 1 - (now - rig.hurtAt) / 0.28
		if h > 0 then
			local k = math.sin(h * math.pi * 0.5)
			add("waist", -13 * k, 0, 4 * k); add("neck", -10 * k)
			add("rs", -10 * k); add("ls", -8 * k)
		end
	end
	-- half of a wrist's turn is the forearm's
	for _, side in { "r", "l" } do
		local wrist, fore = pose[side .. "w"], pose[side .. "e"]
		if wrist[2] ~= 0 then
			pose[side .. "e"] = { fore[1], fore[2], fore[3] + wrist[2] / 2 }
			pose[side .. "w"] = { wrist[1], wrist[2] / 2, wrist[3] }
		end
	end

	-- a hero on show in a menu has no animation writing its joints: start from
	-- rest, or what is added below piles up and the body sinks out of sight
	if not inWorld or rig.shade then
		for _, keys in { HeroMoves.TORSO, HeroMoves.LEGS, { "root" } } do
			for _, key in keys do
				local j = joint(rig, key)
				if j then j.Transform = CFrame.new() end
			end
		end
	end

	-- a shade has no walk of its own either
	if rig.shade then
		local m = math.clamp(speed / 10, 0, 1)
		local stride = (rig.stride or 0) + dt * (4 + speed * 0.42)
		rig.stride = stride
		local s = math.sin(stride) * m
		for key, r in { rh = { 34 * s, 0, 0 }, lh = { -34 * s, 0, 0 },
			rk = { -46 * math.max(0, -math.cos(stride)) * m, 0, 0 }, lk = { -46 * math.max(0, math.cos(stride)) * m, 0, 0 } } do
			local j = joint(rig, key)
			if j then j.Transform = rotOf(r) end
		end
	end

	local bodyW = math.max(rig.stance, full)
	local holds = style.hand == "Left" and "l" or "r"
	for _, key in HeroMoves.ARMS do
		local j = joint(rig, key)
		-- in the castle only the arm with a big weapon in it is posed
		local w = math.max(rig.stance * 0.92, full, style.carry and key:sub(1, 1) == holds and 0.92 or 0)
		if j and w > 0.01 then j.Transform = j.Transform:Lerp(rotOf(pose[key]), w) end
	end
	if bodyW > 0.01 then
		for _, key in HeroMoves.TORSO do
			local j = joint(rig, key)
			-- a pose leans the body forward with a plus, as it lifts an arm; the
			-- joints of the back and neck turn the other way
			local r = pose[key]
			if j then j.Transform = CFrame.new():Lerp(rotOf({ -r[1], r[2], r[3] }), bodyW) * j.Transform end
		end
		-- the step in a blow: on the spot only, a running hero's legs keep running
		local still = math.clamp(1 - speed / 7, 0, 1) * bodyW
		if rig.abilityKind and ABILITY_ANIMS[rig.abilityKind].leap then still = bodyW end
		if still > 0.01 then
			for _, key in HeroMoves.LEGS do
				local j = joint(rig, key)
				if j then j.Transform = CFrame.new():Lerp(rotOf(pose[key]), still) * j.Transform end
			end
		end
		local lower = joint(rig, "root")
		if lower then
			lower.Transform = carry * CFrame.new(0, -pose.dip * still, 0) * CFrame.Angles(0, spin + rad(pose.turn) * bodyW, 0) * lower.Transform
		end
	end
	reachSecond(rig, pose, bodyW)
	if rig.hang then LanternSwing.step(rig.hang, rig.swingKind ~= nil or spin ~= 0, dt) end
end

local function setup(char: Model, shade: boolean?)
	if rigs[char] then return end
	local t0 = os.clock()
	local owner = Players:GetPlayerFromCharacter(char)
	-- a hero far off (in a run, in a lair) is a body without parts here until they
	-- come near: wait for as long as it is theirs
	while not (char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")) or not char:FindFirstChild("HumanoidRootPart") do
		local waited = os.clock() - t0
		if owner then
			if owner.Character ~= char or not owner.Parent then return end
		elseif waited > 6 or not char.Parent then
			return
		end
		task.wait(waited > 6 and 0.4 or 0.1)
	end
	if rigs[char] then return end -- set up while this one waited
	local rig: Rig = {
		char = char, family = "Sword", swingAt = -math.huge, swingKind = nil, swingTime = 0.4,
		combo = 0, lastSwing = -math.huge, stance = 0, arcDone = true, abilityKind = nil, abilityAt = -math.huge, abilityDist = 0,
		rollAt = -math.huge, freezeUntil = -math.huge, hurtAt = -math.huge, aimUntil = -math.huge, aim = 0,
		slot = math.random(0, 3), wait = 0, shade = shade,
	}
	rigs[char] = rig
	local function jointChanged(d: Instance)
		if JOINT_NAMES[d.Name] then rig.joints = nil end
	end
	char.DescendantAdded:Connect(jointChanged)
	char.DescendantRemoving:Connect(jointChanged)
	-- a flinch whenever the hero is hurt
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		local lastHealth = hum.Health
		hum.HealthChanged:Connect(function(h)
			if h < lastHealth - 0.5 and h > 0 then rig.hurtAt = os.clock() end
			lastHealth = h
		end)
	end
	pcall(dress, char)
	equip(rig)
	for _, name in { "WeaponId", "WeaponFamily", "HeroFamily", "WeaponGlow", "CosmeticShine", "WeaponMastery" } do
		char:GetAttributeChangedSignal(name):Connect(function() queueEquip(rig) end)
	end
	local plr = Players:GetPlayerFromCharacter(char)
	rig.owner = plr
	if plr then
		local conn = plr:GetAttributeChangedSignal("Downed"):Connect(function() queueEquip(rig) end)
		rig.downed = conn
		char.Destroying:Connect(function() conn:Disconnect() end)
	end
	for _, name in { "GearLook", "HeroOutfit", "HeroLook", "Beast" } do
		char:GetAttributeChangedSignal(name):Connect(function() queueDress(rig) end)
	end
	pcall(buildAura, char)
	pcall(buildTrail, char)
	char:GetAttributeChangedSignal("CosmeticAura"):Connect(function() pcall(buildAura, char) end)
	char:GetAttributeChangedSignal("CosmeticTrail"):Connect(function() pcall(buildTrail, char) end)
	-- A hero who goes far away loses their parts on this client, and what was
	-- welded on here stays behind. Take it off, and dress them again when the
	-- parts are back.
	if owner then
		local function whole(): boolean
			for _, name in { "HumanoidRootPart", "Head", "UpperTorso", "LowerTorso", "RightHand", "LeftHand" } do
				if not char:FindFirstChild(name) then return false end
			end
			return true
		end
		local bare = false
		char.ChildRemoved:Connect(function(d)
			if d.Name ~= "HumanoidRootPart" or bare or not char.Parent or owner.Character ~= char then return end
			bare = true
			for _, name in { "HeroBody", "EquippedArmor", "EquippedWeapon", "EquippedOffhand", "EquippedShield", "CosmeticAuraShell", "BeastForm", "WeaponAuraBody" } do
				local old = char:FindFirstChild(name)
				if old then old:Destroy() end
			end
			HeroBody.forget(char)
			rig.joints, rig.second, rig.hang = nil, nil, nil
		end)
		char.ChildAdded:Connect(function(d)
			if not bare or not d:IsA("BasePart") or not whole() then return end
			bare = false
			rig.joints = nil
			rig.equipQueued = true
			queueDress(rig)
			pcall(buildAura, char)
			pcall(buildTrail, char)
		end)
	end
	-- (not AncestryChanged: the character can be briefly un-parented on teleport)
	char.Destroying:Connect(function() rigs[char] = nil end)
end

local function watchPlayer(plr: Player)
	if plr.Character then task.spawn(setup, plr.Character) end
	plr.CharacterAdded:Connect(function(char) task.spawn(setup, char) end)
end

-- a soft warm light around the player, as strong as the biome is unexplored
-- (LightingController sets Lighting's CarryLight attribute, 0..1)
local Lighting = game:GetService("Lighting")
local function updateCarryLight()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local light = root:FindFirstChild("CarryLight") :: PointLight?
	if not light then
		local l = Instance.new("PointLight")
		l.Name = "CarryLight"
		l.Color = Color3.fromRGB(255, 196, 140)
		l.Shadows = false
		l.Parent = root
		light = l
	end
	local w = (Lighting:GetAttribute("CarryLight") :: number?) or 0
	light.Enabled = w > 0.05
	light.Brightness = 0.6 + 0.9 * w
	light.Range = 16 + 10 * w
	-- a dim floor (Shared/Stairs) says itself how far the hero's light reaches
	local reach = Lighting:GetAttribute("CarryReach") :: number?
	if reach then
		light.Enabled = true
		light.Range = reach
		light.Brightness = (Lighting:GetAttribute("CarryBright") :: number?) or 1
	end
end

-- ===== textures ahead of time ==============================================
-- A hero body carries about 45 textures, and there are 20 of them. One that is
-- worn or shown loads by itself, so only the bodies likely to be shown next are
-- fetched ahead: the others would just fill a phone's memory.

local function fetch(what: { Instance })
	pcall(function() game:GetService("ContentProvider"):PreloadAsync(what) end)
end

local fetched: { [string]: boolean } = {}
local function fetchHero(body: Instance)
	if fetched[body.Name] then return end
	fetched[body.Name] = true
	fetch({ body })
end

local function heroFolder(): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	return assets and assets:FindFirstChild("Heroes")
end
local function isFemale(char: Model): boolean
	local look = char:GetAttribute("HeroLook")
	return type(look) == "string" and look:sub(1, 1) == "F"
end
-- the body this character wears
local function fetchWorn(char: Model)
	local heroes = heroFolder()
	local class = char:GetAttribute("HeroOutfit")
	if not heroes or type(class) ~= "string" then return end
	local body = heroes:FindFirstChild(class .. (isFemale(char) and "_F" or "")) or heroes:FindFirstChild(class)
	if body then fetchHero(body) end
end

-- A menu is showing a hero: the player may look through the others next, so
-- they come in behind it one by one, for as long as the menu is up.
local shownHero: Model? = nil
local browsing = false
local function browse(char: Model)
	shownHero = char
	if browsing or PerfController.low() then return end
	browsing = true
	task.spawn(function()
		fetchWorn(char)
		local heroes = heroFolder()
		for _, body in heroes and heroes:GetChildren() or {} do
			local now = shownHero
			if not now or not now.Parent then break end
			local female = body.Name:sub(-2) == "_F"
			if female == isFemale(now) then fetchHero(body) end
		end
		browsing = false
	end)
end

-- ===== who is posed this step ==============================================
local FAR_POSE = 240  -- same distances as the foes' (EnemyAnimator)
local HALF_RATE = 90
local HERO_REACH = 12 -- a hero with the longest weapon and its slash
local frame = 0

-- Another player's hero is posed every step while in view. Out of sight or far
-- off, every fourth step is plenty; a weak device halves the middle distance.
local function due(rig: Rig, view: HeroBody.View?, low: boolean): boolean
	local root = rootOf(rig)
	if not view or not root then return true end
	local at = root.Position
	local d = (at - view.cf.Position).Magnitude
	if d > FAR_POSE or not HeroBody.sees(view, at, HERO_REACH) then return (frame + rig.slot) % 4 == 0 end
	return not (low and d > HALF_RATE) or (frame + rig.slot) % 2 == 0
end

local function step(dt: number)
	local now = os.clock()
	local view = HeroBody.view()
	local low = PerfController.low()
	local mine = player.Character
	frame += 1
	for char, rig in rigs do
		if not char.Parent then
			-- a player's old character does not always say when it goes. (A menu
			-- takes its hero off the stage for a while: that one is left alone.)
			local gone = rig.goneAt or now
			rig.goneAt = gone
			if rig.owner and now - gone > 30 and (rig.owner.Character ~= char or not rig.owner.Parent) then
				rigs[char] = nil
				if rig.downed then rig.downed:Disconnect() end
				HeroBody.forget(char)
			end
			continue
		end
		rig.goneAt = nil
		rig.wait += dt
		local inWorld = char:IsDescendantOf(workspace)
		-- (without a body the avatar itself shows, and its animation is written
		-- anew each step: leaving one out would make it flicker)
		if inWorld and char ~= mine and (rig.shade or HeroBody.follows(char)) and not due(rig, view, low) then continue end
		local since = rig.wait
		rig.wait = 0
		stepRig(rig, since, now, inWorld)
		HeroBody.follow(char)
	end
end

function EquipmentController:Init(c)
	ctx = c
	-- fetch the generated gear and pickup textures up front, so a weapon is not
	-- drawn untextured the first time it is equipped. The hero this player wears
	-- comes before all of it
	task.spawn(function()
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		if not assets then return end
		local me = Players.LocalPlayer
		local t0 = os.clock()
		while os.clock() - t0 < 10 and not (me.Character and me.Character:GetAttribute("HeroOutfit")) do task.wait(0.1) end
		if me.Character then fetchWorn(me.Character) end
		local list = {}
		for _, name in { "Gear", "Armor", "Pickups" } do
			local folder = assets:FindFirstChild(name)
			if folder then table.insert(list, folder) end
		end
		fetch(list)
	end)

	for _, plr in Players:GetPlayers() do watchPlayer(plr) end
	Players.PlayerAdded:Connect(watchPlayer)

	RunService.PreSimulation:Connect(step)

	-- the local hero swings at once (prediction); others when the server says so
	if ctx then
		ctx.triggerSwing = function()
			local rig = player.Character and rigs[player.Character]
			if rig then playSwing(rig) end
		end
		ctx.playSwingFor = function(char: Model)
			local rig = rigs[char]
			if rig then playSwing(rig) end
		end
		-- a class ability's body move, on any hero
		ctx.playAbilityFor = function(char: Model, kind: string, dist: number?)
			local rig = rigs[char]
			if rig and ABILITY_ANIMS[kind] then
				rig.abilityKind = kind
				rig.abilityAt = os.clock()
				rig.abilityDist = dist or 0
				rig.swingKind = nil
			end
		end
		ctx.spawnArc = spawnArc
		-- dress a display model (menus): weapon, armour and pose from its attributes
		ctx.dressDummy = function(model: Model)
			task.spawn(setup, model)
			browse(model)
		end
		-- a shade's body (ShadeBody) gets its weapon and moves like a hero
		ctx.dressShade = function(body: Model)
			setup(body, true)
		end
		ctx.playRollFor = function(char: Model)
			local rig = rigs[char]
			if rig then
				rig.rollAt = os.clock()
				rig.swingKind = nil
				dropEmote(rig)
			end
		end
		-- hitstop: hold the local hero's swing still for a beat when it connects
		ctx.hitstop = function(dur: number)
			local rig = player.Character and rigs[player.Character]
			if not rig or not rig.swingKind then return end
			local now = os.clock()
			if now < rig.freezeUntil then return end
			rig.freezeUntil = now + dur
			rig.swingAt += dur
		end
	end

	player.CharacterAdded:Connect(function(char)
		char:WaitForChild("HumanoidRootPart", 10)
		updateCarryLight()
	end)
	for _, name in { "CarryLight", "CarryReach", "CarryBright" } do
		Lighting:GetAttributeChangedSignal(name):Connect(updateCarryLight)
	end
	task.spawn(updateCarryLight)
end


return EquipmentController
