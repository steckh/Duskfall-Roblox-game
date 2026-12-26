--!strict
-- FxKit (client)
-- What the effects are made of: pictures painted for this game (tools/fx/
-- textures.js), stone and ice shapes, and the lava ball.
--
--   Kit.dress(emitter)      an emitter with our fire or smoke plays it as a film
--   Kit.plate(pic, ...)     a picture lying on the ground (or in the air)
--   Kit.shape(name)         a mesh: LavaBall, Spike, Rock, Sword, Arrow, Keg
--   Kit.strip(a, b, ...)    a textured beam between two points: bolt or streak
--   Kit.put(part, seconds)  the part goes back to its pool after that time
--
-- A plate is a thin unseen block whose top wears the picture. Its Size and
-- Transparency work as any part's, so the tweens in Effects drive it.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Kit = {}

local function id(n: string): string return "rbxassetid://" .. n end
Kit.Tex = {
	fireball = id("115334143845418"), flame = id("131116828740907"), smoke = id("77319248757992"),
	scorch = id("117803518472481"), magma = id("129408204128232"), cracks = id("136013634775229"),
	frost = id("103995860109309"), rune = id("111564814080759"), shock = id("76987509132403"),
	swirl = id("109946975770129"), slash = id("93789478935582"), glow = id("138938141883732"),
	bolt = id("99598556890054"), streak = id("106509683976369"),
	ember = id("95576164778723"), wisp = id("120868976567996"),
	danger = id("110918862977670"), lane = id("79033500177383"), puddle = id("83290366435423"), wedge = id("128265413794183"),
	web = id("98041663843839"),
}
local Tex = Kit.Tex

-- fetched ahead, or the first meteor of the night would fall unseen
task.delay(4, function()
	local list = {}
	for _, t in Tex do table.insert(list, t) end
	pcall(function() ContentProvider:PreloadAsync(list) end)
	Kit.warm()
end)

-- ===== films ================================================================
type Film = { mode: Enum.ParticleFlipbookMode, rate: number, random: boolean, scale: number }
local FILMS: { [string]: Film } = {
	[Tex.fireball] = { mode = Enum.ParticleFlipbookMode.OneShot, rate = 30, random = false, scale = 1 },
	[Tex.smoke] = { mode = Enum.ParticleFlipbookMode.OneShot, rate = 30, random = false, scale = 1.5 },
	[Tex.flame] = { mode = Enum.ParticleFlipbookMode.Loop, rate = 30, random = true, scale = 1.35 },
}
-- the picture fills only the middle of its frame, so the size asked for grows a
-- little; Roblox draws particles up to 10 studs
function Kit.dress(pe: ParticleEmitter)
	local film = FILMS[pe.Texture]
	if not film then return end
	pe.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid8x8
	pe.FlipbookMode = film.mode
	pe.FlipbookFramerate = NumberRange.new(film.rate)
	pe.FlipbookStartRandom = film.random
	pe.FlipbookBlendFrames = true
	if pe.Texture == Tex.flame then
		-- flames stand up: no turning
		pe.Rotation = NumberRange.new(-12, 12)
		pe.RotSpeed = NumberRange.new(-10, 10)
	end
	if film.scale ~= 1 then
		local keys = {}
		for i, k in pe.Size.Keypoints do
			keys[i] = NumberSequenceKeypoint.new(k.Time, math.min(10, k.Value * film.scale), math.min(k.Envelope, 1))
		end
		pe.Size = NumberSequence.new(keys)
	end
end

