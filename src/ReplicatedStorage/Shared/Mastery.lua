--!strict
-- Mastery
-- How well a hero's player knows each kind of weapon, by foes felled with it.
-- Looks only: a rank opens shines (Shared/Cosmetics, kind "Shine"), worn on
-- weapons of the kinds that have reached it. It never changes a number in a
-- fight. The server half, Server/MasteryService, does the counting.

local Mastery = {}

Mastery.ORDER = { "Sword", "Axe", "Mace", "Spear", "Dagger", "Scythe", "Claw", "Bow", "Crossbow", "Gun", "Staff", "Wand", "Tome", "Lantern" }
Mastery.NAME = {
	Sword = "Swords", Axe = "Axes", Mace = "Maces", Spear = "Spears", Dagger = "Daggers", Scythe = "Scythes", Claw = "Claws", Bow = "Bows",
	Crossbow = "Crossbows", Gun = "Guns", Staff = "Staves", Wand = "Wands", Tome = "Tomes", Lantern = "Lanterns",
}
Mastery.RANKS = {
	{ Name = "Practised", Kills = 150, Color = Color3.fromRGB(196, 214, 236) },
	{ Name = "Adept", Kills = 600, Color = Color3.fromRGB(255, 150, 70) },
	{ Name = "Master", Kills = 2500, Color = Color3.fromRGB(255, 206, 96) },
}
Mastery.BOSS = 10 -- foes a boss counts for

function Mastery.rank(kills: number?): number
	local n = 0
	for i, r in Mastery.RANKS do
		if (kills or 0) >= r.Kills then n = i end
	end
	return n
end

-- the best rank with any kind
function Mastery.best(book: any): number
	local n = 0
	if type(book) == "table" then
		for _, family in Mastery.ORDER do n = math.max(n, Mastery.rank(tonumber(book[family]))) end
	end
	return n
end

-- the ranks as one word for a character attribute, "Sword2,Bow1", and back
function Mastery.pack(book: any): string
	local out = {}
	if type(book) == "table" then
		for _, family in Mastery.ORDER do
			local r = Mastery.rank(tonumber(book[family]))
			if r > 0 then table.insert(out, family .. r) end
		end
	end
	return table.concat(out, ",")
end
function Mastery.read(packed: any, family: string): number
	if type(packed) ~= "string" then return 0 end
	return tonumber(("," .. packed .. ","):match("," .. family .. "(%d),")) or 0
end

return Mastery
