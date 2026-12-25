--!strict
-- News
-- What changed in each update: the text on the castle's notice board and on the
-- News page.
--
-- TO ADD AN UPDATE: put a new entry at the top with the next Number, and 3 to 6
-- short lines. It shows only once Released is true, so it can be written ahead
-- of time. (Anyone who digs through the game's files can read it early.)
-- Numbers only go up: each player's save holds the last one they were told about.

export type Entry = { Number: number, Date: string, Title: string, Released: boolean, Lines: { string } }

local News = {}

News.List = {
	{
		Number = 2, Date = "Soon", Title = "The Shades Rise", Released = false,
		Lines = {
			"Fallen heroes leave shades behind, and a shade puts up a fight.",
			"Some rooms have a new goal, not only foes to clear.",
			"Bounties: new tasks to take on every day.",
			"Badges for your first boss, the deep floors, the Nightmare and more.",
		},
	},
	{
		Number = 1, Date = "24 December 2026", Title = "An easier way in", Released = true,
		Lines = {
			"The first floors are easier: smaller fights, softer hits and more warning before a blow.",
			"Heroes differ more in health, damage, speed and armor. The bars on the hero screens show how.",
			"Going down a floor gives back 30% of your max health.",
			"A floor has one merchant at most.",
			"Every room must be cleared before the way down opens. The map shows how many are left.",
		},
	},
} :: { Entry }

-- the updates that are out, in the order they are listed
function News.released(): { Entry }
	local out = {}
	for _, e in News.List do
		if e.Released == true then table.insert(out, e) end
	end
	return out
end

-- the newest update that is out
function News.latest(): Entry?
	local best: Entry? = nil
	for _, e in News.released() do
		if not best or e.Number > best.Number then best = e end
	end
	return best
end

return News
