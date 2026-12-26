--!strict
-- Codex
-- The Bestiary & Armory book in the Hub. Entries unlock as a hero meets them:
-- foes when first slain (with a kill tally), weapons when found, boons when
-- taken. Profiles store `Codex = { Foes = {id=kills}, Weapons = {id=true},
-- Boons = {id=true} }`; this module holds the flavour text and the ordering.

local Codex = {}

-- one line of field notes per foe, in the order they're met going down
Codex.FOE_ORDER = {
	"Slime", "Skeleton", "Bat", "Kobold", "Sporeling", "CaveCrawler", "Rockslinger", "PowderRat",
	"Boss_SlimeKing", "Tunneler", "Ghoul", "ShieldBones", "Brute", "Archer", "BonePikeman", "Mimic",
	"GraveDrummer", "Cultist", "WrappedOne", "Boss_BoneLord", "CryptPriest", "Wraith", "Necromancer",
	"Spider", "ShardSpider", "Crystalback", "GemLeech", "GeodeBeetle", "Wisp", "PrismWatcher",
	"Boss_SpiderQueen", "Boss_BruteChieftain", "HollowArmor", "Golem", "Sorcerer", "MirrorWisp",
	"FrostWolf", "Rimeghast", "Troll", "RimeArcher", "FrozenKnight", "VoidStalker", "Boss_Archmage",
	"Boss_Lich", "SnowStalker", "Yeti", "Banshee", "Duskcaller", "Wendigo", "Hellhound", "Imp",
	"Cinderling", "MagmaCrab", "Boss_DuskWyrm", "Boss_Titan", "EmberDrake", "AshKnight", "Revenant",
	"LavaSerpent", "ForgeBrute", "Abomination", "Boss_Nightmare",
	"DrownedMiner", "BrineCrawler", "LureFish", "BilgeEel", "TideCaller", "OldDiver", "Boss_Foreman", "Boss_Tide",
}

