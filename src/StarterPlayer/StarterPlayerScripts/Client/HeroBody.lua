--!strict
-- HeroBody
-- Each hero has a modelled body of their own (ReplicatedStorage.Assets.Heroes,
-- one rigged model per class). The player's real character does all the moving,
-- colliding and fighting, but is not shown: the hero body is welded onto it and
-- copies its joints every step, so nothing of the avatar can poke through.
--
-- The models were made standing with their arms held out. Assets.Heroes are
-- baked so that a joint at rest hangs straight down like a Roblox character's:
-- the correction sits in each arm joint's C0 and C1, and the hand's
-- "Upright" attachment carries it on to whatever the hand holds.
--
-- Gear shows on top: a helm from the Helm slot, shoulder guards from the Chest
-- slot, and a shimmer for Legendary and set pieces.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HeroLooks = require(ReplicatedStorage.Shared.HeroLooks)
local BeastForm = require(script.Parent.BeastForm)

local HeroBody = {}

local NAME = "HeroBody"

-- which real joint each of the body's joints follows
local JOINTS = {
	Root = "LowerTorso", Waist = "UpperTorso", Neck = "Head",
	RightShoulder = "RightUpperArm", RightElbow = "RightLowerArm", RightWrist = "RightHand",
	LeftShoulder = "LeftUpperArm", LeftElbow = "LeftLowerArm", LeftWrist = "LeftHand",
	RightHip = "RightUpperLeg", RightKnee = "RightLowerLeg", RightAnkle = "RightFoot",
	LeftHip = "LeftUpperLeg", LeftKnee = "LeftLowerLeg", LeftAnkle = "LeftFoot",
}

type Link = { from: any, to: Motor6D }
local links: { [Model]: { Link } } = {}

local function assets(folder: string): Instance?
	local a = ReplicatedStorage:FindFirstChild("Assets")
	return a and a:FindFirstChild(folder)
end

-- ===== what the camera sees ================================================
-- Shared by everything that is posed by code each step (heroes, foes, loot):
-- what is out of sight does not need posing at full rate.

export type View = { cf: CFrame, x: number, y: number, ex: number, ey: number }

function HeroBody.view(): View?
	local cam = workspace.CurrentCamera
	if not cam then return nil end
	local size = cam.ViewportSize
	local y = math.tan(math.rad(cam.FieldOfView) / 2)
	local x = y * size.X / math.max(size.Y, 1)
	return { cf = cam.CFrame, x = x, y = y, ex = math.sqrt(1 + x * x), ey = math.sqrt(1 + y * y) }
end

-- whether a ball of radius r at `at` can be on screen
function HeroBody.sees(view: View, at: Vector3, r: number): boolean
	local p = view.cf:PointToObjectSpace(at)
	local d = -p.Z
	return d > -r and math.abs(p.X) <= d * view.x + r * view.ex and math.abs(p.Y) <= d * view.y + r * view.ey
end

-- ===== hiding the avatar ===================================================

-- the avatar's own body, face, hair and hats (not what the hero wears or holds)
local function isAvatar(char: Model, d: Instance): boolean
	if d:IsA("BasePart") then
		return (d.Parent == char and d.Name ~= "HumanoidRootPart" and d.Name ~= "CosmeticAuraShell" and d.Name ~= "PalmGlow")
			or d:FindFirstAncestorWhichIsA("Accessory") ~= nil
	end
	return d:IsA("Decal") and d.Parent ~= nil and d.Parent.Parent == char
end
local function hide(char: Model, d: Instance)
	if isAvatar(char, d) then (d :: any).Transparency = 1 end
end

-- ===== the body ============================================================

-- (a figure made below is its own body)
function HeroBody.of(char: Model): Model?
	return (char:FindFirstChild(NAME) or (char:GetAttribute("Figure") and char or nil)) :: Model?
end

-- the body's part of that name, or the avatar's own when there is no body
function HeroBody.part(char: Model, name: string): BasePart?
	local body = HeroBody.of(char)
	return ((body and body:FindFirstChild(name)) or char:FindFirstChild(name)) :: BasePart?
end

-- which way is up for something held in this hand
function HeroBody.grip(hand: BasePart): CFrame
	local a = hand:FindFirstChild("Upright") :: Attachment?
	return a and a.CFrame or CFrame.new()
