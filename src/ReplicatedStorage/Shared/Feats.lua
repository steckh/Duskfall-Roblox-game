--!strict
-- Feats
-- Hard or odd things to have done once. Each one earns a title to wear behind
-- the name ("Mara, the Unscathed") and nothing else: no Echoes, no power, so a
-- feat can be as strange as it likes. They are read in the Codex.
--
-- Server/FeatService decides who has done what and keeps profile.Feats =
-- { Done = { [id] = true }, N = { [id] = how far }, Met = {}, Ten = {}, Combos = {}, Known = true, Title = id? }.
-- Ids are written into saves: never rename one or use it for something else.
--
-- TO ADD ONE: an entry here, and the place in FeatService that notices it.
-- `Of` is how many it takes (a bar is shown); without it once is enough.

local Codex = require(script.Parent.Codex)
local Classes = require(script.Parent.Classes)
local Strangers = require(script.Parent.Strangers)
local Trophies = require(script.Parent.Trophies)
local Bonds = require(script.Parent.Bonds)
local Theme = require(script.Parent.Theme)

export type Feat = { Id: string, Group: string, Name: string, Title: string, Text: string, Icon: string, Of: number?, Floor: number? }

local Feats = {}

-- the numbers behind the texts
Feats.TUNE = {
	UnhurtFloor = 6, DarkUnhurt = 3, SwiftBoss = 25, CommonBoss = 10, FastFloor = 10, FastTime = 15 * 60,
	Edge = 0.1, HarvestKills = 8, HarvestTime = 3, Gold = 1500, Heat = 5, DarkInARun = 4, WeeklyFloor = 15, HeroFloor = 10,
}
local T = Feats.TUNE

local heroes, combos = 0, 0
for _ in Classes.getOrdered() do heroes += 1 end
for _ in Bonds.COMBOS do combos += 1 end
local foes = 0
for _ in Codex.FOE_ORDER do foes += 1 end

Feats.GROUPS = {
	{ Id = "Depths", Color = Color3.fromRGB(120, 190, 255) },
	{ Id = "Skill", Color = Color3.fromRGB(255, 120, 90) },
	{ Id = "Dark", Color = Color3.fromRGB(176, 130, 255) },
	{ Id = "Strange", Color = Color3.fromRGB(150, 226, 190) },
	{ Id = "Friends", Color = Theme.UI.gold },
	{ Id = "Mastery", Color = Color3.fromRGB(255, 206, 96) },
}