-- auras made by shared code ask for Roblox's own smoke and fire: give them ours.
-- Our fire is painted orange, so only warm auras can burn with it
function Kit.repaint(root: Instance?)
	if not root then return end
	for _, pe in root:GetDescendants() do
		if not pe:IsA("ParticleEmitter") then continue end
		if pe.Texture:find("smoke_main", 1, true) then
			pe.Texture = Tex.smoke
			Kit.dress(pe)
		elseif pe.Texture:find("fire_main", 1, true) then
			local c = pe.Color.Keypoints[#pe.Color.Keypoints].Value
			if c.R > 0.8 and c.R > c.B * 1.6 then
				pe.Texture, pe.Color, pe.LightEmission = Tex.flame, ColorSequence.new(c:Lerp(Color3.new(1, 1, 1), 0.7)), 0.6
				Kit.dress(pe)
			end
		end
	end
end

-- ===== pools ================================================================
local PARKED = CFrame.new(0, 6000, 0)
local KEEP: { [string]: number } = { plate = 24, glow = 40 }
local pools: { [string]: { BasePart } } = {}
local kindOf: { [BasePart]: string } = setmetatable({}, { __mode = "k" }) :: any

local function take(kind: string): BasePart?
	local pool = pools[kind]
	local p = pool and table.remove(pool)
	while p and not p.Parent do p = table.remove(pool) end
	return p
end

-- back to its pool now; false when the part isn't one of ours
function Kit.give(p: BasePart): boolean
	local kind = kindOf[p]
	if not kind then return false end
	local pool = pools[kind]
	if not pool then pool = {}; pools[kind] = pool end
	if #pool >= (KEEP[kind] or 24) then p:Destroy() return true end
	for _, c in p:GetChildren() do
		if c:IsA("ParticleEmitter") or c:IsA("Light") or c:IsA("Attachment") or c:IsA("Trail") then c:Destroy() end
	end
	p.Transparency = 1
	p.CFrame = PARKED
	table.insert(pool, p)
	return true
end

function Kit.put(p: BasePart, after: number, tween: Tween?)
	task.delay(after, function()
		if tween then tween:Cancel() end
		if p.Parent and not Kit.give(p) then p:Destroy() end
	end)
end

-- ===== plates ===============================================================
-- pictures that give light; the rest are marks on the ground, lit like it
-- (how much of the room's own light tints it: frost a little, fire none)
local GLOWS: { [string]: number } = { magma = 0, rune = 0, shock = 0, swirl = 0, slash = 0, glow = 0, frost = 0.45,
	danger = 0, lane = 0, wedge = 0, puddle = 0.3 }

-- `size` across, lying flat at `at`; its top is the part's right side, as with
-- the discs these took the place of
function Kit.plate(pic: string, at: Vector3, size: number, color: Color3?, transparency: number?): BasePart
	local glows = GLOWS[pic] ~= nil
	local kind = glows and "glow" or "plate"
	local p = take(kind)
	if not p then
		local new = Instance.new("Part")
		new.Name = "FxPlate"
		new.Anchored, new.CanCollide, new.CanQuery, new.CanTouch, new.CastShadow = true, false, false, false, false
		new.LocalTransparencyModifier = 1 -- only the picture shows, whatever Transparency says
		local show: (number) -> ()
		if glows then
			local gui = Instance.new("SurfaceGui")
			gui.Name = "Pic"
			gui.Face = Enum.NormalId.Right
			gui.CanvasSize = Vector2.new(512, 512)
			local img = Instance.new("ImageLabel")
			img.BackgroundTransparency = 1
			img.Size = UDim2.fromScale(1, 1)
			img.Parent = gui
			gui.Parent = new
			show = function(t) img.ImageTransparency = t end
		else
			local d = Instance.new("Decal")
			d.Name = "Pic"
			d.Face = Enum.NormalId.Right
			d.Parent = new
			show = function(t) d.Transparency = t end
		end
		new:GetPropertyChangedSignal("Transparency"):Connect(function() show(new.Transparency) end)
		kindOf[new] = kind
		p = new
	end
	local part = p :: BasePart
	local holder = part:FindFirstChild("Pic") :: any
	if glows then
		local img = holder:FindFirstChildOfClass("ImageLabel") :: ImageLabel
		holder.LightInfluence, holder.Brightness = GLOWS[pic], (pic == "frost" or pic == "puddle") and 1 or 1.6
		img.Image = Tex[pic]
		img.ImageColor3 = color or Color3.new(1, 1, 1)
		img.ImageTransparency = transparency or 0
	else
		holder.Texture = Tex[pic]
		holder.Color3 = color or Color3.new(1, 1, 1)
		holder.Transparency = transparency or 0
	end
	part.Size = Vector3.new(0.05, size, size)
	part.Transparency = transparency or 0
	part.CFrame = CFrame.new(at) * CFrame.Angles(0, 0, math.rad(90)) * CFrame.Angles(math.random() * math.pi * 2, 0, 0)
	if not part.Parent then part.Parent = Workspace end
	return part
end

-- a marked lane: `wide` across, `len` long, lying flat round `at`, which looks
-- along it. Kit.ALONG turns a frame to the plate's own; its Size is (thin, len, wide)
Kit.ALONG = CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, math.rad(90))
function Kit.lane(at: CFrame, wide: number, len: number, color: Color3, transparency: number): BasePart
	local p = Kit.plate("lane", at.Position, 1, color, transparency)
	p.Size = Vector3.new(0.05, len, wide)
	p.CFrame = at * Kit.ALONG
	return p
end

-- ===== shapes ===============================================================
local WHERE: { [string]: { string } } = {
	LavaBall = { "Fx", "LavaBall" }, Wave = { "Fx", "Wave" }, Spike = { "Props", "Spike" }, Rock = { "Props", "Rock" },
	Sword = { "Gear", "Sword" }, Arrow = { "Projectiles", "Arrow" }, Keg = { "Props", "PowderKeg" },
}
local models: { [string]: BasePart } = {}
local function modelOf(name: string): BasePart?
	if models[name] then return models[name] end
	local at: Instance? = ReplicatedStorage:FindFirstChild("Assets")
	for _, step in WHERE[name] do at = at and at:FindFirstChild(step) end
	local mesh = at and (at:IsA("BasePart") and at or at:FindFirstChildWhichIsA("BasePart", true)) :: BasePart?
	if mesh then models[name] = mesh end
	return mesh
end

-- the mesh, anchored and touching nothing; nil if the place doesn't have it.
-- `size` is its height (its proportions stay), or its whole size
function Kit.shape(name: string, size: number | Vector3, props: { [string]: any }?): BasePart?
	local model = modelOf(name)
	if not model then return nil end
	local p = take(name)
	if not p then
		p = model:Clone()
		local new = p :: BasePart
		new.Name = "FxShape"
		for _, c in new:GetChildren() do if not c:IsA("SurfaceAppearance") then c:Destroy() end end
		new.Anchored, new.CanCollide, new.CanQuery, new.CanTouch, new.CastShadow = true, false, false, false, false
		kindOf[new] = name
	end
	local part = p :: BasePart
	part.Size = typeof(size) == "Vector3" and size or model.Size * ((size :: number) / model.Size.Y)
	part.Transparency = 0
	part.Color, part.Material, part.MaterialVariant = model.Color, model.Material, model.MaterialVariant
	for k, v in props or {} :: { [string]: any } do (part :: any)[k] = v end
	if not part.Parent then part.Parent = Workspace end
	return part
end

-- ===== strips ===============================================================
type Strip = { a: Attachment, b: Attachment, beam: Beam, t0: number, life: number, width: number, flicker: boolean, from: number }
local live: { Strip } = {}
local spare: { Strip } = {}
local conn: RBXScriptConnection? = nil

-- a streak thins out at both ends; lightning strikes from end to end
local function ends(t: number, whole: boolean): NumberSequence
	if whole then return NumberSequence.new(t) end
	return NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.25, t), NumberSequenceKeypoint.new(0.75, t), NumberSequenceKeypoint.new(1, 1) })
