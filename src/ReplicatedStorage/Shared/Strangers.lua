--!strict
-- Strangers
-- The people you meet between fights: a room with one traveller in it, who has
-- two offers and says plainly what each costs and what it gives. A hero takes one
-- of them or walks on. Nothing here is a gamble: what the card says is what happens.
--
-- An offer is `cost` and `gain`, lists of effects that Server/StrangerService knows
-- how to do. `Strangers.words` writes the card from the same numbers, so the text
-- can't drift from what is done. Gold is in floor-one coins, raised with depth
-- like the merchant's prices.
--
-- TO ADD ONE: an entry in LIST with a body from Assets.Heroes, then a stance in
-- Client/HubLife if the plain one won't do. tools/qa/strangers.lua plays every offer.

export type Effect = {
	kind: string, -- gold | health | maxHealth | heal | boon | gear | weapon | rerolls | map | fight | fast | mod | favor | errand
	n: number?,
	field: string?, op: string?, floors: number?, text: string?, -- mod, favor
	task: string?, reward: Effect?, fail: Effect?,               -- errand
}
export type Deal = { Title: string, Cost: { Effect }, Gain: { Effect }, Done: string }
export type Stranger = {
	Id: string, Name: string, Body: string, Cloth: Color3, Color: Color3, Lines: { string }, Deals: { Deal }, Bye: string,
	Held: { any }?, -- { hand, Assets folder, name, size }
	Prop: string?,  -- something of theirs beside them, from Assets.Props
}

local Strangers = {}

local rgb = Color3.fromRGB
local RANK = { "Common", "Uncommon", "Rare", "Epic", "Legendary" }

Strangers.FROM = 2 -- the first floor they are met on
Strangers.HALF = 0.5 -- the health an oath asks for at the end of a fight

