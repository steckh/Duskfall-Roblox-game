--!strict
-- Bonds
-- What a party can do together (Server/BondService makes it happen):
--   bond boons   offered only in a party, one a hero a run. Each ties its owner
--                to a friend; they are ordinary boons otherwise (Shared/Upgrades)
--   combos       two heroes' abilities landing on the same foe do something extra
--   signals      a word at a place ("look here") or a gesture

local Bonds = {}

Bonds.COLOR = Color3.fromRGB(255, 170, 120)

-- a bond may be among the choices from the second boon on, this often
Bonds.FROM_BOON = 2
Bonds.CHANCE = 0.5

Bonds.TUNE = {
	flame = { Burn = 0.1, Time = 4 },                         -- chance to burn, how long the crit waits
	tether = { Reach = 16, Guard = 0.12 },
	breath = { Damage = 1.3, Time = 10 },
	hunt = { Window = 3, Bonus = 0.12 },
	relay = { Shave = 1.5, Wait = 2 },                        -- seconds off, and between two of them
	oath = { Below = 0.3, Ward = 0.15, Time = 6, Wait = 25 },
}
local T = Bonds.TUNE

export type Bond = { Id: string, Name: string, Icon: string, Desc: string, Apply: ((any) -> ())? }
Bonds.List = {
	{ Id = "SharedFlame", Name = "Shared Flame", Icon = "flame",
		Desc = ("+%d%% chance to burn on hit. When one of you burns a foe, the other's next hit on it always crits."):format(T.flame.Burn * 100),
		Apply = function(r) r.Modifiers.BurnChance = (r.Modifiers.BurnChance or 0) + T.flame.Burn end },
	{ Id = "Tether", Name = "Tether", Icon = "ward",
		Desc = ("Stay within %d studs of each other and you both take %d%% less damage."):format(T.tether.Reach, T.tether.Guard * 100) },
	{ Id = "LastBreath", Name = "Last Breath", Icon = "hourglass",
		Desc = ("When your friend falls, your abilities are ready at once and you deal %d%% more damage for %d seconds."):format((T.breath.Damage - 1) * 100 + 0.5, T.breath.Time) },
	{ Id = "HuntingPair", Name = "Hunting Pair", Icon = "target",
		Desc = ("A foe you have both just hit takes %d%% more damage from the two of you."):format(T.hunt.Bonus * 100) },
	{ Id = "Relay", Name = "Relay", Icon = "bolt",
		Desc = ("When one of you uses an ability, the other's come back %.1f seconds sooner."):format(T.relay.Shave) },
	{ Id = "BloodOath", Name = "Blood Oath", Icon = "drop",
		Desc = ("When either of you drops below %d%% health, you both gain a ward worth %d%% health. Every %d seconds at most."):format(T.oath.Below * 100, T.oath.Ward * 100, T.oath.Wait) },
} :: { Bond }

Bonds.ById = {} :: { [string]: Bond }
for _, b in Bonds.List do Bonds.ById[b.Id] = b end

-- the bond among a run's boons
function Bonds.held(stacks: { [string]: number }?): string?
	if not stacks then return nil end
	for _, b in Bonds.List do
		if (stacks[b.Id] or 0) > 0 then return b.Id end
	end
	return nil
end

-- ===== combined abilities =====

-- what each ability is made of (Shared/Abilities, Shared/PathAbilities). One that
-- isn't here, or never hurts anything itself, takes no part
Bonds.ELEMENT = {} :: { [string]: string }
for element, ids in {
	fire = { "Meteor", "Hellgate", "OilAndSpark", "EveryFlame", "Dynamite", "CarpetBomb", "Minefield" },
	frost = { "FrostNova", "IceLance", "Blizzard", "IceArmor", "Avalanche", "IceGolem" },
	storm = { "Thunderstorm", "BallLightning", "EyeOfTheStorm", "StaticField", "Thunderfall" },
	steel = { "Whirlwind", "Dash", "Shadowstep", "ThousandCuts", "SwordRain", "Execution", "Carnage", "Riposte", "PerfectLunge", "BladeDance",
		"GrimCleave", "DeathMark", "HeartPiercer", "ArrowStorm", "DeadMansHand", "HighNoon", "WraithForm", "PhantomBlades", "LetItOut", "Maul" },
	force = { "Leap", "ShieldCharge", "Bulwark", "WarCry", "Fissure", "Worldbreaker", "GaleBurst", "Cyclone", "Singularity", "WildHunt", "OffTheChain" },
	poison = { "PoisonFlask", "ToxicBloom" },
	dark = { "SoulHarvest", "SoulDrain", "Doom", "Hex", "Nightfall", "SnuffOut", "LightsOut", "BoneColossus",
		"Leash", "BlackGround", "Scatter", "ManyMouths" },
	light = { "Waylight", "HolyLight", "Consecration", "Sanctuary", "GreatBeacon", "Lampguard" },
} :: { [string]: { string } } do
	for _, id in ids do Bonds.ELEMENT[id] = element end
end

Bonds.WINDOW = 3        -- the second must land this soon after the first
Bonds.AGAIN = 3         -- a foe can be part of another this much later
Bonds.AREA_AGAIN = 1    -- and a run sees one blast of a kind this often

-- kind: "blast" hurts everything near for a share of the hit, "strike" the foe
-- itself, "chain" jumps on, "burn" sets everything near alight, "mark" lays them open
export type Combo = { Id: string, Word: string, Kind: string, Share: number, Radius: number, Color: Color3, Text: string }
local function combo(id: string, word: string, kind: string, share: number, radius: number, color: Color3, text: string): Combo
	return { Id = id, Word = word, Kind = kind, Share = share, Radius = radius, Color = color, Text = text }
