--!strict
-- BeastForm
-- What the Hollow turns into (Server/Hunger): their own body, grown and gone
-- black, with horns, spines down the back, burning eyes and smoke coming off.
-- HeroBody asks for the size when it puts a body on; the rest is laid over it
-- here. The server marks the character with the attribute Beast.

local TweenService = game:GetService("TweenService")
local PerfController = require(script.Parent.PerfController)
local FxKit = require(script.Parent.FxKit)

local BeastForm = {}

BeastForm.SCALE = 1.2
local HIDE = Color3.fromRGB(34, 27, 44)
local HORN = Color3.fromRGB(46, 38, 50)
local GLOW = Color3.fromRGB(196, 130, 255)
local SMOKE = Color3.fromRGB(26, 18, 38)

function BeastForm.on(char: Model): boolean
	return char:GetAttribute("Beast") == true
end

local function part(model: Model, to: BasePart, name: string, size: Vector3, color: Color3, mat: Enum.Material, offset: CFrame, shape: Enum.PartType?): BasePart
	local p = Instance.new("Part")
	p.Name = name
	if shape then p.Shape = shape end
	p.Size, p.Color, p.Material = size, color, mat
	p.CanCollide, p.CanQuery, p.CanTouch, p.Massless, p.CastShadow = false, false, false, true, false
	p.CFrame = to.CFrame * offset
	local w = Instance.new("Weld")
	w.Part0, w.Part1, w.C0 = to, p, offset
	w.Parent = p
	p.Parent = model
	return p
end

-- a horn: shorter and thinner pieces, each bent on from the last
local function horn(model: Model, to: BasePart, at: CFrame, len: number, wide: number, bend: number, steps: number)
	local cf = at
	for i = 1, steps do
		local w = wide * (1 - (i - 1) / steps * 0.8)
		local l = len / (steps + 1)
		local color = HORN:Lerp(GLOW, (i / steps) ^ 3 * 0.2)
		part(model, to, "Horn", Vector3.new(l * 1.3, w, w), color, Enum.Material.SmoothPlastic, cf * CFrame.new(0, l / 2, 0) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)
		cf = cf * CFrame.new(0, l, 0) * CFrame.Angles(math.rad(bend), 0, 0)
	end
	-- the point: two wedges back to back
	local w, l = wide * 0.24, len / (steps + 1) * 1.5
	for side = -1, 1, 2 do
		part(model, to, "Horn", Vector3.new(w * 1.3, l, w), HORN:Lerp(GLOW, 0.3), Enum.Material.SmoothPlastic,
			cf * CFrame.new(side * w / 2, l * 0.4, 0) * CFrame.Angles(0, math.rad(-90 * side), 0), Enum.PartType.Wedge)
	end
end

