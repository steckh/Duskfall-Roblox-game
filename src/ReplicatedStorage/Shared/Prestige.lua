--!strict
-- Prestige
-- Give a run up at a rest site (or at the dawn) for something that lasts. Each
-- hero has their own rank, up to MAX. A rank costs only the run: gear, Echoes,
-- Soul Shards and everything bought stay. In return the hero picks one Mark,
-- and the run still pays its Echoes. Each rank asks for a deeper floor than
-- the last (10, 20, then 30), so the first camp can't be farmed, and every
-- rank toughens that hero's foes a little.
-- Saved as profile.Prestige[classId] = { Rank = n, Marks = { Might = n, ... } }.

export type Mark = { Id: string, Name: string, Text: string, Icon: string, Per: number }

local Prestige = {}

Prestige.MAX = 10
Prestige.DEEPEST = 30 -- no rank asks for more than this
-- about 3% tougher a rank: half in health, half in damage
Prestige.FOE_HEALTH = 0.015
Prestige.FOE_DAMAGE = 0.015

Prestige.Marks = {
	{ Id = "Might", Name = "Mark of Might", Text = "+2% damage", Icon = "sword", Per = 0.02 },
	{ Id = "Vigor", Name = "Mark of Vigor", Text = "+2% max health", Icon = "heart", Per = 0.02 },
	{ Id = "Echo", Name = "Mark of Echoes", Text = "+5% Echoes from this hero's runs", Icon = "coin", Per = 0.05 },
} :: { Mark }

Prestige.ById = {} :: { [string]: Mark }
for _, m in Prestige.Marks do Prestige.ById[m.Id] = m end

-- the floor that must be cleared to earn `rank`
function Prestige.floorFor(rank: number): number
	return math.min(Prestige.DEEPEST, rank * 10)
end

-- a hero's rank and marks, safe for profiles from before prestige existed
function Prestige.of(all: any, classId: string): (number, { [string]: number })
	local p = type(all) == "table" and all[classId]
	if type(p) ~= "table" then return 0, {} end
	return math.clamp(p.Rank or 0, 0, Prestige.MAX), type(p.Marks) == "table" and p.Marks or {}
end

-- a hero's Echo multiplier from their marks
function Prestige.echoMult(all: any, classId: string): number
	local _, marks = Prestige.of(all, classId)
	return 1 + Prestige.ById.Echo.Per * (marks.Echo or 0)
end

return Prestige