end
local rgb = Color3.fromRGB
Bonds.COMBOS = {
	Shatter = combo("Shatter", "SHATTER", "blast", 0.6, 9, rgb(150, 220, 255), "Fire on ice: the frozen foe bursts and its shards hit everything near."),
	Splinter = combo("Splinter", "SPLINTER", "strike", 0.6, 0, rgb(190, 235, 255), "A blade or a blow on ice breaks it for a second, harder hit."),
	LiveBlade = combo("LiveBlade", "LIVE BLADE", "chain", 1, 0, rgb(170, 200, 255), "Steel in a storm carries the lightning on to three more foes."),
	Overload = combo("Overload", "OVERLOAD", "blast", 0.5, 10, rgb(255, 190, 90), "Fire and lightning blow up together."),
	Flashpoint = combo("Flashpoint", "FLASHPOINT", "blast", 0.7, 9, rgb(190, 230, 80), "Fire lights the poison in the air."),
	Firestorm = combo("Firestorm", "FIRESTORM", "burn", 0.8, 11, rgb(255, 130, 50), "A great blow fans the flames over everything near."),
	Conduct = combo("Conduct", "CONDUCT", "chain", 1, 0, rgb(140, 225, 255), "Lightning runs through ice to three more foes."),
	Eclipse = combo("Eclipse", "ECLIPSE", "mark", 0.2, 10, rgb(210, 170, 255), "Light and dark meet: foes near take 20% more damage for 5 seconds."),
	OpenVein = combo("OpenVein", "OPEN VEIN", "strike", 0.5, 0, rgb(130, 220, 90), "Steel drives the poison deep."),
} :: { [string]: Combo }
local PAIRS: { [string]: string } = {
	["fire+frost"] = "Shatter", ["frost+steel"] = "Splinter", ["force+frost"] = "Splinter", ["steel+storm"] = "LiveBlade", ["fire+storm"] = "Overload",
	["fire+poison"] = "Flashpoint", ["fire+force"] = "Firestorm", ["frost+storm"] = "Conduct", ["dark+light"] = "Eclipse", ["poison+steel"] = "OpenVein",
}
function Bonds.combine(a: string, b: string): Combo?
	local id = PAIRS[a < b and a .. "+" .. b or b .. "+" .. a]
	return id and Bonds.COMBOS[id] or nil
end

-- ===== friends =====

-- What two heroes have done in one run together is counted for both (saved with
-- the profile, by the friend's id): bosses beaten and descents won. The highest
-- title stands by both names while they are in a party.
export type Title = { Id: string, Name: string, Bosses: number?, Wins: number? }
Bonds.TITLES = { -- the lowest first
	{ Id = "Sworn", Name = "Sworn", Bosses = 10 },
	{ Id = "Oathbound", Name = "Oathbound", Bosses = 30 },
	{ Id = "Inseparable", Name = "Inseparable", Wins = 10 },
} :: { Title }
Bonds.FRIENDS_KEPT = 40
export type Friend = { B: number?, W: number?, T: number? } -- bosses, wins, when last
function Bonds.titleOf(f: Friend?): (Title?, number)
	local best, rank = nil, 0
	for i, t in Bonds.TITLES do
		if f and ((t.Bosses and (f.B or 0) >= t.Bosses) or (t.Wins and (f.W or 0) >= t.Wins)) then best, rank = t, i end
	end
	return best, rank
end
-- "7 of 10 bosses to Sworn"
function Bonds.nextTitle(f: Friend?): string?
	local _, rank = Bonds.titleOf(f)
	local t = Bonds.TITLES[rank + 1]
	if not t then return nil end
	if t.Bosses then return ("%d of %d bosses to %s"):format(f and f.B or 0, t.Bosses, t.Name) end
	return ("%d of %d wins to %s"):format(f and f.W or 0, t.Wins or 0, t.Name)
end

-- ===== signals =====

export type Signal = { Id: string, Name: string, Icon: string, Color: Color3, Say: string?, Move: string? }
-- (`Say` is a word at a place, `Move` a gesture: HeroMoves.ABILITIES)
Bonds.SIGNALS = {
	{ Id = "look", Name = "Look here", Icon = "eye", Color = rgb(255, 214, 110), Say = "Look here" },
	{ Id = "danger", Name = "Danger", Icon = "skull", Color = rgb(255, 90, 70), Say = "Danger" },
	{ Id = "help", Name = "Help me", Icon = "heart", Color = rgb(120, 230, 140), Say = "Help me" },
	{ Id = "wait", Name = "Wait", Icon = "hourglass", Color = rgb(150, 200, 255), Say = "Wait" },
	{ Id = "wave", Name = "Wave", Icon = "wing", Color = rgb(230, 220, 200), Move = "EmoteWave" },
	{ Id = "cheer", Name = "Cheer", Icon = "crown", Color = rgb(230, 220, 200), Move = "EmoteCheer" },
	{ Id = "bow", Name = "Bow", Icon = "helm", Color = rgb(230, 220, 200), Move = "EmoteBow" },
	{ Id = "taunt", Name = "Come on", Icon = "fist", Color = rgb(230, 220, 200), Move = "EmoteTaunt" },
} :: { Signal }
Bonds.SIGNAL = {} :: { [string]: Signal }
for _, s in Bonds.SIGNALS do Bonds.SIGNAL[s.Id] = s end
Bonds.SIGNAL_WAIT = 0.8   -- seconds between two of one hero's
Bonds.SIGNAL_REACH = 160  -- how far from the hero a word can be put

return Bonds
