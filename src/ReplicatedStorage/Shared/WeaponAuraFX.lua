--!strict
-- WeaponAuraFX
-- How the auras of weapons look (what they do is data in Shared/Weapons and
-- Shared/Arsenal, run by Server/WeaponAuras). Two pieces, both cheap:
--   onWeapon  particles along the blade or head and a small light; Legendary
--             weapons shed more, plus a second, finer spark. The lower the
--             rarity, the fainter: Common and Uncommon shed a few motes and
--             give no light
--   onBody    one slow emitter on the ground around the hero, as wide as the
--             aura reaches when it has a reach
-- `low` (PerfController.low) halves the rates and drops the lights of all but
-- Legendaries.

local WeaponAuraFX = {}

local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local FIRE = "rbxasset://textures/particles/fire_main.dds"
local DOT = "rbxasset://textures/particles/explosion01_implosion_main.dds"  -- a soft round glow
local RING = "rbxasset://textures/particles/explosion01_shockwave_main.dds" -- a thin ring
local ORBIT = "rbxasset://textures/particles/forcefield_vortex_main.dds"    -- sparks on a circle
local SQUARE = "rbxasset://textures/particles/SquareParticle.png"           -- a hard-edged chip

-- `more` holds emitter properties only some styles have
type Style = { tex: string, size: number, rate: number, life: number, speed: number, rise: number, spread: number, glow: number, spin: number,
	more: { [string]: any }?, squash: number? }
local function style(tex: string, size: number, rate: number, life: number, speed: number, rise: number, glow: number, spin: number): Style
	return { tex = tex, size = size, rate = rate, life = life, speed = speed, rise = rise, spread = 180, glow = glow, spin = spin }
end
-- how each aura moves: embers climb, frost sinks, lightning snaps...
local STYLES: { [string]: Style } = {
	Cinder = style(FIRE, 0.55, 7, 0.7, 0.4, 3.5, 1, 40),
	Rime = style(SMOKE, 0.6, 5, 1.2, 0.3, -1.6, 0.5, 20),
	Storm = style(SPARK, 0.4, 9, 0.25, 3.5, 0, 1, 400),
	Blood = style(SPARK, 0.3, 6, 0.9, 0.2, -4, 0.5, 0),
	Echo = style(SPARK, 0.45, 6, 0.6, 0.1, 0, 1, 180),
	Aegis = style(SPARK, 0.35, 5, 1.3, 0.3, 0.8, 1, 30),
	Soul = style(SMOKE, 0.5, 5, 1.1, 0.4, 2.2, 0.8, 30),
	Fortune = style(SPARK, 0.35, 6, 0.8, 0.8, -3, 1, 120),
	Void = style(SMOKE, 0.7, 6, 0.9, 0.2, 0.6, 0.2, 90),
	Quake = style(SMOKE, 0.4, 4, 0.8, 0.5, -3, 0, 60),
	Gale = style(SPARK, 0.3, 7, 0.5, 2.4, 0.6, 0.9, 60),
	Star = style(SPARK, 0.4, 5, 1.0, 0.2, 0.2, 1, 90),
}
-- the rest are for the Arsenal's auras, which name theirs in `Fx`. `squash`
-- pulls a particle tall (above 0) or flat (below).
local function also(name: string, s: Style, squash: number?, more: { [string]: any }?)
	s.squash = squash
	s.more = more
	STYLES[name] = s
