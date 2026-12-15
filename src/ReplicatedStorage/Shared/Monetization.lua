--!strict
-- Monetization
-- Configures which hero classes are unlocked with ROBUX (via Game Passes) instead
-- of Echoes. A gated class can ONLY be obtained by owning its Game Pass.
--
-- SETUP (you must do this in the Roblox Creator Dashboard):
--   1. Open your experience on create.roblox.com -> Associated Items -> Passes.
--   2. Create a Game Pass for each gated hero, set its Robux price, and publish it.
--   3. Copy each Game Pass ID (a number) and paste it below, replacing the 0.
-- Until a real ID is filled in (non-zero), that class stays locked and the buy
-- button does nothing useful. Purchase prompts only work in a PUBLISHED experience
-- (not in Studio), so test Robux unlocks after publishing.

local Monetization = {}

-- classId -> Game Pass ID (replace each 0 with your real Game Pass ID)
Monetization.ClassGamePass = {
	Reaper = 0,      -- TODO: paste the Reaper Game Pass ID
	Tempest = 0,     -- TODO: paste the Tempest Game Pass ID
	Gunslinger = 0,  -- TODO: paste the Gunslinger Game Pass ID
}

function Monetization.isGated(classId: string): boolean
	return Monetization.ClassGamePass[classId] ~= nil
end

function Monetization.gamePassId(classId: string): number?
	return Monetization.ClassGamePass[classId]
end

-- a list of {classId, passId} for all configured gated classes
function Monetization.allGated(): { { classId: string, passId: number } }
	local out = {}
	for classId, passId in Monetization.ClassGamePass do
		table.insert(out, { classId = classId, passId = passId })
	end
	return out
end

return Monetization
