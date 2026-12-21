--!strict
-- UISkin: one styling pass over every menu, so screens built in many places
-- share one look without each builder repeating it.
--   * panels (frames in the theme's panel colours) get a soft top-lit
--     gradient, a gold double border and studs at the corners
--   * solid buttons get a bevel gradient, a darker rim and a hover/press lift
--   * header-font titles get gold lettering with a dark outline
--   * the world behind an open menu is blurred
-- It only adds decoration children; it never moves or resizes anything.
local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Theme = require(ReplicatedStorage.Shared.Theme)

local UISkin = {}

local COL = Theme.UI
local GOLD = Color3.fromRGB(214, 168, 92)
local GOLD_HI = Color3.fromRGB(255, 218, 140)
local GOLD_LO = Color3.fromRGB(206, 120, 46)
local SKINNED = "DuskSkin" -- on the decoration we add
local DONE = "DuskDone" -- on a control once it is dressed

-- screens to dress (the intro, vitals and touch pad are left alone)
local GUIS = { RogueUI = true, SoulTreeGui = true, StoreGui = true, Offers = true, RestUI = true, BossUI = true }

local PANEL_COLS = { COL.panel, COL.panel2, COL.bg }

local function near(a: Color3, b: Color3): boolean
	return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < 0.035
end

local function isPanelColour(c: Color3): boolean
	for _, p in PANEL_COLS do
		if near(c, p) then return true end
	end
	return false
end

local function hasChild(o: Instance, class: string): boolean
	return o:FindFirstChildOfClass(class) ~= nil
end

local function bigEnough(o: GuiObject, w: number, h: number): boolean
	local s = o.AbsoluteSize
	if s.X > 0 then return s.X >= w and s.Y >= h end
	local sz = o.Size
	return (sz.X.Offset >= w or sz.X.Scale >= 0.3) and (sz.Y.Offset >= h or sz.Y.Scale >= 0.3)
end

local function hasLayout(o: Instance): boolean
	return hasChild(o, "UIListLayout") or hasChild(o, "UIGridLayout") or hasChild(o, "UITableLayout") or hasChild(o, "UIPageLayout")
end

local function deco(class: string, props: { [string]: any }, parent: Instance): Instance
	local i = Instance.new(class)
	for k, v in props do (i :: any)[k] = v end
	i:SetAttribute(SKINNED, true)
	i.Parent = parent
	return i
end

-- a small gold diamond stud
local function stud(parent: GuiObject, ax: number, ay: number, inset: number, z: number)
	local padL, padT, padR, padB = 0, 0, 0, 0
	local p = parent:FindFirstChildOfClass("UIPadding")
	if p then
		padL, padT, padR, padB = p.PaddingLeft.Offset, p.PaddingTop.Offset, p.PaddingRight.Offset, p.PaddingBottom.Offset
	end
	local x = ax == 0 and (inset - padL) or (-inset + padR)
	local y = ay == 0 and (inset - padT) or (-inset + padB)
	local d = deco("Frame", {
		Name = "SkinStud", AnchorPoint = Vector2.new(0.5, 0.5), Rotation = 45,
		Size = UDim2.fromOffset(7, 7), Position = UDim2.new(ax, x, ay, y),
		BackgroundColor3 = GOLD, BorderSizePixel = 0, ZIndex = z, Active = false,
	}, parent)
	deco("UIStroke", { Color = Color3.fromRGB(60, 40, 20), Thickness = 1, Transparency = 0.2 }, d)
end

local function skinPanel(f: GuiObject)
	if f.BackgroundTransparency > 0.4 then return end
	if f.Name:match("Overlay$") or f.Name == "HeroPick" or f.Name == "RunEnd" or f.Name == "HubScreen" or f.Name == "HeroPreview" then return end
	if not bigEnough(f, 90, 50) then return end
	if f:GetAttribute(DONE) then return end
	f:SetAttribute(DONE, true)
	-- top-lit shading: a touch lighter at the top, darker at the foot
	if not hasChild(f, "UIGradient") then
		deco("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 240, 225)),
				ColorSequenceKeypoint.new(0.35, Color3.fromRGB(225, 215, 210)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(170, 160, 165)),
			}),
		}, f)
	end
	-- the warm rim, gold on the big panels
	local big = bigEnough(f, 260, 180)
	local s = f:FindFirstChildOfClass("UIStroke")
	if not s then
		s = deco("UIStroke", { Thickness = 1, Transparency = 0.45, Color = COL.stroke, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, f) :: UIStroke
	end
	if big and s then
		local st = s :: UIStroke
		-- keep a coloured accent stroke a builder chose (rarity, class)
		if near(st.Color, COL.stroke) or near(st.Color, COL.accent) then
			st.Color = GOLD
			st.Thickness = math.max(st.Thickness, 1.5)
			st.Transparency = math.min(st.Transparency, 0.2)
			if not st:FindFirstChildOfClass("UIGradient") then
				deco("UIGradient", {
					Rotation = 90,
					Color = ColorSequence.new(GOLD_HI, GOLD_LO),
				}, st)
			end
		end
	end
	if big and not hasLayout(f) then
		local z = f.ZIndex + 3
		-- an inner hairline a few pixels in, for a framed double border
		local padL, padT, padR, padB = 0, 0, 0, 0
		local p = f:FindFirstChildOfClass("UIPadding")
		if p then
			padL, padT, padR, padB = p.PaddingLeft.Offset, p.PaddingTop.Offset, p.PaddingRight.Offset, p.PaddingBottom.Offset
		end
		local cr = f:FindFirstChildOfClass("UICorner")
		local inner = deco("Frame", {
			Name = "SkinInner", BackgroundTransparency = 1, Active = false, ZIndex = z,
			Position = UDim2.fromOffset(5 - padL, 5 - padT),
			Size = UDim2.new(1, padL + padR - 10, 1, padT + padB - 10),
		}, f)
		deco("UIStroke", { Color = GOLD, Thickness = 1, Transparency = 0.7 }, inner)
		-- a warm glow across the top, as if lit by a lantern above
		local sheen = deco("Frame", {
			Name = "SkinSheen", BackgroundColor3 = Color3.fromRGB(255, 170, 90), BorderSizePixel = 0, Active = false,
			ZIndex = f.ZIndex, Position = UDim2.fromOffset(-padL, -padT), Size = UDim2.new(1, padL + padR, 0.45, 0),
		}, f)
		deco("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(0.86, 1) }, sheen)
		if cr then deco("UICorner", { CornerRadius = cr.CornerRadius }, sheen) end
		if cr then deco("UICorner", { CornerRadius = UDim.new(0, math.max(0, cr.CornerRadius.Offset - 4)) }, inner) end
		local inset = cr and math.max(5, cr.CornerRadius.Offset * 0.45) or 5
		stud(f, 0, 0, inset, z + 1)
		stud(f, 1, 0, inset, z + 1)
		stud(f, 0, 1, inset, z + 1)
		stud(f, 1, 1, inset, z + 1)
	end
end

local function darker(c: Color3, k: number): Color3
	return Color3.new(c.R * k, c.G * k, c.B * k)
end

local function skinButton(b: GuiButton)
	if b.BackgroundTransparency > 0.3 then return end
	if b.Name:match("Overlay$") then return end
	if not bigEnough(b, 40, 22) then return end
	if isPanelColour(b.BackgroundColor3) then
		-- panel-coloured buttons are cards: shade them like panels
		skinPanel(b)
	else
		if not hasChild(b, "UIGradient") then
			deco("UIGradient", {
				Rotation = 90,
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
					ColorSequenceKeypoint.new(0.5, Color3.fromRGB(232, 232, 232)),
					ColorSequenceKeypoint.new(1, Color3.fromRGB(180, 180, 180)),
				}),
			}, b)
		end
		if not hasChild(b, "UIStroke") then
			deco("UIStroke", { Color = darker(b.BackgroundColor3, 0.55), Thickness = 1.5, Transparency = 0.1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, b)
		end
		if b:IsA("TextButton") and b.TextStrokeTransparency >= 1 then
			b.TextStrokeColor3 = Color3.new(0, 0, 0)
			b.TextStrokeTransparency = 0.75
		end
	end
	-- hover lift and press dip
	if hasChild(b, "UIScale") or b:GetAttribute("DuskLift") then return end
	b:SetAttribute("DuskLift", true)
	local sc = deco("UIScale", { Scale = 1 }, b) :: UIScale
	local info = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local function to(v: number) TweenService:Create(sc, info, { Scale = v }):Play() end
	b.MouseEnter:Connect(function() to(1.035) end)
	b.MouseLeave:Connect(function() to(1) end)
	b.MouseButton1Down:Connect(function() to(0.97) end)
	b.MouseButton1Up:Connect(function() to(1.035) end)
end

local function skinTitle(t: TextLabel)
	if t.Font ~= Theme.Fonts.Header and t.Font ~= Theme.Fonts.Title then return end
	if t.TextSize < 18 and not t.TextScaled then return end
	if t.RichText and t.Text:find("<font") then return end
	if hasChild(t, "UIGradient") then return end
	-- only titles drawn in the theme's text, gold or accent colour
	local c = t.TextColor3
	if not (near(c, COL.text) or near(c, COL.gold) or near(c, COL.accent)) then return end
	t.TextColor3 = Color3.new(1, 1, 1)
	deco("UIGradient", { Rotation = 90, Color = ColorSequence.new(GOLD_HI, GOLD_LO) }, t)
	if t.TextStrokeTransparency >= 1 then
		t.TextStrokeColor3 = Color3.fromRGB(30, 18, 10)
		t.TextStrokeTransparency = 0.45
	end
end

local function skin(o: Instance)
	if o:GetAttribute(SKINNED) then return end
	if o:IsA("GuiButton") then
		skinButton(o)
	elseif o:IsA("TextLabel") then
		skinTitle(o)
	elseif o:IsA("Frame") or o:IsA("ScrollingFrame") then
		if isPanelColour((o :: GuiObject).BackgroundColor3) then skinPanel(o :: GuiObject) end
	end
end

-- builders set properties right after parenting; look once they're done
local function watch(gui: ScreenGui)
	for _, d in gui:GetDescendants() do task.defer(skin, d) end
	gui.DescendantAdded:Connect(function(d)
		task.defer(function()
			if d.Parent then skin(d) end
		end)
	end)
end

-- ===== blur behind open menus =====
local blur: BlurEffect
local function menuOpen(pg: PlayerGui): boolean
	local rogue = pg:FindFirstChild("RogueUI")
	if rogue and (rogue :: ScreenGui).Enabled then
		for _, c in rogue:GetChildren() do
			if c:IsA("GuiObject") and c.Visible and (c.Name:match("Overlay$") or c.Name == "HeroPick" or c.Name == "RunEnd" or c.Name == "HubScreen") then
				return true
			end
		end
	end
	for _, n in { "SoulTreeGui", "StoreGui" } do
		local g = pg:FindFirstChild(n) :: ScreenGui?
		if g and g.Enabled then
			for _, c in g:GetChildren() do
				-- the always-on open button is a TextButton; the window is the Frame
				if c:IsA("Frame") and c.Visible then return true end
			end
		end
	end
	return false
end

function UISkin.Init()
	local pg = Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
	for _, g in pg:GetChildren() do
		if g:IsA("ScreenGui") and GUIS[g.Name] then watch(g) end
	end
	pg.ChildAdded:Connect(function(g)
		if g:IsA("ScreenGui") and GUIS[g.Name] then watch(g) end
	end)

	blur = Instance.new("BlurEffect")
	blur.Name = "MenuBlur"
	blur.Size = 0
	blur.Parent = Lighting
	local shown = false
	task.spawn(function()
		while true do
			task.wait(0.2)
			local open = menuOpen(pg)
			-- the Store button and offer cards sit over menu titles: tuck them away
			local offers = pg:FindFirstChild("Offers")
			if offers then
				for _, c in offers:GetChildren() do
					if c:IsA("GuiObject") and (c.Name == "StoreButton" or c.Name == "OfferCard") then
						if open and c.Visible then
							c:SetAttribute("SkinHid", true); c.Visible = false
						elseif not open and c:GetAttribute("SkinHid") then
							c:SetAttribute("SkinHid", nil); c.Visible = true
						end
					end
				end
			end
			if open ~= shown then
				shown = open
				-- menus animate open from small; dress what was too small to judge
				if open then
					task.delay(0.45, function()
						for _, g in pg:GetChildren() do
							if g:IsA("ScreenGui") and GUIS[g.Name] then
								for _, d in g:GetDescendants() do skin(d) end
							end
						end
					end)
				end
			end
			-- the Wardrobe shows your hero in its clear right half: no blur there
			local rogue = pg:FindFirstChild("RogueUI")
			local ward = rogue and rogue:FindFirstChild("WardrobeOverlay") :: GuiObject?
			local wardOpen = ward ~= nil and ward.Visible
			local want = (open and not wardOpen) and 14 or 0
			if blur:GetAttribute("Want") ~= want then
				blur:SetAttribute("Want", want)
				TweenService:Create(blur, TweenInfo.new(0.25), { Size = want }):Play()
			end
		end
	end)
end

return UISkin
