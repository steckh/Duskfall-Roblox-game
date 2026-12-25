--!strict
-- Badges
-- The Roblox badges a hero can earn. Server/BadgeAwards decides who gets them.
--
-- SETUP (docs/BADGES.md has the names, texts and picture ideas):
--   1. Create the badge on the Creator Dashboard, in this experience.
--   2. Copy its asset ID and paste it below in place of the 0.
-- A badge whose Id is 0 is never sent to Roblox. The game remembers who earned
-- it meanwhile, and they get it the next time they join after the Id is in.
-- Keys are written into saves: never rename one or use it for something else.

export type Badge = {
	Key: string, Name: string, Description: string, Id: number,
	Floor: number?, -- clearing this floor earns it
}

local Badges = {}

Badges.List = {
	{ Key = "FirstRun", Id = 0, Name = "First Descent", Description = "Finish your first run. Falling counts." },
	{ Key = "FirstBoss", Id = 0, Name = "Bossbreaker", Description = "Beat your first boss." },
	{ Key = "Floor10", Id = 0, Name = "Ten Floors Down", Description = "Clear floor 10.", Floor = 10 },
	{ Key = "Floor20", Id = 0, Name = "Twenty Floors Down", Description = "Clear floor 20.", Floor = 20 },
	{ Key = "Nightmare", Id = 0, Name = "The Dawn", Description = "Beat the Nightmare on floor 30 and win the run." },
	{ Key = "Prestige", Id = 0, Name = "Marked", Description = "Give up a run for your first prestige rank." },
	{ Key = "PartyWin", Id = 0, Name = "Dawn Together", Description = "Win a run with two or more heroes in it when the Nightmare falls." },
} :: { Badge }

Badges.ByKey = {} :: { [string]: Badge }
for _, b in Badges.List do Badges.ByKey[b.Key] = b end

return Badges
