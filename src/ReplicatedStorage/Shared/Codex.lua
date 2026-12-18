--!strict
-- Codex
-- The Bestiary & Armory book in the Hub. Entries unlock as a hero meets them:
-- foes when first slain (with a kill tally), weapons when found, boons when
-- taken. Profiles store `Codex = { Foes = {id=kills}, Weapons = {id=true},
-- Boons = {id=true} }`; this module holds the flavour text and the ordering.

local Codex = {}

-- one line of field notes per foe, in the order they're met going down
Codex.FOE_ORDER = {
	"Slime", "Skeleton", "Archer", "Bat", "Brute", "Spider", "Wraith", "Boss_SlimeKing",
	"Cultist", "Golem", "Imp", "Ghoul", "Sorcerer", "Revenant", "Boss_BruteChieftain",
	"Hellhound", "Crystalback", "Wisp", "Necromancer", "Boss_Archmage",
	"Troll", "Banshee", "Wendigo", "Abomination", "Boss_BoneLord", "Boss_SpiderQueen",
	"Boss_DuskWyrm", "Boss_Lich", "Boss_Titan", "Boss_Nightmare",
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
