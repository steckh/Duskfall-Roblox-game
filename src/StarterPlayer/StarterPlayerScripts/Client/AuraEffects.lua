--!strict
-- AuraEffects (client)
-- Draws the "Aura" effect: what the auras of Shared/Arsenal do when they go
-- off (Server/AuraKinds sends them). `d.shape` picks the drawing; `d.color` and
-- `d.color2` are the aura's own pair, so the same drawing looks different on
-- every weapon.
--
-- Effects.lua hands in its toolkit (parts, bursts, rings, bolts). These go off
-- every second or two in a fight, so each is a handful of parts at most.

local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local Perf = require(script.Parent.PerfController)

local TEX_SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local FxKit = require(script.Parent.FxKit)
local TEX_SMOKE = FxKit.Tex.smoke

local OUT = Enum.EasingStyle.Quad

return function(kit: any): (any) -> ()
	local quickPart, expandFade, flatRing, recycle = kit.quickPart, kit.expandFade, kit.flatRing, kit.recycle
	local burst, bolt, flash, groundBelow = kit.burst, kit.bolt, kit.flash, kit.groundBelow

	local function motes(at: Vector3, count: number, d: any, speed: number, size: number)
		burst(at, count, {
			Texture = TEX_SPARK, Color = ColorSequence.new(d.color2, d.color), LightEmission = 1,
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, 0) }),
			Lifetime = NumberRange.new(0.25, 0.5), Speed = NumberRange.new(speed * 0.5, speed),
		})
	end

	-- a ring on the ground opening to `radius`
	local function ring(at: Vector3, radius: number, color: Color3, trans: number, time: number)
		expandFade(flatRing(groundBelow(at) + Vector3.new(0, 0.15, 0), 1, color, trans), Vector3.new(0.12, radius * 2, radius * 2), time)
	end

	local SHAPES: { [string]: (any, Vector3) -> () } = {}

	-- a thin blade of light across the foe
	function SHAPES.slash(d, at)
		local p = FxKit.plate("slash", at, 5, d.color, 0)
		p.CFrame = CFrame.new(at) * CFrame.Angles(0, math.random() * math.pi * 2, 0) * CFrame.Angles(0, 0, math.rad(math.random(-50, 50))) * kit.slashFlat
		expandFade(p, Vector3.new(0.05, 8.5, 8.5), 0.24)
		motes(at, 5, d, 9, 0.35)
	end

	function SHAPES.ring(d, at)
		local r = d.radius or 8
		ring(at, r, d.color, 0.45, 0.4)
		if not Perf.low() then
			ring(at, r * 0.7, d.color2, 0.55, 0.5)
			flash(at, d.color, r + 4, 0.3)
		end
	end

	-- the ring runs inward: foes are being drawn here
	function SHAPES.pull(d, at)
		local r = d.radius or 9
		local g = groundBelow(at) + Vector3.new(0, 0.15, 0)
		local p = flatRing(g, r * 2, d.color, 0.7, "swirl")
		local t = TweenService:Create(p, TweenInfo.new(0.3, OUT, Enum.EasingDirection.In), { Size = Vector3.new(0.12, 1, 1), Transparency = 0.2 })
		t:Play()
		recycle(p, 0.32, t)
		motes(at, 8, d, 5, 0.5)
	end

	function SHAPES.beam(d)
		local a, b = d.from, d.to
		if typeof(a) ~= "Vector3" or typeof(b) ~= "Vector3" then return end
		local len = (b - a).Magnitude
		if len < 0.5 then return end
		if d.jagged then
			bolt(a, b, d.color, 0.16, math.clamp(math.floor(len / 3), 2, 6), 1.4, 0.22)
		else
			FxKit.strip("streak", a, b, d.color2, 0.9, 0.24)
			FxKit.strip("streak", a, b, d.color, 2, 0.32, 0.1)
		end
		motes(b, 6, d, 10, 0.4)
	end

	-- ground that stays dangerous: a pale shape with motes climbing off it
	function SHAPES.zone(d)
		local a, b = d.from, d.to
		if typeof(a) ~= "Vector3" or typeof(b) ~= "Vector3" then return end
		local r, time = d.radius or 6, math.clamp(d.time or 3, 0.5, 8)
		local ga, gb = groundBelow(a) + Vector3.new(0, 0.12, 0), groundBelow(b) + Vector3.new(0, 0.12, 0)
		local len = (gb - ga).Magnitude
		local p: BasePart
		if len > 2 then
			p = quickPart({ Size = Vector3.new(r * 1.7, 0.12, len + r), CFrame = CFrame.lookAt(ga, gb) * CFrame.new(0, 0, -len / 2),
				Color = d.color, Transparency = 1, CastShadow = false })
		else
			p = flatRing(ga, r * 2, d.color, 1, "rune")
		end
		TweenService:Create(p, TweenInfo.new(0.25), { Transparency = len > 2 and 0.72 or 0.2 }):Play()
		-- a holder of its own for the motes: rings lie on their side
		local bed = quickPart({ Size = Vector3.new(r * 1.4, 0.1, len + r * 1.4), CFrame = len > 2 and p.CFrame or CFrame.new(ga), Transparency = 1, CastShadow = false })
		local pe = Instance.new("ParticleEmitter")
		pe.Texture = d.radius and d.radius > 6 and TEX_SMOKE or TEX_SPARK
		pe.Color = ColorSequence.new(d.color2, d.color)
		pe.LightEmission = 0.8
		pe.LightInfluence = 0
		pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(0.4, 0.8), NumberSequenceKeypoint.new(1, 0) })
		pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.45), NumberSequenceKeypoint.new(1, 1) })
		pe.Lifetime = NumberRange.new(0.7, 1.2)
		pe.Rate = Perf.low() and 6 or 16
		pe.Speed = NumberRange.new(1, 3)
		pe.SpreadAngle = Vector2.new(12, 12)
		pe.Rotation = NumberRange.new(0, 360)
		FxKit.dress(pe)
		pe.Parent = bed
		task.delay(time, function()
			pe.Enabled = false
			local out = TweenService:Create(p, TweenInfo.new(0.4), { Transparency = 1 })
			out:Play()
			recycle(p, 0.45, out)
		end)
		Debris:AddItem(bed, time + 1.3)
	end

	-- something small and bright comes down
	function SHAPES.comet(d, at)
		local time, r = d.time or 0.45, d.radius or 5
		local from = at + Vector3.new(math.random(-7, 7), 26, math.random(-7, 7))
		local cf = CFrame.lookAt(from, at)
		local core = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(1.1, 1.1, 1.1), CFrame = cf, Color = d.color2, CastShadow = false })
		local pe = Instance.new("ParticleEmitter")
		pe.Texture, pe.Color = TEX_SMOKE, ColorSequence.new(d.color2, d.color)
		pe.LightEmission, pe.LightInfluence, pe.Brightness = 0.9, 0, 2
		pe.Size, pe.Lifetime, pe.Speed = NumberSequence.new(1.8, 0.6), NumberRange.new(0.2, 0.35), NumberRange.new(0, 2)
		pe.Rate, pe.Rotation = Perf.low() and 30 or 70, NumberRange.new(0, 360)
		FxKit.dress(pe)
		pe.Parent = core
		local t1 = TweenService:Create(core, TweenInfo.new(time, OUT, Enum.EasingDirection.In), { CFrame = cf - from + at })
		t1:Play()
		recycle(core, time, t1)
		task.delay(time, function()
			ring(at, r, d.color, 0.35, 0.3)
			motes(at, 10, d, 14, 0.5)
			flash(at, d.color, r + 5, 0.25)
		end)
	end

	function SHAPES.burst(d, at)
		local r = d.radius or 6
		burst(at, 5, { Texture = TEX_SMOKE, Color = ColorSequence.new(d.color2, d.color), LightEmission = 0.8, Brightness = 1.6,
			Size = NumberSequence.new(r * 0.25, math.min(6, r * 0.55)), Transparency = NumberSequence.new(0.2, 0.8),
			Lifetime = NumberRange.new(0.3, 0.5), Speed = NumberRange.new(r, r * 2.2), Drag = 4 })
		ring(at, r, d.color2, 0.4, 0.35)
		motes(at, 10, d, 16, 0.5)
	end

	-- a small diamond that hangs over the marked foe
	function SHAPES.mark(d)
		local foe = d.target
		local root = typeof(foe) == "Instance" and foe:IsA("Model") and foe.PrimaryPart
		if not root then return end
		local old = root:FindFirstChild("AuraMark")
		if old then old:Destroy() end
		local p = quickPart({ Size = Vector3.new(0.6, 0.6, 0.6), Color = d.color, Transparency = 0.1, CastShadow = false })
		p.Name = "AuraMark"
		p.Parent = root
		local t0, time = os.clock(), math.clamp(d.time or 6, 1, 12)
		kit.onFrame(function(): any
			local t = os.clock() - t0
			if t > time or not p.Parent or not root.Parent or foe:GetAttribute("Dead") then
				p:Destroy()
				return false
			end
			p.CFrame = CFrame.new(root.Position + Vector3.new(0, root.Size.Y / 2 + 3 + math.sin(t * 3) * 0.2, 0))
				* CFrame.Angles(0, t * 2, 0) * CFrame.Angles(math.rad(45), 0, math.rad(35))
			return nil
		end)
	end

	-- barbs shooting out all round the hero
	function SHAPES.spikes(d, at)
		local r = d.radius or 9
		local n = Perf.low() and 6 or 10
		local g = groundBelow(at)
		for i = 1, n do
			local cf = CFrame.new(g + Vector3.new(0, 1, 0)) * CFrame.Angles(0, i / n * math.pi * 2, 0) * CFrame.Angles(math.rad(12), 0, 0)
			-- a barb of stone in the aura's colour, point first
			local lay = CFrame.Angles(math.rad(-90), 0, 0)
			local p = FxKit.shape("Spike", Vector3.new(0.7, 2.6, 0.7), { Material = Enum.Material.Neon, Color = i % 2 == 0 and d.color or d.color2 })
				or quickPart({ Size = Vector3.new(0.22, 2.4, 0.22), Color = d.color, CastShadow = false })
			p.CFrame = cf * CFrame.new(0, 0, -1.5) * lay
			local t = TweenService:Create(p, TweenInfo.new(0.25, OUT, Enum.EasingDirection.Out), { CFrame = cf * CFrame.new(0, 0, -r) * lay, Transparency = 1 })
			t:Play()
			recycle(p, 0.3, t)
		end
		ring(at, r, d.color, 0.6, 0.3)
	end

	return function(d)
		local fn = SHAPES[d.shape or ""]
		if fn and d.cframe and d.color and d.color2 then fn(d, d.cframe.Position) end
	end
end