end

local function runStrips()
	local now = os.clock()
	local i = 1
	while i <= #live do
		local s = live[i]
		local t = (now - s.t0) / s.life
		if t >= 1 then
			s.beam.Enabled = false
			live[i] = live[#live]
			live[#live] = nil
			if #spare < 40 then table.insert(spare, s) else s.a:Destroy(); s.b:Destroy() end
		else
			local w = s.width * (1 - t * 0.75)
			-- lightning stutters: out for a moment, then a last look at it
			local lit = not s.flicker or t < 0.3 or t > 0.45
			s.beam.Width0, s.beam.Width1 = w, w
			s.beam.Transparency = ends(lit and s.from + (1 - s.from) * t * t or 0.85, s.flicker)
			i += 1
		end
	end
	if #live == 0 and conn then conn:Disconnect(); conn = nil end
end

-- "bolt" (lightning, stutters) or "streak" (a cut, a thrust, a shaft of light)
function Kit.strip(pic: string, from: Vector3, to: Vector3, color: Color3, width: number, life: number, transparency: number?)
	local s = table.remove(spare)
	if not s or not s.a.Parent then
		local a, b = Instance.new("Attachment"), Instance.new("Attachment")
		a.Name, b.Name = "FxStrip", "FxStrip"
		local beam = Instance.new("Beam")
		beam.FaceCamera = true
		beam.LightEmission, beam.LightInfluence = 1, 0
		beam.TextureMode = Enum.TextureMode.Stretch
		beam.TextureSpeed = 0
		beam.Segments = 1
		beam.Attachment0, beam.Attachment1 = a, b
		beam.Parent = a
		a.Parent, b.Parent = Workspace.Terrain, Workspace.Terrain
		s = { a = a, b = b, beam = beam, t0 = 0, life = 1, width = 1, flicker = false, from = 0 }
	end
	local strip = s :: Strip
	if math.random() < 0.5 then from, to = to, from end -- two looks from one picture
	strip.a.WorldPosition, strip.b.WorldPosition = from, to
	strip.t0, strip.life, strip.width, strip.from = os.clock(), life, width, transparency or 0
	strip.flicker = pic == "bolt"
	local beam = strip.beam
	beam.Texture = Tex[pic]
	beam.TextureLength = 1
	beam.Color = ColorSequence.new(color)
	beam.Width0, beam.Width1 = width, width
	beam.Transparency = ends(strip.from, strip.flicker)
	beam.Brightness = strip.flicker and 2.5 or 1.5
	beam.Enabled = true
	table.insert(live, strip)
	if not conn then conn = RunService.RenderStepped:Connect(runStrips) end
end

-- A picture that is fetched still isn't ready until it has been drawn once: the
-- first of each effect showed nothing. So each is drawn, a speck nobody can see,
-- in front of the camera for a second, the way the effects will use it
-- (a particle, a beam, a plate).
function Kit.warm()
	local FAINT = 0.985
	local specks: { Instance } = {}
	local holder = Instance.new("Part")
	holder.Name, holder.Anchored, holder.CanCollide, holder.CanQuery, holder.CanTouch = "FxWarm", true, false, false, false
	holder.Size, holder.Transparency = Vector3.one * 0.05, 1
	local a, b = Instance.new("Attachment"), Instance.new("Attachment")
	b.Position = Vector3.new(0.1, 0, 0)
	a.Parent, b.Parent = holder, holder
	local plates: { BasePart } = {}
	for pic, texture in Tex do
		local pe = Instance.new("ParticleEmitter")
		pe.Texture = texture
		pe.Rate, pe.Speed, pe.Lifetime = 8, NumberRange.new(0), NumberRange.new(0.6)
		pe.LightInfluence = 0
		Kit.dress(pe)
		pe.Size, pe.Transparency = NumberSequence.new(0.08), NumberSequence.new(FAINT)
		pe.Parent = a
		local beam = Instance.new("Beam")
		beam.Texture, beam.Width0, beam.Width1, beam.FaceCamera = texture, 0.08, 0.08, true
		beam.Transparency = NumberSequence.new(FAINT)
		beam.Attachment0, beam.Attachment1 = a, b
		beam.Parent = holder
		if GLOWS[pic] or pic == "scorch" or pic == "cracks" then
			local p = Kit.plate(pic, Vector3.zero, 0.1, nil, FAINT)
			table.insert(plates, p)
		end
	end
	holder.Parent = Workspace
	table.insert(specks, holder)
	local t = os.clock()
	while os.clock() - t < 1.2 do
		local cam = Workspace.CurrentCamera
		if cam then
			holder.CFrame = cam.CFrame * CFrame.new(0, 0, -4)
			-- (their tops towards the eye)
			for i, p in plates do p.CFrame = cam.CFrame * CFrame.new(i * 0.05 - 0.4, -0.3, -4) * CFrame.Angles(0, -math.pi / 2, 0) end
		end
		RunService.RenderStepped:Wait()
	end
	for _, s in specks do s:Destroy() end
	for _, p in plates do Kit.put(p, 0) end
end

return Kit