end

-- Close or open a hand: each has a second mesh, bent round a handle
-- (tools/fist_hands.lua), and one of the two shows.
function HeroBody.closeHand(char: Model, side: string, closed: boolean)
	local body = HeroBody.of(char)
	local open = body and body:FindFirstChild(side .. "Hand") :: BasePart?
	local fist = body and body:FindFirstChild(side .. "Fist") :: BasePart?
	if not open or not fist then return end
	open.Transparency = closed and 1 or 0
	fist.Transparency = closed and 0 or 1
end

local function link(char: Model, body: Model)
	local list: { Link } = {}
	for name, partName in JOINTS do
		local mine = body:FindFirstChild(partName)
		local motor = mine and mine:FindFirstChild(name)
		local theirs = char:FindFirstChild(partName)
		local from = theirs and theirs:FindFirstChild(name)
		if motor and motor:IsA("Motor6D") and from and (from:IsA("Motor6D") or from:IsA("AnimationConstraint")) then
			table.insert(list, { from = from, to = motor })
		end
	end
	links[char] = list
end

-- feet on the same ground as the avatar's
local function stand(char: Model, body: Model)
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local w = body.PrimaryPart and body.PrimaryPart:FindFirstChild("Stand") :: Weld?
	if not hum or not root or not w then return end
	local ground = -(hum.HipHeight + root.Size.Y / 2)
	w.C0 = CFrame.new(0, ground - ((body:GetAttribute("Feet") :: number?) or -3.4) * body:GetScale(), 0)
end

-- the model for a hero: "Mage" is the male body, "Mage_F" the female one. One
-- that is not there yet borrows the nearest there is rather than showing the avatar
local function modelFor(classId: string, body: string): Model?
	local folder = assets("Heroes")
	if not folder then return nil end
	local tail = body == "F" and "_F" or ""
	return (folder:FindFirstChild(classId .. tail) or folder:FindFirstChild(classId)
		or folder:FindFirstChild("Warrior" .. tail) or folder:FindFirstChild("Warrior")) :: Model?
end

-- Colour the outfit. The cloth in a model's textures is marked by a tint mask
-- (tools/dye_hero.lua), so skin, leather and metal keep their own colours.
local function colour(body: Model, template: Model, dye: string)
	if body:GetAttribute("Dye") == dye then return end
	body:SetAttribute("Dye", dye)
	local def = HeroLooks.dye(dye)
	for _, p in body:GetChildren() do
		local cloth = p:FindFirstChildOfClass("SurfaceAppearance")
		if not cloth or cloth.AlphaMode ~= Enum.AlphaMode.TintMask then continue end
		local own = template:FindFirstChild(p.Name)
		local made = own and own:FindFirstChildOfClass("SurfaceAppearance")
		cloth.Color = (def and def.Color) or (made and made.Color) or cloth.Color
	end
	-- the folds inside the arm joints are the cloth's colour, in shadow
	for _, p in body:GetChildren() do
		if p.Name ~= "Fold" or not p:IsA("BasePart") then continue end
		local own = template:FindFirstChild("Fold") :: BasePart?
		p.Color = def and def.Color and def.Color:Lerp(Color3.new(), 0.5) or (own and own.Color) or p.Color
	end
end

-- The body by itself, with no character under it: whoever asks poses its joints.
function HeroBody.figure(classId: string, lookText: any): Model?
	local look = HeroLooks.decode(lookText)
	local template = modelFor(classId, look.Body)
	if not template then return nil end
	local body = template:Clone() :: Model
	body:SetAttribute("Figure", true)
	body:SetAttribute("Hero", classId)
	body:SetAttribute("Model", template.Name)
	colour(body, template, look.Dye)
	return body
end