Strangers.LIST = {
	{
		Id = "Mapmaker", Name = "The Mapmaker", Body = "Ranger_F", Cloth = rgb(128, 104, 66), Color = rgb(150, 214, 170), Prop = "Crate",
		Held = { "LeftHand", "Gear", "Tome", 0.95 },
		Lines = {
			"Don't step on the ink. I have drawn this floor four times, and it was only honest once.",
			"You walk loudly. Good. It keeps my lines straight when I know where the noise is.",
		},
		Deals = {
			{ Title = "Buy the map", Cost = { { kind = "gold", n = 35 } }, Gain = { { kind = "map" } }, Done = "Every room of this floor is on your map." },
			{ Title = "Carry her oil", Cost = { { kind = "favor", field = "MoveSpeedMult", op = "x", n = 0.92, floors = 2, text = "8% slower on your feet" } },
				Gain = { { kind = "gold", n = 110 } }, Done = "The flask is heavier than it looks." },
		},
		Bye = "Mind the corners.",
	},
	{
		Id = "Tallyman", Name = "The Tallyman", Body = "Gunslinger", Cloth = rgb(86, 72, 48), Color = rgb(246, 196, 98), Prop = "Barrel",
		Held = { "RightHand", "Props", "LootSack", 1.5 },
		Lines = {
			"Everybody down here owes somebody. I just write it down.",
			"I don't chase debts, friend. The stairs only go one way. I wait.",
		},
		Deals = {
			{ Title = "Take a loan", Cost = { { kind = "favor", field = "GoldMult", op = "x", n = 0.5, floors = 3, text = "Foes drop half the gold for you" } },
				Gain = { { kind = "gold", n = 200 } }, Done = "He writes your name very neatly." },
			{ Title = "Pay a dead man's debt", Cost = { { kind = "gold", n = 110 } }, Gain = { { kind = "gear", n = 3 } }, Done = "He crosses out a line and hands you what was pawned." },
		},
		Bye = "It keeps. Everything keeps.",
	},
	{
		Id = "Oathkeeper", Name = "The Oathkeeper", Body = "Warrior", Cloth = rgb(66, 84, 122), Color = rgb(150, 190, 255),
		Held = { "RightHand", "Gear", "Sword", 3.4 },
		Lines = {
			"I swore to hold this door. Nobody told me when to stop.",
			"Words are cheap up there. Down here they weigh something.",
		},
		Deals = {
			{ Title = "Swear to stand tall", Cost = {}, Gain = { { kind = "errand", task = "tall", n = 3, floors = 2,
				reward = { kind = "boon", n = 4 }, fail = { kind = "maxHealth", n = 0.06 } } }, Done = "Then stand." },
			{ Title = "Swear on your blade", Cost = {}, Gain = { { kind = "errand", task = "kills", n = 35, floors = 2, reward = { kind = "boon", n = 3 } } }, Done = "I will count with you." },
		},
		Bye = "No shame in it. Most oaths outlive the one who swore.",
	},
	{
		Id = "Fasting", Name = "The Fasting Sister", Body = "Frostweaver_F", Cloth = rgb(150, 142, 128), Color = rgb(190, 225, 245), Prop = "LogSeat",
		Lines = {
			"Sit. No, I have nothing to eat. That is rather the point.",
			"Forty days. The hunger leaves on the third, and something else moves in.",
		},
		Deals = {
			{ Title = "Fast with her", Cost = { { kind = "fast" } }, Gain = { { kind = "boon", n = 3 } }, Done = "It is quiet, on the other side of hunger." },
			{ Title = "Take her share", Cost = { { kind = "gold", n = 45 } }, Gain = { { kind = "heal", n = 0.4 } }, Done = "She watches you eat, and smiles." },
		},
		Bye = "Go gently. Or go hungry.",
	},
	{
		Id = "Temperer", Name = "The Temperer", Body = "Berserker", Cloth = rgb(98, 58, 40), Color = rgb(255, 150, 84), Prop = "Barrel",
		Held = { "RightHand", "Gear", "Mace", 2.6 },
		Lines = {
			"The Smith upstairs taught me everything. Then I taught myself the rest, and he asked me to leave.",
			"Show me that edge. Hm. Did you cut bread with it?",
		},
		Deals = {
			{ Title = "Have your weapon tempered", Cost = { { kind = "gold", n = 120 } },
				Gain = { { kind = "mod", field = "DamageMult", op = "x", n = 1.07, text = "+7% damage" } }, Done = "It sings a little higher now." },
			{ Title = "Buy what's under the cloth", Cost = { { kind = "gold", n = 165 } }, Gain = { { kind = "weapon", n = 1 } }, Done = "Don't tell him where you got it." },
		},
		Bye = "Come back when it breaks.",
	},
	{
		Id = "Leech", Name = "The Leech Doctor", Body = "Mage", Cloth = rgb(92, 34, 38), Color = rgb(214, 74, 90), Prop = "Crate",
		Held = { "LeftHand", "Gear", "Tome", 0.95 },
		Lines = {
			"You have too much blood. Everyone does. It is the first thing they let me fix.",
			"This will not hurt. That is not a promise, it is a habit of speech.",
		},
		Deals = {
			{ Title = "Let him bleed you", Cost = { { kind = "health", n = 0.35 } },
				Gain = { { kind = "mod", field = "MaxHealthMult", op = "x", n = 1.08, text = "+8% max health" } }, Done = "What grows back is stronger." },
			{ Title = "Let him quicken you", Cost = { { kind = "maxHealth", n = 0.1 } },
				Gain = { { kind = "mod", field = "AbilityCooldownMult", op = "x", n = 0.86, text = "Your skills return 14% sooner" } }, Done = "Your heart runs like a rabbit's." },
		},
		Bye = "Keep it, then. It is only yours.",
	},
	{
		Id = "Prisoner", Name = "The Prisoner", Body = "Assassin", Cloth = rgb(112, 100, 86), Color = rgb(176, 142, 255),
		Lines = {
			"Quietly! They went to fetch the others. Cut the rope and I'll show you where they keep it all.",
			"Ten years I robbed the dead, and it's the living who tie me up.",
		},
		Deals = {
			{ Title = "Cut the rope", Cost = { { kind = "fight" } }, Gain = { { kind = "gear", n = 3 }, { kind = "boon", n = 3 }, { kind = "gold", n = 60 } }, Done = "They heard that." },
			{ Title = "Take the purse", Cost = {}, Gain = { { kind = "gold", n = 75 } }, Done = "The look on that face will stay with you." },
		},
		Bye = "Wait. Wait! Fine. Somebody will come.",
	},
	{
		Id = "Candlemaker", Name = "The Candlemaker", Body = "Lamplighter_F", Cloth = rgb(140, 112, 62), Color = rgb(255, 206, 120), Prop = "Crate",
		Held = { "RightHand", "Props", "Lantern", 1.3 },
		Lines = {
			"Every one of these burned for somebody. I only pour them again.",
			"The Dusk can't abide the smell. Neither can I, if I'm honest.",
		},
		Deals = {
			{ Title = "A candle for your back", Cost = { { kind = "gold", n = 70 } },
				Gain = { { kind = "favor", field = "DamageReductionPct", op = "+", n = 0.12, floors = 3, text = "You take 12% less damage" } }, Done = "It burns with no smoke at all." },
			{ Title = "A candle for your feet", Cost = { { kind = "gold", n = 40 } },
				Gain = { { kind = "favor", field = "MoveSpeedMult", op = "x", n = 1.1, floors = 3, text = "10% faster on your feet" } }, Done = "Follow it. It knows the way down." },
		},
		Bye = "Stay where it's lit.",
	},
	{
		Id = "Broker", Name = "The Dusk Broker", Body = "Hollow", Cloth = rgb(58, 44, 84), Color = rgb(150, 110, 220),
		Lines = {
			"It asked me what I could spare. You would be surprised what a person can spare.",
			"I speak for the dark. It pays promptly and it never haggles.",
		},
		Deals = {
			{ Title = "Sell it a year", Cost = { { kind = "maxHealth", n = 0.08 } }, Gain = { { kind = "gold", n = 180 } }, Done = "You won't miss it. That is how it works." },
			{ Title = "Let a little of it in", Cost = { { kind = "maxHealth", n = 0.12 } },
				Gain = { { kind = "mod", field = "DamageMult", op = "x", n = 1.12, text = "+12% damage" } }, Done = "It likes you." },
		},
		Bye = "It can wait. It is very good at waiting.",
	},
	{
		Id = "Gravekeeper", Name = "The Gravekeeper", Body = "Reaper_F", Cloth = rgb(74, 92, 82), Color = rgb(170, 200, 190), Prop = "LogSeat",
		Held = { "RightHand", "Props", "Lantern", 1.3 },
		Lines = {
			"They don't stay down unless somebody asks them properly.",
			"I had a brother who went looking for the bottom. I keep a place for him, just there.",
		},
		Deals = {
			{ Title = "Help her lay them to rest", Cost = {}, Gain = { { kind = "errand", task = "kills", n = 45, floors = 2, reward = { kind = "gear", n = 4 } } }, Done = "Send them to me." },
			{ Title = "Buy a dead man's cards", Cost = { { kind = "gold", n = 60 } }, Gain = { { kind = "rerolls", n = 2 } }, Done = "He always said the next hand would be better." },
		},
		Bye = "I'll be here. Everyone comes by in the end.",
	},
} :: { Stranger }