end
-- drifting: fireflies, seeds, feathers, fog
also("Mote", style(DOT, 0.5, 5, 1.4, 0.5, 0.5, 1, 0), nil, { Drag = 1 })
also("Petal", style(SQUARE, 0.22, 5, 1.3, 0.9, -1.4, 0.2, 160), -0.7, { Drag = 1.5 })
also("Feather", style(SQUARE, 0.3, 4, 1.6, 0.6, -0.8, 0.1, 70), 1.3, { Drag = 2 })
also("Mist", style(SMOKE, 1.1, 4, 1.8, 0.3, 0.2, 0.4, 12))
also("Ink", style(SMOKE, 0.6, 7, 1.0, 0.2, -2.4, 0, 60))
also("Dust", style(SMOKE, 0.45, 5, 0.9, 0.9, -2, 0.1, 90), nil, { Drag = 2 })
-- falling: beads, rain, grit
also("Bead", style(DOT, 0.32, 5, 0.8, 0.1, -9, 0.7, 0), 0.5)
also("Rain", style(DOT, 0.3, 9, 0.5, 0.3, -16, 0.8, 0), 1.6)
also("Grit", style(SQUARE, 0.13, 8, 0.6, 1.6, -9, 0, 300))
-- climbing: bubbles, sparks off a forge, tall flames
also("Bubble", style(RING, 0.5, 5, 1.2, 0.5, 2.4, 0.8, 0), nil, { Drag = 0.5 })
also("Cinders", style(SQUARE, 0.12, 11, 0.8, 1.4, 5, 1, 260), nil, { Drag = 1 })
also("Tongue", style(FIRE, 0.6, 7, 0.55, 0.3, 5, 1, 10), 0.9)
-- held to the weapon: rings, halos, circling sparks, needles, chips, glows
also("Ripple", style(RING, 1.3, 2.5, 0.9, 0, 0, 0.8, 0), nil, { LockedToPart = true })
also("Chime", style(RING, 0.9, 4, 0.7, 1.2, 0, 1, 0), -0.5, { LockedToPart = true })
also("Halo", style(ORBIT, 1.1, 2.5, 1.4, 0, 0, 1, 50), nil, { LockedToPart = true })
also("Orbit", style(ORBIT, 0.7, 4, 0.8, 0.1, 0, 1, 380), nil, { LockedToPart = true })
also("Vortex", style(ORBIT, 1.4, 3, 0.7, 0, 0, 0.3, 700), nil, { LockedToPart = true })
also("Needle", style(SPARK, 0.5, 6, 0.4, 0.4, 0, 1, 0), 1.8)
also("Shard", style(SQUARE, 0.24, 5, 1.0, 0.5, 0.3, 0.9, 120), nil, { Drag = 1 })
also("Flare", style(SPARK, 1.0, 2.5, 0.8, 0, 0, 1, 25), nil, { LockedToPart = true })
also("Bloom", style(DOT, 1.2, 2.5, 1.1, 0, 0, 1, 0), nil, { LockedToPart = true })
WeaponAuraFX.STYLES = STYLES

-- how strongly each rarity shows
type Level = { rate: number, size: number, fade: number, light: number, range: number }
local LEVELS: { [string]: Level } = {
	Common = { rate = 0.35, size = 0.7, fade = 0.35, light = 0, range = 0 },
	Uncommon = { rate = 0.5, size = 0.8, fade = 0.25, light = 0, range = 0 },
	Rare = { rate = 0.8, size = 0.9, fade = 0.1, light = 0.6, range = 6 },
	Epic = { rate = 1, size = 1, fade = 0, light = 0.9, range = 7 },
	Legendary = { rate = 1.6, size = 1.25, fade = 0, light = 1.5, range = 11 },
}
local function levelOf(aura: any): Level
	return LEVELS[aura.Tier] or LEVELS.Epic
end
local function styleOf(aura: any): Style?
	return STYLES[aura.Fx or aura.Id]
end

local function emitter(name: string, aura: any, s: Style, scale: number, rate: number, fade: number?): ParticleEmitter
	local dim = fade or 0
	local pe = Instance.new("ParticleEmitter")
	pe.Name = name
	pe.Texture = s.tex
	pe.Color = ColorSequence.new(aura.Color2, aura.Color)
	pe.LightEmission = s.glow
	pe.LightInfluence = 0
	pe.Rate = rate
	pe.Lifetime = NumberRange.new(s.life * 0.7, s.life * 1.3)
	pe.Speed = NumberRange.new(s.speed * 0.5, s.speed)
	pe.SpreadAngle = Vector2.new(s.spread, s.spread)
	pe.Acceleration = Vector3.new(0, s.rise, 0)
	pe.Rotation = NumberRange.new(0, 360)
	pe.RotSpeed = NumberRange.new(-s.spin, s.spin)
	pe.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, s.size * scale * 0.4), NumberSequenceKeypoint.new(0.3, s.size * scale), NumberSequenceKeypoint.new(1, 0),
	})
	pe.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.6 + dim), NumberSequenceKeypoint.new(0.25, (s.tex == SMOKE and 0.45 or 0.15) + dim), NumberSequenceKeypoint.new(1, 1),
	})
	if s.squash then
		pe.Squash = NumberSequence.new(s.squash)
		-- tall ones stand up straight
		if s.squash > 0 then pe.Rotation = NumberRange.new(-12, 12) end
	end
	if s.more then for k, v in s.more do (pe :: any)[k] = v end end
	return pe
