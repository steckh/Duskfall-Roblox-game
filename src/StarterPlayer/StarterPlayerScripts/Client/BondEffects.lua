--!strict
-- BondEffects (client)
-- Two heroes' abilities meeting on one foe (Shared/Bonds, COMBOS): its word, and
-- a burst made of what met. `kit` is Effects' own set of helpers.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")

local Bonds = require(ReplicatedStorage.Shared.Bonds)
local Theme = require(ReplicatedStorage.Shared.Theme)
local FxKit = require(script.Parent.FxKit)
local Perf = require(script.Parent.PerfController)

return function(kit: any): { [string]: (any) -> () }
	local Tex = FxKit.Tex
	local WHITE = Color3.new(1, 1, 1)

	-- the word, big, over the foe
	local function shout(at: Vector3, text: string, color: Color3)
		local p = Instance.new("Part")
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.Transparency = true, false, false, false, 1
		p.Size, p.Position = Vector3.one * 0.2, at + Vector3.new(0, 5, 0)
		local gui = Instance.new("BillboardGui")
		gui.Size, gui.AlwaysOnTop, gui.LightInfluence, gui.MaxDistance = UDim2.fromOffset(340, 64), true, 0, 160
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency, l.Size = 1, UDim2.fromScale(1, 1)
		l.Font, l.TextSize, l.Text, l.TextColor3 = Theme.Fonts.Title, 44, text, color:Lerp(WHITE, 0.25)
		l.TextStrokeColor3, l.TextStrokeTransparency = Color3.new(), 0
		l.Parent = gui
		gui.Parent = p
		p.Parent = Workspace
		TweenService:Create(p, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = p.Position + Vector3.new(0, 3, 0) }):Play()
		TweenService:Create(l, TweenInfo.new(0.5, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 0, false, 0.6), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		task.delay(1.2, function() p:Destroy() end)
	end

	-- every combo's own burst
	local ICE = { Color = Color3.fromRGB(90, 165, 228), Material = Enum.Material.Ice, MaterialVariant = "" }
	local BURST: { [string]: (Vector3, Vector3, Color3, number) -> () } = {
		Shatter = function(at, ground, c, r)
			kit.chunks(ground, 12, 34, 1.1, ICE)
			kit.mark("frost", ground, r * 2, 0.6, 0.8)
			kit.burst(at, 3, { Texture = Tex.fireball, LightEmission = 0.4, Size = NumberSequence.new(3, 5), Lifetime = NumberRange.new(0.3), Speed = NumberRange.new(2, 5) })
			kit.burst(at, 8, { Texture = Tex.smoke, Color = ColorSequence.new(c), LightEmission = 0.3, Size = NumberSequence.new(2, 5),
				Transparency = NumberSequence.new(0.35, 1), Lifetime = NumberRange.new(0.5, 0.8), Speed = NumberRange.new(8, 16) })
		end,
		Splinter = function(at, ground, _c)
			kit.chunks(ground, 7, 26, 0.8, ICE)
			kit.sparks(at, 10, Color3.fromRGB(200, 235, 255), 18)
		end,
		Overload = function(at, ground, c, r)
			kit.boom(at, r, c, true)
			for i = 1, 4 do
				local a = i * math.pi / 2 + math.random()
				FxKit.strip("bolt", at, ground + Vector3.new(math.cos(a), 0.05, math.sin(a)) * r * 0.8, Color3.fromRGB(170, 205, 255), 3, 0.25)
			end
		end,
		Flashpoint = function(at, ground, c, r)
			kit.boom(at, r, c, true)
			kit.mark("scorch", ground, r * 1.6, 1, 1)
			kit.burst(at, 8, { Texture = Tex.smoke, Color = ColorSequence.new(Color3.fromRGB(140, 215, 70), Color3.fromRGB(40, 60, 20)), LightEmission = 0.4,
				Size = NumberSequence.new(3, 6), Transparency = NumberSequence.new(0.3, 1), Lifetime = NumberRange.new(0.6, 1), Speed = NumberRange.new(6, 14) })
		end,
		Firestorm = function(at, ground, _c, r)
			kit.mark("magma", ground, r * 1.7, 0.5, 1)
			kit.burst(at, 18, { Texture = Tex.flame, LightEmission = 0.6, Brightness = 1.5, Size = NumberSequence.new(3.5, 1), Lifetime = NumberRange.new(0.4, 0.7),
				Speed = NumberRange.new(r * 1.2, r * 2), Drag = 2, SpreadAngle = Vector2.new(20, 180), EmissionDirection = Enum.NormalId.Front })
			kit.embers(at, 16, 26)
		end,
		Eclipse = function(at, ground, c, r)
			kit.mark("rune", ground, r * 2, 0.8, 1, c)
			kit.mark("swirl", ground + Vector3.new(0, 0.1, 0), r * 1.6, 0.6, 1, Color3.fromRGB(110, 60, 170))
			kit.burst(at, 1, { Texture = Tex.glow, Color = ColorSequence.new(Color3.fromRGB(255, 235, 180)), LightEmission = 1, Size = NumberSequence.new(8, 2),
				Lifetime = NumberRange.new(0.3), Speed = NumberRange.new(0) })
		end,
		-- a cut of light with lightning running off both its ends
		LiveBlade = function(at, ground, c)
			local a = math.random() * math.pi * 2
			local along = Vector3.new(math.cos(a), 0.45, math.sin(a)) * 4.5
			FxKit.strip("streak", at - along, at + along, c:Lerp(WHITE, 0.5), 2.2, 0.35)
			for i = 1, 3 do
				local b = a + i * math.pi * 2 / 3 + math.random() * 0.6
				FxKit.strip("bolt", at, ground + Vector3.new(math.cos(b) * 7, 0.1, math.sin(b) * 7), c, 2.4, 0.4)
			end
			kit.burst(at, 1, { Texture = Tex.glow, Color = ColorSequence.new(c), LightEmission = 1, Size = NumberSequence.new(6, 1), Lifetime = NumberRange.new(0.25), Speed = NumberRange.new(0) })
			kit.sparks(at, 12, c, 20)
		end,
		-- lightning down into ice, and out along the frozen ground
		Conduct = function(at, ground, c)
			kit.mark("frost", ground, 11, 0.7, 0.8)
			FxKit.strip("bolt", ground + Vector3.new(0, 14, 0), ground, c:Lerp(WHITE, 0.4), 4, 0.35)
			for i = 1, 5 do
				local b = i * math.pi * 2 / 5 + math.random() * 0.5
				FxKit.strip("bolt", ground + Vector3.new(0, 0.3, 0), ground + Vector3.new(math.cos(b) * 6, 0.2, math.sin(b) * 6), c, 1.8, 0.45)
			end
			kit.chunks(ground, 5, 20, 0.6, ICE)
			kit.sparks(at, 8, c, 16)
		end,
		-- two crossed cuts, and the poison they let out
		OpenVein = function(at, ground, c)
			local a = math.random() * math.pi * 2
			for _, s in { -1, 1 } do
				local along = Vector3.new(math.cos(a), s * 0.8, math.sin(a)) * 3.6
				FxKit.strip("streak", at - along, at + along, c:Lerp(WHITE, 0.35), 1.6, 0.35)
			end
			kit.mark("puddle", ground, 7, 1, 0.9, c)
			kit.burst(at, 8, { Texture = Tex.smoke, Color = ColorSequence.new(c, Color3.fromRGB(40, 70, 25)), LightEmission = 0.35, Size = NumberSequence.new(1.6, 4),
				Transparency = NumberSequence.new(0.35, 1), Lifetime = NumberRange.new(0.5, 0.8), Speed = NumberRange.new(5, 11) })
			kit.burst(at, 16, { Texture = Tex.glow, Color = ColorSequence.new(c), LightEmission = 0.5, Size = NumberSequence.new(0.7, 0.2),
				Lifetime = NumberRange.new(0.5, 0.8), Speed = NumberRange.new(12, 22), Acceleration = Vector3.new(0, -60, 0) })
		end,
	}
	local function spark(at: Vector3, _ground: Vector3, c: Color3)
		kit.burst(at, 1, { Texture = Tex.glow, Color = ColorSequence.new(c), LightEmission = 1, Size = NumberSequence.new(5, 1), Lifetime = NumberRange.new(0.2), Speed = NumberRange.new(0) })
		kit.sparks(at, 12, c, 20)
	end

	local E: { [string]: (any) -> () } = {}
	function E.Combo(d)
		local c = Bonds.COMBOS[d.id or ""]
		if not c then return end
		local at = d.cframe.Position
		shout(at, c.Word, c.Color)
		local draw = BURST[c.Id] or spark
		draw(at, kit.groundBelow(at), c.Color, math.max(c.Radius, 4))
		if not Perf.low() then kit.flash(at + Vector3.new(0, 2, 0), c.Color, 18, 0.35) end
		kit.sound(c.Kind == "blast" and "Slam" or "Whoosh", at, 0.8, c.Kind == "blast" and 1.25 or 1.6)
	end
	return E
end
