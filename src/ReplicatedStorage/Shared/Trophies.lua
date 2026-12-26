--!strict
-- Trophies
-- Small likenesses of the bosses a hero has beaten, for the shelf that stands
-- in the castle and in every lair. Each boss has three, one after the other:
-- carved in stone, painted, cast in gold. Beating the boss often enough lets a
-- hero order one; Echoes pay for it. They are only to look at.
--
-- profile.Trophies = { [enemyId] = grade }. The same is put on the player as an
-- attribute (pack/unpack below), so everyone in the server can look at it.

export type Grade = { Name: string, Did: string, Cost: number, Kills: number, Color: Color3 }

local Trophies = {}

Trophies.ATTRIBUTE = "Trophies"
Trophies.TAG = "DuskTrophyShelf"

-- in the order of the shelf: the front step holds the first FRONT of them
Trophies.ORDER = { "Boss_SlimeKing", "Boss_BoneLord", "Boss_SpiderQueen", "Boss_BruteChieftain", "Boss_Archmage", "Boss_Lich",
	"Boss_DuskWyrm", "Boss_Titan", "Boss_Nightmare", "Boss_Foreman", "Boss_Tide" }
Trophies.FRONT = 6

Trophies.GRADES = {
	{ Name = "Stone", Did = "carved in stone", Cost = 150, Kills = 1, Color = Color3.fromRGB(176, 176, 184) },
	{ Name = "Painted", Did = "painted", Cost = 500, Kills = 3, Color = Color3.fromRGB(110, 200, 255) },
	{ Name = "Gold", Did = "cast in gold", Cost = 1500, Kills = 8, Color = Color3.fromRGB(255, 205, 96) },
} :: { Grade }

local known: { [string]: boolean } = {}
for _, id in Trophies.ORDER do known[id] = true end
function Trophies.isBoss(id: any): boolean return type(id) == "string" and known[id] == true end

-- the shelf, from its middle on the floor; its face looks along -Z
Trophies.SIZE = Vector3.new(14, 4.2, 3.6)
Trophies.STEP = Vector2.new(2, 4.2) -- how high the front and the back step stand

-- where the i-th trophy's feet go
function Trophies.spot(i: number): CFrame
	local front = i <= Trophies.FRONT
	local n = front and Trophies.FRONT or #Trophies.ORDER - Trophies.FRONT
	local k = front and i or i - Trophies.FRONT
	-- (seen from the front, the first stands on the left)
	return CFrame.new(((n + 1) / 2 - k) * 2.25, front and Trophies.STEP.X or Trophies.STEP.Y, front and -0.9 or 0.9)
end

-- what a hero may order next for a boss: the grade, or nil and why not
function Trophies.nextFor(grade: number, kills: number): (number?, string?)
	local g = grade + 1
	local def = Trophies.GRADES[g]
	if not def then return nil, "Finished" end
	if kills < def.Kills then
		return nil, kills == 0 and "Not beaten yet" or ("Beaten %d of %d times"):format(kills, def.Kills)
	end
	return g, nil
end

function Trophies.pack(book: any): string
	local parts = {}
	for _, id in Trophies.ORDER do
		local g = type(book) == "table" and tonumber(book[id]) or 0
		table.insert(parts, tostring(math.clamp(math.floor(g :: number), 0, #Trophies.GRADES)))
	end
	return table.concat(parts)
end

function Trophies.unpack(s: any): { [string]: number }
	local out = {}
	if type(s) ~= "string" then return out end
	for i, id in Trophies.ORDER do
		out[id] = math.clamp(tonumber(s:sub(i, i)) or 0, 0, #Trophies.GRADES)
	end
	return out
end

return Trophies
