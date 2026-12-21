--!strict
-- LairLore
-- What the six boss lairs say and pay: whose body lies in each, the words on
-- the plaque, and the three keepsakes hidden there. Band b is the lair for
-- runs saved at floor b*10 (see SanctuaryService). LairDesigns draws from this
-- and LairService pays from it.

local LairLore = {}

export type Keepsake = { name: string, lore: string, color: Color3, bits: { any } }
export type Lair = { boss: string, title: string, color: Color3, story: string, keeps: { Keepsake } }

-- Echo rewards by band: the hoard is once a day, keepsakes once ever
function LairLore.hoardEchoes(band: number): number return 60 + 30 * band end
function LairLore.keepsakeEchoes(band: number): number return 20 + 10 * band end
function LairLore.setEchoes(band: number): number return 80 + 40 * band end

local V, CF, ANG = Vector3.new, CFrame.new, CFrame.Angles
local rad = math.rad
local rgb = Color3.fromRGB
local CYL, BALL = Enum.PartType.Cylinder, Enum.PartType.Ball

-- keepsake bits: { size, offset, colour, shape?, glows? } (LairKit's keepsake)
LairLore.Lairs = {
	{ -- floor 10, Lantern Hollow
		boss = "Boss_BoneLord", title = "The Bone Lord", color = rgb(230, 225, 200),
		story = "He called up every miner who ever died here. On the last night he called, and nobody came.",
		keeps = {
			{ name = "The Miners' Tally", color = rgb(255, 196, 110),
				lore = "Forty-one names scratched into a tin lid. The last one is only half written.",
				bits = {
					{ V(0.16, 1.7, 1.7), ANG(0, rad(90), 0), rgb(176, 170, 160), CYL },
					{ V(0.2, 1.1, 1.1), ANG(0, rad(90), 0), rgb(255, 196, 110), CYL, true },
				} },
			{ name = "The Ossuary Key", color = rgb(236, 226, 196),
				lore = "It opens nothing now. He locked his own ribs with it, to keep the cold out.",
				bits = {
					{ V(0.3, 1.7, 0.3), CF(0, -0.2, 0), rgb(226, 218, 190) },
					{ V(0.24, 1, 1), CF(0, 0.9, 0) * ANG(0, rad(90), 0), rgb(255, 224, 150), CYL, true },
					{ V(0.8, 0.3, 0.26), CF(0.35, -0.8, 0), rgb(226, 218, 190) },
				} },
			{ name = "The Last Candle", color = rgb(255, 170, 80),
				lore = "The camp kept one candle lit through the whole siege. They left it here, still burning.",
				bits = {
					{ V(1.2, 0.7, 0.7), CF(0, -0.2, 0) * ANG(0, 0, rad(90)), rgb(232, 222, 198), CYL },
					{ V(0.4, 0.8, 0.4), CF(0, 0.8, 0) * ANG(0, rad(45), 0), rgb(255, 170, 80), nil, true },
				} },
		},
	},
	{ -- floor 20, Frostspire Refuge
		boss = "Boss_Lich", title = "The Lich", color = rgb(120, 200, 160),
		story = "He hid his death in a glass, and forgot that glass breaks. The cold he kept did the rest.",
		keeps = {
			{ name = "A Frozen Tear", color = rgb(150, 220, 255),
				lore = "The only one he ever wept. He kept it on a shelf, labelled and dated.",
				bits = {
					{ V(1, 1, 1), CF(0, -0.3, 0), rgb(170, 230, 255), BALL, true },
					{ V(0.5, 1.1, 0.5), CF(0, 0.5, 0) * ANG(0, rad(45), 0), rgb(200, 236, 255), nil, true },
				} },
			{ name = "The Warden's Bell", color = rgb(190, 220, 240),
				lore = "It rang whenever something crossed the ice. On the last day it would not stop ringing.",
				bits = {
					{ V(1.1, 1.2, 1.2), ANG(0, 0, rad(90)), rgb(176, 150, 96), CYL },
					{ V(0.3, 1.6, 1.6), CF(0, -0.6, 0) * ANG(0, 0, rad(90)), rgb(200, 170, 104), CYL },
					{ V(0.5, 0.5, 0.5), CF(0, -0.95, 0), rgb(170, 230, 255), BALL, true },
				} },
			{ name = "A Page of the Ledger", color = rgb(130, 220, 180),
				lore = "A list of years bought, and who paid for them. None of the names are his.",
				bits = {
					{ V(1.3, 1.8, 0.08), ANG(rad(-10), 0, 0), rgb(222, 212, 186) },
					{ V(0.9, 0.12, 0.12), CF(0, 0.4, -0.08) * ANG(rad(-10), 0, 0), rgb(120, 220, 170), nil, true },
					{ V(0.7, 0.12, 0.12), CF(-0.1, 0, 0) * ANG(rad(-10), 0, 0), rgb(120, 220, 170), nil, true },
				} },
		},
	},
	{ -- floor 30, Ember Sanctum
		boss = "Boss_Nightmare", title = "The Nightmare", color = rgb(196, 110, 255),
		story = "It was dreaming all of this. When the blade went in the fires stayed, but the whispering stopped.",
		keeps = {
			{ name = "The Cinder Eye", color = rgb(255, 120, 50),
				lore = "It still turns to look at you. There is nothing behind it any more.",
				bits = {
					{ V(1.4, 1.4, 1.4), CF(), rgb(40, 28, 34), BALL },
					{ V(0.8, 0.8, 0.8), CF(0, 0, -0.42), rgb(255, 120, 50), BALL, true },
				} },
			{ name = "The Sleeper's Rattle", color = rgb(210, 150, 255),
				lore = "A child's toy, black with soot. Whatever dreamed this place was small once.",
				bits = {
					{ V(1.1, 1.1, 1.1), CF(0, 0.5, 0), rgb(190, 130, 240), BALL, true },
					{ V(1.4, 0.3, 0.3), CF(0, -0.5, 0) * ANG(0, 0, rad(90)), rgb(54, 44, 48), CYL },
					{ V(0.2, 0.8, 0.8), CF(0, -1.2, 0) * ANG(0, 0, rad(90)), rgb(54, 44, 48), CYL },
				} },
			{ name = "The First Shackle", color = rgb(255, 160, 90),
				lore = "The first heroes tried to chain it. One link held, and that was enough for the rest of us.",
				bits = {
					{ V(0.4, 1.9, 0.4), CF(-0.6, 0, 0), rgb(96, 92, 100) },
					{ V(0.4, 1.9, 0.4), CF(0.6, 0, 0), rgb(96, 92, 100) },
					{ V(1.6, 0.4, 0.4), CF(0, 0.9, 0), rgb(255, 130, 60), nil, true },
					{ V(1.6, 0.4, 0.4), CF(0, -0.9, 0), rgb(96, 92, 100) },
				} },
		},
	},
	{ -- floor 40, Sunken Grove
		boss = "Boss_Titan", title = "The Stone Titan", color = rgb(150, 180, 176),
		story = "The mountain sent it down to see who was digging. It sat in the water and would not move, so they took its heart.",
		keeps = {
			{ name = "A Heart Splinter", color = rgb(110, 255, 220),
				lore = "Warm, on the days it rains far above. Nobody down here can say how it knows.",
				bits = {
					{ V(0.6, 1.9, 0.6), ANG(0, rad(45), rad(12)), rgb(110, 255, 220), nil, true },
					{ V(0.4, 1, 0.4), CF(0.5, -0.3, 0) * ANG(0, rad(45), rad(-24)), rgb(130, 134, 140) },
				} },
			{ name = "The Closed Seed", color = rgb(170, 240, 120),
				lore = "It was growing in the Titan's palm. He had shut his hand to keep it safe.",
				bits = {
					{ V(1.2, 1.2, 1.2), CF(0, -0.1, 0), rgb(96, 74, 48), BALL },
					{ V(0.22, 1.1, 0.22), CF(0, 0.9, 0), rgb(150, 236, 110), nil, true },
					{ V(0.9, 0.14, 0.45), CF(0.4, 1.3, 0) * ANG(0, 0, rad(22)), rgb(150, 236, 110), nil, true },
				} },
			{ name = "A Drowned Compass", color = rgb(140, 220, 240),
				lore = "Wherever you stand in the grove, the needle points at the Titan.",
				bits = {
					{ V(0.4, 1.7, 1.7), ANG(0, rad(90), 0), rgb(180, 146, 84), CYL },
					{ V(0.24, 1.3, 0.5), CF(0, 0, 0) * ANG(0, 0, rad(30)), rgb(140, 240, 250), nil, true },
				} },
		},
	},
	{ -- floor 50, Starfall Reach
		boss = "Boss_Archmage", title = "The Archmage", color = rgb(190, 130, 255),
		story = "He opened a door in the sky and stood too close to it. He had just time to write down what he saw.",
		keeps = {
			{ name = "A Star in a Jar", color = rgb(255, 230, 150),
				lore = "He caught it for company. It has been getting dimmer since he died.",
				bits = {
					{ V(0.9, 0.9, 0.9), CF(0, -0.1, 0) * ANG(rad(45), rad(45), 0), rgb(255, 230, 150), nil, true },
					{ V(0.24, 1.3, 1.3), CF(0, 0.9, 0) * ANG(0, 0, rad(90)), rgb(190, 150, 80), CYL },
					{ V(0.24, 1.5, 1.5), CF(0, -0.95, 0) * ANG(0, 0, rad(90)), rgb(190, 150, 80), CYL },
				} },
			{ name = "The Cracked Lens", color = rgb(170, 210, 255),
				lore = "Look through it and every star is a little closer than it should be.",
				bits = {
					{ V(0.3, 2, 2), ANG(0, rad(90), 0), rgb(190, 150, 80), CYL },
					{ V(0.36, 1.5, 1.5), ANG(0, rad(90), 0), rgb(170, 210, 255), CYL, true },
				} },
			{ name = "An Unsent Letter", color = rgb(210, 160, 255),
				lore = "It is addressed to the castle. \"Do not come,\" it says. \"I was wrong about the stars.\"",
				bits = {
					{ V(1.8, 1.2, 0.1), ANG(rad(-12), 0, 0), rgb(228, 220, 206) },
					{ V(0.5, 0.5, 0.2), CF(0, 0, -0.04) * ANG(rad(-12), 0, rad(45)), rgb(190, 120, 255), nil, true },
				} },
		},
	},
	{ -- floor 60 and deeper, The Hollow Throne
		boss = "Boss_BruteChieftain", title = "The Brute Chieftain", color = rgb(226, 96, 72),
		story = "He found an empty throne at the bottom of the world and sat down in it. Nobody told him why it was empty.",
		keeps = {
			{ name = "The Cart Bell", color = rgb(255, 190, 110),
				lore = "Off the mine cart he wore for a crown. He rang it himself whenever he entered a room.",
				bits = {
					{ V(1.2, 1.1, 1.1), ANG(0, 0, rad(90)), rgb(170, 120, 66), CYL },
					{ V(0.3, 1.5, 1.5), CF(0, -0.6, 0) * ANG(0, 0, rad(90)), rgb(190, 136, 74), CYL },
					{ V(0.5, 0.5, 0.5), CF(0, -0.95, 0), rgb(255, 190, 110), BALL, true },
				} },
			{ name = "The Small Ring", color = rgb(230, 220, 200),
				lore = "Far too small for any brute. Whoever sat here first took it off before they left.",
				bits = {
					{ V(1.5, 0.3, 0.4), CF(0, 0.6, 0), rgb(226, 178, 74) },
					{ V(1.5, 0.3, 0.4), CF(0, -0.6, 0), rgb(226, 178, 74) },
					{ V(0.3, 1.5, 0.4), CF(0.65, 0, 0), rgb(226, 178, 74) },
					{ V(0.3, 1.5, 0.4), CF(-0.65, 0, 0), rgb(226, 178, 74) },
					{ V(0.6, 0.6, 0.6), CF(0, 0.95, 0) * ANG(rad(45), 0, rad(45)), rgb(255, 80, 70), nil, true },
				} },
			{ name = "A Shard of the Red Moon", color = rgb(255, 70, 70),
				lore = "It glows when the moon is full. The moon down here is always full.",
				bits = {
					{ V(0.7, 1.8, 0.7), ANG(0, rad(45), rad(18)), rgb(230, 50, 54), nil, true },
					{ V(0.4, 0.9, 0.4), CF(-0.6, -0.4, 0.1) * ANG(0, rad(45), rad(-26)), rgb(160, 30, 40), nil, true },
				} },
		},
	},
} :: { Lair }

return LairLore
