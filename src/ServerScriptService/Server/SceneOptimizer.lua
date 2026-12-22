--!strict
-- SceneOptimizer
-- Makes a built scene (the Hub, each dungeon floor) cheaper to simulate and
-- draw, without changing how it looks or plays:
--  * CanTouch off everywhere: nothing in the game uses Touched; the room,
--    exit-door and interact checks all go by distance.
--  * CanQuery off on parts you can walk through, so raycasts (line of sight,
--    the camera) pass through decor the same way bodies do.
--  * No shadows from small, see-through or glowing parts. Characters keep theirs.
--  * No shadow-casting lights (the priciest thing on phones).
-- It also tags the scene "PerfScene" so the client's PerfController switches
-- its lights and effects on only near the camera.
-- Run it before parenting a new scene to workspace when you can: changing
-- properties then costs no replication.

local CollectionService = game:GetService("CollectionService")

local SceneOptimizer = {}

export type Stats = { touch: number, query: number, shadow: number }

function SceneOptimizer.optimize(root: Instance, yieldEvery: number?): Stats
	local stats = { touch = 0, query = 0, shadow = 0 }
	-- whether a parent is a character. Asked once per parent: a floor is one flat
	-- model of thousands of parts, and searching all of it again for every part
	-- cost more than the rest of this pass put together
	local isBody: { [Instance]: boolean } = {}
	local function onBody(d: Instance): boolean
		local parent = d.Parent
		if not parent then return false end
		local known = isBody[parent]
		if known == nil then
			known = parent:FindFirstChildOfClass("Humanoid") ~= nil
			isBody[parent] = known
		end
		return known
	end
	for i, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			if d.CanTouch then d.CanTouch = false; stats.touch += 1 end
			if not d.CanCollide and d.CanQuery and not d:IsA("SpawnLocation") then
				d.CanQuery = false; stats.query += 1
			end
			if d.CastShadow and not onBody(d) then
				local big = math.max(d.Size.X, d.Size.Y, d.Size.Z)
				if big < 3 or d.Transparency > 0.5 or d.Material == Enum.Material.Neon
					or (not d.CanCollide and big < 8) then
					d.CastShadow = false; stats.shadow += 1
				end
			end
		elseif d:IsA("Light") and d.Shadows then
			d.Shadows = false
		end
		if yieldEvery and i % yieldEvery == 0 then
			task.wait()
			table.clear(isBody) -- the scene may have changed meanwhile
		end
	end
	CollectionService:AddTag(root, "PerfScene")
	return stats
end

return SceneOptimizer