-- Lay it over `body`, or take it off again (a body that shrinks is a new one, so
-- only what hangs on the character is left to clear).
function BeastForm.apply(char: Model, body: Model?)
	local old = char:FindFirstChild("BeastForm")
	if old then old:Destroy() end
	if not body or not BeastForm.on(char) then return end
	local model = Instance.new("Model")
	model.Name = "BeastForm"
	for _, p in body:GetChildren() do
		if not p:IsA("BasePart") or p.Transparency >= 1 and not p.Name:find("Hand") and not p.Name:find("Fist") then continue end
		p.Color = HIDE
		local skin = p:FindFirstChildOfClass("SurfaceAppearance")
		if skin then skin:Destroy() end
		p.Material = Enum.Material.Slate
	end
	local low = PerfController.low()
	local head = body:FindFirstChild("Head") :: BasePart?
	local torso = body:FindFirstChild("UpperTorso") :: BasePart?
	if head then
		local mid = ((head:GetAttribute("Centre") :: Vector3?) or Vector3.zero) * BeastForm.SCALE
		local h = head.Size.Y
		local at = CFrame.new(mid)
		for side = -1, 1, 2 do
			horn(model, head, at * CFrame.new(side * h * 0.27, h * 0.26, -h * 0.02) * CFrame.Angles(math.rad(-14), 0, math.rad(-side * 44)), h * 0.95, h * 0.19, 17, low and 3 or 5)
			local eye = part(model, head, "Eye", Vector3.new(h * 0.15, h * 0.055, h * 0.05), GLOW, Enum.Material.Neon,
				at * CFrame.new(side * h * 0.13, h * 0.03, -head.Size.Z * 0.47) * CFrame.Angles(0, math.rad(-side * 16), math.rad(side * 20)))
			if side == 1 and not low then
				local light = Instance.new("PointLight")
				light.Color, light.Range, light.Brightness = GLOW, 9, 1.6
				light.Parent = eye
			end
		end
	end
	if torso then
		local s = torso.Size
		-- (a coat or a crusted arm can put the mesh's middle well off the body's)
		local function joint(name: string, or_: Vector3): Vector3
			local a = torso:FindFirstChild(name .. "RigAttachment")
			return a and a:IsA("Attachment") and a.Position or or_
		end
		local neck = joint("Neck", Vector3.new(0, s.Y * 0.4, 0))
		-- a throat: hunched, a scarf can gape and show what is behind them
		part(model, torso, "Throat", Vector3.new(0.95, 0.95, 0.95), HIDE, Enum.Material.Slate, CFrame.new(neck + Vector3.new(0, -0.12, 0)), Enum.PartType.Ball)
		-- spines, longest between the shoulders
		for i = 0, low and 2 or 4 do
			local len = 0.95 - math.abs(i - 1) * 0.17
			horn(model, torso, CFrame.new(neck.X, neck.Y - 0.25 - i * 0.36, s.Z * 0.3) * CFrame.Angles(math.rad(58 + i * 9), 0, 0), len, 0.24, -9, low and 2 or 3)
		end
		for side = -1, 1, 2 do
			local at = joint(side == 1 and "RightShoulder" or "LeftShoulder", neck + Vector3.new(side * 0.95, -0.3, 0))
			for i = 0, low and 0 or 1 do
				horn(model, torso, CFrame.new(at + Vector3.new(side * 0.02 - side * i * 0.3, 0.12 + i * 0.12, 0.1)) * CFrame.Angles(math.rad(20 + i * 14), 0, math.rad(-side * (46 - i * 22))), 0.95 - i * 0.2, 0.26 - i * 0.05, 9, low and 2 or 3)
			end
		end
		local pe = Instance.new("ParticleEmitter")
		pe.Texture = FxKit.Tex.smoke
		pe.Color = ColorSequence.new(SMOKE, SMOKE:Lerp(GLOW, 0.22))
		pe.LightEmission, pe.LightInfluence = 0, 0.2
		pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.1), NumberSequenceKeypoint.new(1, 3.1) })
		pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.25, 0.55), NumberSequenceKeypoint.new(1, 1) })
		pe.Lifetime, pe.Rate, pe.Speed = NumberRange.new(0.7, 1.3), low and 7 or 18, NumberRange.new(0.4, 1.6)
		pe.Acceleration = Vector3.new(0, 2.2, 0)
		pe.Rotation, pe.RotSpeed = NumberRange.new(0, 360), NumberRange.new(-50, 50)
		pe.Shape = Enum.ParticleEmitterShape.Box
		local shell = part(model, torso, "Smoke", Vector3.new(2.6, 4.4, 2), HIDE, Enum.Material.SmoothPlastic, CFrame.new(neck.X, neck.Y - 1.5, 0))
		shell.Transparency = 1
		pe.Parent = shell
	end
	model.Parent = char
	-- the eyes catch as it wakes
	for _, p in model:GetChildren() do
		if p.Name == "Eye" then
			local e = p :: BasePart
			local full = e.Size
			e.Size = full * 0.2
			TweenService:Create(e, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = full }):Play()
		end
	end
end

return BeastForm