Strangers.ById = {} :: { [string]: Stranger }
for _, s in Strangers.LIST do Strangers.ById[s.Id] = s end

-- who stands on this floor of this seed: each of them once before anyone comes again
function Strangers.pick(seed: number, floor: number): Stranger
	local dice = Random.new(seed % 2147483647 + 977)
	local order = table.clone(Strangers.LIST)
	for i = #order, 2, -1 do
		local j = dice:NextInteger(1, i)
		order[i], order[j] = order[j], order[i]
	end
	return order[(floor - 1) % #order + 1]
end

local function pct(n: number): number
	return math.floor(n * 100 + 0.5)
end

local TASK = {
	kills = "Fell %d foes",
	tall = "Win %d fights with half your health or more left",
}
function Strangers.task(e: any, floor: number): string
	return (TASK[e.task] .. " by the end of floor %d"):format(e.n, floor + (e.floors or 1) - 1)
end

-- one effect as the card says it. `gold` turns floor-one coins into this floor's.
-- (A promise: what has to be done. What it pays is its `reward`.)
function Strangers.words(e: Effect, floor: number, gold: (number) -> number): string
	local n = e.n or 0
	local k = e.kind
	if k == "gold" then return ("%d gold"):format(gold(n))
	elseif k == "health" then return ("%d%% of your health, now"):format(pct(n))
	elseif k == "maxHealth" then return ("%d%% of your max health"):format(pct(n))
	elseif k == "heal" then return ("Heals %d%% of your health"):format(pct(n))
	elseif k == "boon" then return (n >= 4 and "An %s boon" or "A %s boon"):format(RANK[n])
	elseif k == "gear" then return (n >= 4 and "An %s piece of gear" or "A %s piece of gear"):format(RANK[n]) .. ", yours to keep"
	elseif k == "weapon" then return "A weapon for your hero, a rank above this floor's"
	elseif k == "rerolls" then return ("%d more boon rerolls"):format(n)
	elseif k == "map" then return "Every room of this floor on your map"
	elseif k == "fight" then return "A fight: their captors come back"
	elseif k == "fast" then return "No healing on the next stair down"
	elseif k == "mod" then return (e.text or "") .. ", for the whole run"
	elseif k == "favor" then return ("%s, through floor %d"):format(e.text or "", floor + (e.floors or 1) - 1)
	elseif k == "errand" then
		return Strangers.task(e, floor) .. (e.fail and (". Break it, and it costs you %s"):format(Strangers.words(e.fail, floor, gold)) or "")
	end
	return ""
end

return Strangers