Codex.FOE_LORE = {
	Slime = "Mine runoff that learned to crawl. Harmless alone; never alone.",
	Skeleton = "Miners who never clocked out. They still swing at whatever moves.",
	Archer = "The old guard of the lift shafts. Close the distance or eat arrows.",
	Bat = "Swarms from the deep shafts. Fast, fragile, everywhere.",
	Brute = "Something fed on the Dusk until it outgrew the tunnels.",
	Spider = "Nests in the timber props. Its bite lingers.",
	Wraith = "A lantern-keeper's last breath, still searching for the way up.",
	Boss_SlimeKing = "Every slime that ever pooled in the Workings, gathered into one. Splits when struck.",
	Cultist = "They came down to worship the Dusk. It answered.",
	Golem = "Quarry stone given a purpose. Slow, but it does not stop.",
	Imp = "Small, mean, and quick to blink behind you.",
	Ghoul = "It eats what the others leave behind. It is always hungry.",
	Sorcerer = "Reads the Dusk like scripture and throws it like fire.",
	Revenant = "A knight who swore to hold the gate. He still holds it.",
	Boss_BruteChieftain = "The biggest Brute, crowned with a mine cart. Its charge shakes the cavern.",
	Hellhound = "Hunts by the smell of torchlight. Runs you down in packs.",
	Crystalback = "Grows the cave's crystals on its spine. Hit it before it hardens.",
	Wisp = "A spark of pure Dusk. It drifts toward the living.",
	Necromancer = "Raises the fallen faster than you can drop them. Kill it first.",
	Boss_Archmage = "The scholar who opened the Deep Vault. Bends space to stay out of reach.",
	Troll = "Sleeps in the deep caverns, wakes angry. Regrows what you cut.",
	Banshee = "Her wail is the sound the mine made when it was sealed.",
	Wendigo = "Starved down here long ago. It moves faster than hunger should allow.",
	Abomination = "Stitched together from everything that fell. Bursts when it dies.",
	Boss_BoneLord = "Ruler of the ossuary halls. Every bone down here answers to him.",
	Boss_SpiderQueen = "Mother of every web in the dark. Her brood is endless.",
	Boss_DuskWyrm = "Coiled around the heart of the Dusk. Its breath snuffs lanterns.",
	Boss_Lich = "Traded his death for power. Keeps it somewhere you'll have to find.",
	Boss_Titan = "The mountain's own guardian, woken by the digging.",
	Boss_Nightmare = "What the Dusk dreams of. The bottom of everything.",
	-- the five depths' own
	Kobold = "They work the old seams by night and sort the spoil by smell. Three to a shift.",
	Sporeling = "It takes root where the damp is worst. Stand back when it falls: the cap lets go last.",
	CaveCrawler = "As long as a mine cart, with a leg for every sleeper. Never walk where it has walked.",
	Rockslinger = "Too old for the pick, so it was given the rubble. It still throws at whatever the foreman points at.",
	PowderRat = "Nested in the blasting store and took to the taste. Count to one, then run.",
	Tunneler = "Digs faster than any crew ever did. Watch the ground, not the mole.",
	ShieldBones = "Buried with the shield, on the grounds that nobody could take it off them.",
	GraveDrummer = "The dead march when it plays. Silence it and they only shuffle.",
	WrappedOne = "The wrappings came loose centuries ago. They have learned to reach.",
	Mimic = "No miner ever left a chest with its lid that clean.",
	CryptPriest = "Last rites, given in the wrong order. What it blesses gets up again.",
	BonePikeman = "Held the third rank for four hundred years. The reach is the point.",
	ShardSpider = "Spins no web. The hollows grew it needles instead.",
	GeodeBeetle = "Rolls until something stops it, then rolls the other way.",
	PrismWatcher = "It only wants to look at you. The looking is what burns.",
	HollowArmor = "There was a knight in it once. The drill goes one, two, three; the knight does not come into it.",
	GemLeech = "Drinks the colour out of crystal, and out of you. Hit the ground rolling.",
	MirrorWisp = "Three lights in the dark, and only one is hungry.",
	FrostWolf = "The first one you see is not the one hunting you.",
	Yeti = "Lost its valley when the vein froze over. Throws what is left of it.",
	Rimeghast = "Cold that remembers being a person. The floor stays white behind it.",
	RimeArcher = "Fletched with icicles. The first arrow slows you for the second.",
	SnowStalker = "White on white, and patient. If the snow has eyes, be somewhere else.",
	FrozenKnight = "The ice came up to the visor and stopped. Break it, or wait and it grows back.",
	MagmaCrab = "Walks sideways because forward is where the lava lands.",
	EmberDrake = "Too young for wings worth the name, old enough for the fire.",
	AshKnight = "Charged the forge gate once and never quite came out of it.",
	Cinderling = "A coal that wanted company. It leaves by way of a bang.",
	LavaSerpent = "Swims the seams of molten rock and comes up where it is warm. You are warm.",
	ForgeBrute = "It still swings the great hammer, though the anvil is long gone.",
	VoidStalker = "Two blades and no footsteps. If you can see it, turn around.",
	-- the Drowned Works
	DrownedMiner = "The pumps failed on a Tuesday. Nobody told this shift. If the pick comes loose, get off its line.",
	BrineCrawler = "It lived on the hulls of the ore barges. What is inside it stings, so don't stand where it falls.",
	LureFish = "You have seen that light before. You walked toward it then, too.",
	BilgeEel = "It learned what the water carries, and how far. Keep moving once it starts to hum.",
	TideCaller = "Asked the water for one favour. The water has been asking ever since.",
	OldDiver = "Sent down to find the others. The air line was cut from this end.",
	Boss_Foreman = "He gave the order to dig past the bottom. He has not given the order to stop.",
	Boss_Tide = "It was here before the mine. When it breathes in, find something that floats.",
	Duskcaller = "Knows the name of everything small in the dark, and calls them one by one.",
}

-- tallies that earn a foe's entry a mastery star
Codex.MASTERY_KILLS = { 25, 100, 500 }

function Codex.stars(kills: number): number
	local n = 0
	for _, t in Codex.MASTERY_KILLS do
		if kills >= t then n += 1 end
	end
	return n
end

return Codex