-- Give the character the body of `classId`. Safe to call again: the same body
-- stays, and joints are looked up afresh (the avatar may have reloaded).
function HeroBody.wear(char: Model, classId: string?): Model?
	local look = HeroLooks.decode(char:GetAttribute("HeroLook"))
	local template = classId and modelFor(classId, look.Body)
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local body = HeroBody.of(char)
	if not template or not root then return body end
	-- (what the Hollow turns into is another body: larger, see BeastForm)
	local beast = BeastForm.on(char)
	if not body or body:GetAttribute("Hero") ~= classId or body:GetAttribute("Model") ~= template.Name
		or (body:GetAttribute("Grown") == true) ~= beast then
		if body then body:Destroy() end
		local fresh = template:Clone() :: Model
		fresh.Name = NAME
		if beast then
			fresh:ScaleTo(fresh:GetScale() * BeastForm.SCALE)
			fresh:SetAttribute("Grown", true)
		end
		fresh:SetAttribute("Hero", classId)
		fresh:SetAttribute("Model", template.Name)
		local mine = fresh.PrimaryPart :: BasePart
		mine.CFrame = root.CFrame
		local w = Instance.new("Weld")
		w.Name = "Stand"
		w.Part0, w.Part1 = root, mine
		w.Parent = mine
		fresh.Parent = char
		body = fresh
	end
	if not beast then colour(body :: Model, template, look.Dye) end
	stand(char, body :: Model)
	link(char, body :: Model)
	if not char:GetAttribute("AvatarHidden") then
		char:SetAttribute("AvatarHidden", true)
		-- parts of the avatar can still be loading: hide them as they come, and
		-- pick up the new joints
		local queued = false
		local function relink(d: Instance)
			if queued or not (d:IsA("Motor6D") or d:IsA("AnimationConstraint")) then return end
			if not JOINTS[d.Name] or d:FindFirstAncestor(NAME) then return end
			queued = true
			task.defer(function()
				queued = false
				local b = HeroBody.of(char)
				if b then link(char, b) end
			end)
		end
		char.DescendantAdded:Connect(function(d)
			hide(char, d)
			relink(d)
		end)
		-- a joint can also go after its replacement came: never follow a dead one
		char.DescendantRemoving:Connect(relink)
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:GetPropertyChangedSignal("HipHeight"):Connect(function()
				local b = HeroBody.of(char)
				if b then stand(char, b) end
			end)
		end
		char.Destroying:Connect(function() links[char] = nil end)
	end
	for _, d in char:GetDescendants() do hide(char, d) end
	return body
end

-- every step, after the avatar's joints are posed
function HeroBody.follow(char: Model)
	local list = links[char]
	if not list then return end
	for _, l in list do l.to.Transform = l.from.Transform end
end

-- whether a body is following this character (without one the avatar itself shows)
function HeroBody.follows(char: Model): boolean
	local list = links[char]
	return list ~= nil and #list > 0
end

-- the character is gone for good
function HeroBody.forget(char: Model)
	links[char] = nil
end

-- ===== gear on top =========================================================

-- how each helm sits: width against the head's, then the offset up and back in
-- head heights
local HELMS: { [string]: { w: number, up: number, back: number } } = {
	Iron = { w = 1.32, up = 0.1, back = 0.02 },
	Leather = { w = 1.34, up = 0.14, back = 0.02 },
	Bone = { w = 1.95, up = 0.17, back = 0.02 },
	Gilded = { w = 1.75, up = 0.22, back = 0.02 },
	Crystal = { w = 1.4, up = 0.42, back = 0 },
}
-- The cloth hood drapes over the shoulders, so it is fitted to the body and not
-- to the head: its width in studs, wide enough that no robe or collar comes
-- through. The height stays, or the cowl would climb over the mouth. Its crown
-- is shaped to the head by tools/shape_hood.lua.
local HOOD_WIDTH: { [string]: number } = {
	Warrior = 1.95, Warrior_F = 2, Berserker = 1.95, Frostweaver = 2.15,
	Tempest = 2.1, Tempest_F = 1.95, Reaper_F = 1.85,
}
local HOOD_ANY = 1.7
local HOOD_HEIGHT = 1.57
local HOOD_DEPTH = 0.9 -- of its width
local HOOD_AT = CFrame.new(0, -0.14, 0.12) -- its middle, from the head's
-- these outfits have a hood or a hat already: a second one would only clash
local HOODED = { Ranger = true, Assassin = true, Reaper = true, Gunslinger = true, Gunslinger_F = true,
	Lamplighter = true, Lamplighter_F = true }
local SHOULDER_WIDTH = 0.98

