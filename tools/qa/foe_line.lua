-- Duskfall QA: one of each foe of the five depths, standing still in a row to be
-- looked at or photographed (Studio only; not part of the game). Put it into
-- ServerScriptService while playing. The workspace attribute LineAt (a Vector3
-- on the floor) says where the row starts, or it starts beside the hero; it runs
-- along +X and faces +Z, in rows of LineWide (8). Run it again to take the last
-- row away first. FoesOnly "Yeti,Mimic" stands only those.
local Enemies = require(game.ReplicatedStorage.Shared.Enemies)
local Codex = require(game.ReplicatedStorage.Shared.Codex)
local ES = require(game.ServerScriptService.Server.EnemyService)
local OLD = { "Slime", "Skeleton", "Bat", "Archer", "Brute", "Spider", "Wraith", "Cultist", "Golem", "Imp", "Ghoul",
	"Sorcerer", "Revenant", "Hellhound", "Crystalback", "Wisp", "Necromancer", "Troll", "Banshee", "Wendigo", "Abomination" }

local at = workspace:GetAttribute("LineAt")
if typeof(at) ~= "Vector3" then
	local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
	local root = (p.Character or p.CharacterAdded:Wait()):WaitForChild("HumanoidRootPart")
	at = root.Position + Vector3.new(6, -3, -8)
end
local before = workspace:FindFirstChild("FoeLine")
if before then before:Destroy() end
local row = Instance.new("Folder")
row.Name = "FoeLine"
row.Parent = workspace

local only = workspace:GetAttribute("FoesOnly")
only = type(only) == "string" and only ~= "" and only:split(",") or nil
local wide = workspace:GetAttribute("LineWide") or 8
local x, z, deep, n, plain = 0, 0, 0, 0, {}
for _, id in Codex.FOE_ORDER do
	local def = Enemies[id]
	if def.IsBoss or table.find(OLD, id) or (only and not table.find(only, id)) then continue end
	local model = ES.BuildRig(def, def.MaxHealth)
	local body = model.PrimaryPart
	if not body:FindFirstChild("VisualJoint") then table.insert(plain, id) end
	body.Anchored = true
	model:SetAttribute("EnemyId", id)
	local size = def.Size
	x += size.X / 2
	model:PivotTo(CFrame.new(at + Vector3.new(x, size.Y / 2, z)) * CFrame.Angles(0, math.pi, 0))
	x += size.X / 2 + 3
	deep = math.max(deep, size.Z)
	model.Parent = row
	n += 1
	if n % wide == 0 then
		x, z, deep = 0, z - deep - 5, 0
	end
end
workspace:SetAttribute("FoeLineDone", ("%d foes standing; without a mesh: %s"):format(n, #plain > 0 and table.concat(plain, ", ") or "none"))
