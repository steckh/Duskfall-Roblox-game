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
		Number = 7, Date = "January 2027", Title = "The Book of Feats", Released = false,
		Lines = {
			"Feats: 38 hard or odd things to do once, each with a title to wear behind your name. Look in the Codex.",
			"The Codex remembers your last 20 runs: how deep, with what, and who stopped you.",
			"Holding attack now lands every swing. About half of them used to be lost.",
			"Signals work in the castle too, beside the Party button.",
			"Bosses fight as they were meant to: their bolts fly true, the Nightmare vanishes, and past floor 40 they stay strong.",
		},
	},
	{
		Number = 6, Date = "January 2027", Title = "Below the Nightmare", Released = false,
		Lines = {
			"Past floor 30 lie the Drowned Works: water that rises, six foes that swim in it, and two bosses, the Foreman and the Tide Below.",
			"The Weekly Descent: one dungeon and one strange rule for everyone, with a board of its own.",
			"The Boss Rush: eight bosses in a row, against the clock.",
			"Every boss has a second half now: hurt one badly and its hall turns on you. Webs, black ice, lava, falling rock.",
			"New faces in the castle: an Archivist, an Old Delver and a Yard Master, with something to say about your last run.",
			"Weapon mastery: use a kind of weapon to earn a shine for it. Looks only; see the Codex and the Wardrobe.",
			"Foes fight together: shields cover archers, a drummer drives his gang. Fell the leader and the rest falter.",
			"The practice yard: straw dummies, foes when you call them, and three minutes with any hero you don't own yet.",
			"Trophies: have the bosses you beat carved in stone, painted or cast in gold, for a shelf everyone can look at.",
		},
	},
	{
		Number = 5, Date = "January 2027", Title = "Bonds", Released = false,
		Lines = {
			"Boons that only work with friends: share healing, strike together, stand back to back.",
			"Two heroes' skills can combine. Fire on ice, steel in a storm: nine of them to find.",
			"Point things out with signals, wave, cheer or bow, and earn titles with the friends you fight beside.",
			"An eleventh hero, the Hollow: feed what is inside them, then let it out.",
			"Strangers in the dungeon: ten travellers, each with two offers. You always see the price and the prize first.",
		},
	},
	{
		Number = 4, Date = "January 2027", Title = "The Dark Stair", Released = false,
		Lines = {
			"From floor 3, some floors have a second stair. The dark one is harder, with better gear and one more treasure room.",
			"Some rooms fight back: falling rock, powder kegs, runaway carts, thin ice, lava. Lead the foes into it.",
			"Five new Pacts that change how you play, from Hot Ground to a purse for the unhurt.",
			"A tenth hero, the Lamplighter: swing a lantern on a chain, and plant lamps that help friends and hinder foes.",
		},
	},
	{
		Number = 3, Date = "December 2026", Title = "Camps and Raids", Released = true,
		Lines = {
			"Sleep at a floor's campfire to heal. Monsters may find you, so keep your weapon close.",
			"From floor 4, raid another hero's camp for its ember. Someone may come for yours.",
			"100 new weapons, each with an aura of its own.",
			"32 new foes. Every depth now has its own cast, with its own tricks.",
		},
	},
	{
		Number = 2, Date = "December 2026", Title = "The Shades Rise", Released = true,
		Lines = {
			"Fall on floor 4 or deeper and your shade waits there. Beat it to win back gold and gear.",
			"From floor 3, some rooms have a goal: keep a lamp lit, break nests, catch a thief, or let sleeping foes lie.",
			"Friends' shades can turn up too, with the moves of the hero they played.",
			"Bounties: three goals a day and one a week, paid in Echoes.",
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