end

-- the biggest visible part is the blade or head (never the pole or its wrap)
local NOT_HEAD = { Haft = true, Shaft = true, Wrap = true, Grip = true }
local function mainPart(model: Instance): BasePart?
	local best: BasePart? = nil
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") and p.Transparency < 1 and not NOT_HEAD[p.Name] then
			if not best or p.Size.Magnitude > best.Size.Magnitude then best = p end
		end
	end
	return best
end
WeaponAuraFX.mainPart = mainPart

function WeaponAuraFX.onWeapon(model: Instance, aura: any, low: boolean?)
	local at = mainPart(model)
	local s = styleOf(aura)
	if not at or not s then return end
	local legend = aura.Tier == "Legendary"
	local lv = levelOf(aura)
	local k = low and 0.5 or 1
	emitter("Aura", aura, s, lv.size, s.rate * lv.rate * k, lv.fade).Parent = at
	if legend and not low then
		local fine = emitter("AuraSpark", aura, STYLES.Star, 0.6, 4)
		fine.Color = ColorSequence.new(Color3.new(1, 1, 1), aura.Color2)
		fine.Parent = at
	end
	if lv.light > 0 and (legend or not low) then
		local light = Instance.new("PointLight")
		light.Name = "AuraLight"
		light.Color = aura.Color
		light.Range = lv.range
		light.Brightness = lv.light
		light.Parent = at
	end
end

local BODY = "WeaponAuraBody"
function WeaponAuraFX.clearBody(char: Instance)
	local old = char:FindFirstChild(BODY)
	if old then old:Destroy() end
end

function WeaponAuraFX.onBody(char: Model, aura: any, low: boolean?)
	WeaponAuraFX.clearBody(char)
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char:FindFirstChildOfClass("Humanoid")
	local s = styleOf(aura)
	if not root or not s then return end
	local legend = aura.Tier == "Legendary"
	local lv = levelOf(aura)
	-- auras that reach out from the hero show how far; the rest stay at the feet
	local reach = (aura.kind == "scorch" or aura.kind == "rime") and aura.radius or nil
	-- a Common or Uncommon weapon is only faintly alight, and the ground isn't
	if not reach and (aura.Tier == "Common" or aura.Tier == "Uncommon") then return end
	local r = reach or (legend and 3 or 2.2)
	local p = Instance.new("Part")
	p.Name = BODY
	p.Size = Vector3.new(r * 2, 0.1, r * 2)
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
	local drop = root.Size.Y / 2 + (hum and hum.HipHeight or 2) - 0.2
	p.CFrame = root.CFrame * CFrame.new(0, -drop, 0)
	local w = Instance.new("Weld")
	w.Part0 = root
	w.Part1 = p
	w.C0 = CFrame.new(0, -drop, 0)
	w.Parent = p
	local rate = (reach and 9 or 4) * lv.rate * (low and 0.5 or 1)
	local pe = emitter("Aura", aura, s, reach and 1.4 or 1, rate, lv.fade)
	pe.Shape = Enum.ParticleEmitterShape.Disc
	pe.ShapeStyle = reach and Enum.ParticleEmitterShapeStyle.Surface or Enum.ParticleEmitterShapeStyle.Volume
	pe.EmissionDirection = Enum.NormalId.Top
	pe.SpreadAngle = Vector2.new(15, 15)
	pe.Acceleration = Vector3.new(0, math.max(s.rise, 0.6), 0)
	pe.Parent = p
	p.Parent = char
end

return WeaponAuraFX