Feats.LIST = {
	{ Id = "Clear5", Group = "Depths", Name = "Past the First Door", Title = "the Delver", Text = "Clear floor 5.", Icon = "tower", Floor = 5 },
	{ Id = "Clear15", Group = "Depths", Name = "Halfway to Nowhere", Title = "the Deepwalker", Text = "Clear floor 15.", Icon = "tower", Floor = 15 },
	{ Id = "Dawn", Group = "Depths", Name = "First Light", Title = "Dawnbringer", Text = "Beat the Nightmare on floor 30 and win a run.", Icon = "star" },
	{ Id = "Clear40", Group = "Depths", Name = "What the Water Kept", Title = "the Drowned", Text = "Clear floor 40.", Icon = "drop", Floor = 40 },
	{ Id = "Clear50", Group = "Depths", Name = "There Is No Bottom", Title = "the Bottomless", Text = "Clear floor 50.", Icon = "skull", Floor = 50 },
	{ Id = "Rush", Group = "Depths", Name = "One After Another", Title = "Bossbane", Text = "Beat every boss of a Boss Rush.", Icon = "crown" },
	{ Id = "Weekly", Group = "Depths", Name = "By Strange Rules", Title = "the Adaptable", Text = ("Reach floor %d in a Weekly Descent."):format(T.WeeklyFloor), Icon = "star" },

	{ Id = "FloorUnhurt", Group = "Skill", Name = "Not a Scratch", Title = "the Untouched", Text = ("Clear a whole floor without being hurt, floor %d or deeper."):format(T.UnhurtFloor), Icon = "shield" },
	{ Id = "BossUnhurt", Group = "Skill", Name = "Never Laid a Hand", Title = "the Unscathed", Text = "Beat a boss without being hurt once.", Icon = "shield" },
	{ Id = "BossSwift", Group = "Skill", Name = "In a Hurry", Title = "the Swift", Text = ("Beat a boss within %d seconds of its rising."):format(T.SwiftBoss), Icon = "dash" },
	{ Id = "BossCommon", Group = "Skill", Name = "It Still Cuts", Title = "the Stubborn", Text = ("Beat a boss on floor %d or deeper with a Common weapon in hand."):format(T.CommonBoss), Icon = "sword" },
	{ Id = "Fast10", Group = "Skill", Name = "No Time to Lose", Title = "the Restless", Text = ("Clear floor %d within %d minutes of setting out."):format(T.FastFloor, T.FastTime // 60), Icon = "dash" },
	{ Id = "Edge", Group = "Skill", Name = "By a Thread", Title = "the Unkillable", Text = ("Win a fight with less than %d%% of your health left."):format(T.Edge * 100), Icon = "heart" },
	{ Id = "Harvest", Group = "Skill", Name = "A Good Harvest", Title = "the Scythe", Text = ("Fell %d foes within %d seconds."):format(T.HarvestKills, T.HarvestTime), Icon = "burst" },
	{ Id = "Heat", Group = "Skill", Name = "Signed in Full", Title = "Pactbound", Text = ("Beat a boss on a run with %d Heat or more."):format(T.Heat), Icon = "flame" },

	{ Id = "Dark4", Group = "Dark", Name = "Down and Down Again", Title = "the Lightless", Text = ("Take the dark stair %d times in one run."):format(T.DarkInARun), Icon = "eye" },
	{ Id = "DarkUnhurt", Group = "Dark", Name = "Eyes Like Theirs", Title = "Night-Eyed", Text = "Clear a dark floor without being hurt.", Icon = "eye" },
	{ Id = "OwnShade", Group = "Dark", Name = "Laid to Rest", Title = "the Twice-Dead", Text = "Beat your own shade.", Icon = "ghost" },
	{ Id = "FriendShade", Group = "Dark", Name = "Nothing Personal", Title = "Friend of Ghosts", Text = "Beat the shade of a friend.", Icon = "ghost" },
	{ Id = "Traps", Group = "Dark", Name = "The House Always Helps", Title = "the Trapper", Text = "Let the dungeon's own dangers kill your foes.", Icon = "hammer", Of = 20 },

	{ Id = "Met", Group = "Strange", Name = "Everyone You Meet", Title = "Well-Met", Text = "Deal with each of the strangers once.", Icon = "scroll", Of = #Strangers.LIST },
	{ Id = "Kept", Group = "Strange", Name = "Good as Your Word", Title = "the True", Text = "Keep promises made to strangers.", Icon = "scroll", Of = 5 },
	{ Id = "Broken", Group = "Strange", Name = "Words Are Wind", Title = "the Faithless", Text = "Break a promise made to a stranger.", Icon = "scroll" },
	{ Id = "Gilded", Group = "Strange", Name = "More Than You Can Carry", Title = "the Gilded", Text = ("Hold %d gold at once."):format(T.Gold), Icon = "coin" },
	{ Id = "Quiet", Group = "Strange", Name = "Let Them Sleep", Title = "the Quiet", Text = "Clear quiet rooms without waking everyone.", Icon = "wing", Of = 3 },
	{ Id = "Thief", Group = "Strange", Name = "Give That Back", Title = "Thief-Taker", Text = "Catch thieves before they get away.", Icon = "coin", Of = 5 },
	{ Id = "Lamp", Group = "Strange", Name = "Someone Has to Stay Up", Title = "Lampkeeper", Text = "Keep the lamp lit until the dark draws back.", Icon = "flame", Of = 5 },

	{ Id = "PartyWin", Group = "Friends", Name = "Dawn, Shared", Title = "Dawnfriend", Text = "Win a run with a friend.", Icon = "star" },
	{ Id = "Raise", Group = "Friends", Name = "On Your Feet", Title = "the Helping Hand", Text = "Raise fallen friends.", Icon = "heart", Of = 10 },
	{ Id = "Combos", Group = "Friends", Name = "Better Together", Title = "the Attuned", Text = "Make each of the combined skills with a friend.", Icon = "burst", Of = combos },
	{ Id = "Raider", Group = "Friends", Name = "Someone Else's Fire", Title = "Emberthief", Text = "Carry off the ember of other camps.", Icon = "flame", Of = 5 },
	{ Id = "Defender", Group = "Friends", Name = "Not This Fire", Title = "the Watchful", Text = "Hold your camp against raiders.", Icon = "shield" },

	{ Id = "Heroes5", Group = "Mastery", Name = "A Change of Coat", Title = "of Many Faces", Text = ("Clear floor %d with different heroes."):format(T.HeroFloor), Icon = "helm", Of = 5 },
	{ Id = "HeroesAll", Group = "Mastery", Name = "All of Them", Title = "the Company", Text = ("Clear floor %d with every hero."):format(T.HeroFloor), Icon = "helm", Of = heroes },
	{ Id = "Weapon", Group = "Mastery", Name = "Second Nature", Title = "the Weaponmaster", Text = "Master a kind of weapon.", Icon = "sword" },
	{ Id = "Foes", Group = "Mastery", Name = "Know Your Enemy", Title = "the Lorekeeper", Text = "Fell every kind of foe in the Codex.", Icon = "book", Of = foes },
	{ Id = "Trophies", Group = "Mastery", Name = "A Full Shelf", Title = "the Collector", Text = "Have a trophy of every boss.", Icon = "crown", Of = #Trophies.ORDER },
	{ Id = "Prestige", Group = "Mastery", Name = "Again, From the Top", Title = "the Returned", Text = "Give up a run for a prestige rank.", Icon = "star" },
} :: { Feat }

Feats.ById = {} :: { [string]: Feat }
for _, f in Feats.LIST do Feats.ById[f.Id] = f end

function Feats.color(f: Feat): Color3
	for _, g in Feats.GROUPS do if g.Id == f.Group then return g.Color end end
	return Theme.UI.text
end

return Feats
