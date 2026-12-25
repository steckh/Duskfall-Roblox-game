--!strict
-- Pacts of the Deep (after Hades' Pact of Punishment)
-- Optional modifiers chosen in the Hub before a run, once a hero has reached
-- floor UNLOCK_FLOOR. Each pact adds Heat; every point of Heat raises the
-- run's Echo reward. The server applies them (EnemyService, RunManager, PactRules,
-- Hazards); the client only shows and picks them.

local Pacts = {}

Pacts.UNLOCK_FLOOR = 10
Pacts.ECHO_PER_HEAT = 0.2

export type Pact = { Id: string, Name: string, Desc: string, Heat: number, Icon: string }

Pacts.List = {
	{ Id = "Hardened", Name = "Hardened Foes", Desc = "Enemies have +40% health.", Heat = 1, Icon = "◆" },
	{ Id = "Sharpened", Name = "Sharpened Claws", Desc = "Enemies deal +30% damage.", Heat = 1, Icon = "⚔" },
	{ Id = "Restless", Name = "Restless Dead", Desc = "Enemies move 20% faster.", Heat = 1, Icon = "»" },
	{ Id = "Lean", Name = "Lean Purses", Desc = "Enemies drop 35% less gold.", Heat = 1, Icon = "◌" },
	{ Id = "Teeming", Name = "Teeming Dark", Desc = "Elites appear three times as often.", Heat = 2, Icon = "★" },
	{ Id = "Wrath", Name = "Wrathful Lords", Desc = "Bosses start the fight enraged.", Heat = 2, Icon = "☄" },
	{ Id = "Snuffed", Name = "Snuffed", Desc = "Your light is small, and every floor is dim.", Heat = 2, Icon = "●" },
	{ Id = "Haunted", Name = "Haunted", Desc = "A shade waits on the floor before each boss.", Heat = 1, Icon = "☠" },
	{ Id = "Purse", Name = "Bloodless Purse", Desc = "Foes drop no gold. Clear a room unhurt and it pays double.", Heat = 2, Icon = "♥" },
	{ Id = "Unquiet", Name = "The Unquiet Deep", Desc = "Every ordinary fight has a hazard in it.", Heat = 1, Icon = "▲" },
	{ Id = "HotGround", Name = "Hot Ground", Desc = "Fight in one spot for 3 seconds and it burns.", Heat = 2, Icon = "●" },
	{ Id = "Grudge", Name = "Blood Grudge", Desc = "Foes that see a friend die are faster for 4 seconds.", Heat = 2, Icon = "!" },
} :: { Pact }

Pacts.ById = {} :: { [string]: Pact }
for _, p in Pacts.List do Pacts.ById[p.Id] = p end

-- keep only known pact ids from untrusted input; returns a set and its Heat
function Pacts.sanitize(input: any): ({ [string]: boolean }, number)
	local set, heat = {}, 0
	if typeof(input) ~= "table" then return set, 0 end
	for _, id in input do
		local p = typeof(id) == "string" and Pacts.ById[id]
		if p and not set[id] then
			set[id] = true
			heat += p.Heat
		end
	end
	return set, heat
end

function Pacts.echoMult(heat: number): number
	return 1 + Pacts.ECHO_PER_HEAT * heat
end

return Pacts
