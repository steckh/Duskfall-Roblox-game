--!strict
-- WeaponAuraFX
-- How the auras of Epic and Legendary weapons look (what they do is data in
-- Shared/Weapons, run by Server/WeaponAuras). Two pieces, both cheap:
--   onWeapon  particles along the blade or head and a small light; Legendary
--             weapons shed more, plus a second, finer spark
--   onBody    one slow emitter on the ground around the hero, as wide as the
--             aura reaches when it has a reach
-- `low` (PerfController.low) halves the rates and drops the lights of Epics.

local WeaponAuraFX = {}

local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local FIRE = "rbxasset://textures/particles/fire_main.dds"

type Style = { tex: string, size: number, rate: number, life: number, speed: number, rise: number, spread: number, glow: number, spin: number }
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

local function emitter(name: string, aura: any, s: Style, scale: number, rate: number): ParticleEmitter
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
		NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(0.25, s.tex == SMOKE and 0.45 or 0.15), NumberSequenceKeypoint.new(1, 1),
	})
	return pe
end

-- the biggest visible part is the blade or head (never the pole or its wrap)
local NOT_HEAD = { Haft = true, Shaft = true, Wrap = true }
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
	local s = STYLES[aura.Id]
	if not at or not s then return end
	local legend = aura.Tier == "Legendary"
	local k = low and 0.5 or 1
	emitter("Aura", aura, s, legend and 1.25 or 1, s.rate * (legend and 1.6 or 1) * k).Parent = at
	if legend and not low then
		local fine = emitter("AuraSpark", aura, STYLES.Star, 0.6, 4)
		fine.Color = ColorSequence.new(Color3.new(1, 1, 1), aura.Color2)
		fine.Parent = at
	end
	if legend or not low then
		local light = Instance.new("PointLight")
		light.Name = "AuraLight"
		light.Color = aura.Color
		light.Range = legend and 11 or 7
		light.Brightness = legend and 1.5 or 0.9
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
	local s = STYLES[aura.Id]
	if not root or not s then return end
	local legend = aura.Tier == "Legendary"
	-- auras that reach out from the hero show how far; the rest stay at the feet
	local reach = (aura.kind == "scorch" or aura.kind == "rime") and aura.radius or nil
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
	local rate = (reach and 9 or 4) * (legend and 1.6 or 1) * (low and 0.5 or 1)
	local pe = emitter("Aura", aura, s, reach and 1.4 or 1, rate)
	pe.Shape = Enum.ParticleEmitterShape.Disc
	pe.ShapeStyle = reach and Enum.ParticleEmitterShapeStyle.Surface or Enum.ParticleEmitterShapeStyle.Volume
	pe.EmissionDirection = Enum.NormalId.Top
	pe.SpreadAngle = Vector2.new(15, 15)
	pe.Acceleration = Vector3.new(0, math.max(s.rise, 0.6), 0)
	pe.Parent = p
	p.Parent = char
end

return WeaponAuraFX
