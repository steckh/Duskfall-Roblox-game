-- Duskfall QA: puts the 120 weapons of Shared/Arsenal up in rows to look at
-- (Studio only; not part of the game). Set the workspace attribute WallAt to a
-- Vector3 (the middle of the lowest row; 0, 60, 0 if there is none) and run this
-- on the server, from a Script or the command bar in Play. One row for each family,
-- commonest on the left, each as long as a hero holds it (tomes and other short
-- ones larger) with its name, rarity and aura above it. They face -Z. WallAuras
-- false leaves the particles out. Everything is in workspace.ArsenalWall: run it
-- again to rebuild it, delete the folder to be rid of it.
local Shared = game:GetService("ReplicatedStorage").Shared
local Weapons, Arsenal, Models = require(Shared.Weapons), require(Shared.Arsenal), require(Shared.WeaponModels)
local FX, Util = require(Shared.WeaponAuraFX), require(Shared.Util)

local FAMILIES = { "Sword", "Dagger", "Axe", "Mace", "Spear", "Scythe", "Staff", "Wand", "Tome", "Bow", "Crossbow", "Gun", "Lantern", "Claw" }
local LENGTH = { Sword = 5, Dagger = 4, Axe = 5, Mace = 5, Spear = 7, Scythe = 6, Staff = 6, Wand = 4, Tome = 2.6, Bow = 5, Crossbow = 4.5, Gun = 4, Lantern = 5, Claw = 3.6 }
local TIERS = { "Common", "Uncommon", "Rare", "Epic", "Legendary" }
local COLUMN, ROW = 8, 11 -- studs from one to the next

local at = workspace:GetAttribute("WallAt")
if typeof(at) ~= "Vector3" then at = Vector3.new(0, 60, 0) end
local auras = workspace:GetAttribute("WallAuras") ~= false

local old = workspace:FindFirstChild("ArsenalWall")
if old then old:Destroy() end
local wall = Instance.new("Folder")
wall.Name = "ArsenalWall"

local function label(parent: BasePart, id: string)
	local w, aura = Weapons[id], Weapons.auraOf(id)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(7.5, 1.7)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 4.9, 0)
	gui.MaxDistance = 400
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.TextScaled = true
	text.Font = Enum.Font.GothamBold
	text.TextColor3 = Util.RarityColors[w.Rarity]
	text.TextStrokeTransparency = 0.3
	text.Text = ("%s\n%s, %s"):format(w.Name, w.Rarity, aura and aura.Name or "no aura")
	text.Parent = gui
	gui.Parent = parent
end

local count = 0
for row, fam in FAMILIES do
	local ids = {}
	for id in Arsenal.WEAPONS do
		if Weapons.familyOf(id) == fam then table.insert(ids, id) end
	end
	table.sort(ids, function(a, b)
		local ra, rb = table.find(TIERS, Weapons[a].Rarity) :: number, table.find(TIERS, Weapons[b].Rarity) :: number
		if ra ~= rb then return ra < rb end
		return a < b
	end)
	for i, id in ids do
		-- seen from -Z, the first is on the left
		local pos = at + Vector3.new(((#ids + 1) / 2 - i) * COLUMN, (row - 1) * ROW, 0)
		local anchor = Instance.new("Part")
		anchor.Name = id
		anchor.Size = Vector3.new(0.5, 0.5, 0.5)
		anchor.Transparency = 1
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanQuery = false
		anchor.CFrame = CFrame.new(pos)
		anchor.Parent = wall
		local m = Models.build(id, LENGTH[fam])
		-- guns lie along Z and bows stand in the YZ plane: turn them side on
		local turn = (Models.isLong(fam) or fam == "Bow") and CFrame.Angles(0, math.rad(90), 0) or CFrame.new()
		local root = m.PrimaryPart :: BasePart
		root.CFrame = anchor.CFrame * turn
		local w = Instance.new("Weld")
		w.Part0 = anchor
		w.Part1 = root
		w.C0 = turn
		w.Parent = root
		if auras then FX.onWeapon(m, Weapons.auraOf(id), false) end
		m.Parent = anchor
		label(anchor, id)
		count += 1
	end
end
wall.Parent = workspace
print(("[arsenal_wall] %d weapons at %s"):format(count, tostring(at)))