local function attach(model: Model, name: string, to: BasePart, width: number, offset: CFrame, size: Vector3?): BasePart?
	local folder = assets("Armor")
	local template = folder and folder:FindFirstChild(name)
	if not template or not template:IsA("BasePart") then return nil end
	local p = template:Clone() :: BasePart
	p.Size = size or template.Size * (width / template.Size.X)
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.Massless = false, false, false, false, true
	p.CFrame = to.CFrame * offset
	local w = Instance.new("Weld")
	w.Part0, w.Part1, w.C0 = to, p, offset
	w.Parent = p
	p.Parent = model
	return p
end

export type Worn = { [string]: { look: string, rarity: string, set: string? } }

-- Show what the hero wears: `trim` is the colour of a piece's set or rarity.
function HeroBody.gear(char: Model, worn: Worn, trim: (any) -> Color3)
	local old = char:FindFirstChild("EquippedArmor")
	if old then old:Destroy() end
	local body = HeroBody.of(char)
	if not body then return end
	local model = Instance.new("Model")
	model.Name = "EquippedArmor"

	-- a hero's own outfit (rarity "Class") is part of the body already
	local helm = worn.Helm
	local head = body:FindFirstChild("Head") :: BasePart?
	local hero = body:GetAttribute("Model") :: string? or ""
	if helm and head and helm.look == "Cloth" and helm.rarity ~= "Class" then
		if not HOODED[hero] then
			local wide = HOOD_WIDTH[hero] or HOOD_ANY
			local hood = attach(model, "Cloth_Helm", head, wide,
				HOOD_AT, Vector3.new(wide, HOOD_HEIGHT, wide * HOOD_DEPTH))
			-- cut from the same cloth as the outfit
			local cloth = hood and hood:FindFirstChildOfClass("SurfaceAppearance")
			local torso = body:FindFirstChild("UpperTorso")
			local outfit = torso and torso:FindFirstChildOfClass("SurfaceAppearance")
			if cloth and outfit then cloth.Color = outfit.Color end
		end
	elseif helm and head and helm.rarity ~= "Class" then
		local fit = HELMS[helm.look] or HELMS.Leather
		local centre = (head:GetAttribute("Centre") :: Vector3?) or Vector3.zero
		attach(model, helm.look .. "_Helm", head, 0.82 * fit.w,
			CFrame.new(centre) * CFrame.new(0, head.Size.Y * fit.up, head.Size.Y * fit.back))
	end

	local chest = worn.Chest
	if chest and chest.rarity ~= "Class" then
		for side, n in { [-1] = "LeftUpperArm", [1] = "RightUpperArm" } do
			local arm = body:FindFirstChild(n) :: BasePart?
			local top = arm and arm:FindFirstChild(side < 0 and "LeftShoulderRigAttachment" or "RightShoulderRigAttachment") :: Attachment?
			if arm and top then
				-- upright in the arm's own frame, tipped outward
				local up = HeroBody.grip(arm).Rotation
				attach(model, chest.look .. "_Shoulder", arm, SHOULDER_WIDTH,
					CFrame.new(top.Position) * up * CFrame.new(side * 0.12, 0.08, 0) * CFrame.Angles(0, 0, math.rad(-side * 28)))
			end
		end
	end

	-- Legendary and set pieces shimmer
	local torso = body:FindFirstChild("UpperTorso") :: BasePart?
	if torso then
		for _, w in worn do
			if w.rarity ~= "Legendary" and not w.set then continue end
			local shell = Instance.new("Part")
			shell.Name = "Shimmer"
			shell.Size = Vector3.new(2.2, 2.4, 1.4)
			shell.Transparency = 1
			shell.CanCollide, shell.CanQuery, shell.CanTouch, shell.Massless = false, false, false, true
			shell.CFrame = torso.CFrame
			local weld = Instance.new("Weld")
			weld.Part0, weld.Part1, weld.Parent = torso, shell, shell
			local pe = Instance.new("ParticleEmitter")
			pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
			pe.Color = ColorSequence.new(trim(w))
			pe.LightEmission, pe.LightInfluence = 1, 0
			pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.18), NumberSequenceKeypoint.new(1, 0) })
			pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
			pe.Lifetime, pe.Rate, pe.Speed = NumberRange.new(0.8, 1.4), 5, NumberRange.new(0.2, 0.6)
			pe.Shape = Enum.ParticleEmitterShape.Box
			pe.Parent = shell
			shell.Parent = model
			break
		end
	end
	model.Parent = char
end

return HeroBody
