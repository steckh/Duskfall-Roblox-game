--!strict
-- SoulTree
-- The permanent tree in the castle, paid for with Soul Shards: a rare resource
-- kept forever and shared by every hero. Shards come from two places only:
--   * the first time you defeat each boss (once per boss, so no farming)
--   * Soul Geodes, crystals that very rarely grow in a dungeon room
--
-- The tree has three parts:
--   Stats     ranked nodes (health, armor, damage, crit...)
--   Passives  one-rank perks, unlocked once enough shards are spent in the tree
--   Ability   three ranks per hero's own ability: Empowered, Attuned, Awakened
--
-- Respec is free in the castle. SoulService applies the tree to each run.

local SoulTree = {}

-- ===== where shards come from =====
SoulTree.BOSS_SHARDS = 3                 -- first kill of each boss
SoulTree.GEODE_SHARDS = 1                -- one geode
SoulTree.GEODE_SHARDS_DEEP = 2           -- from this floor down
SoulTree.GEODE_DEEP_FLOOR = 20
-- the chance a floor grows a geode: rare early, a bit less rare deeper
function SoulTree.geodeChance(floor: number, mult: number?): number
	if floor < 2 then return 0 end
	local base = math.min(0.14, 0.06 + floor * 0.002)
	return base * (mult or 1)
end

-- ===== nodes =====
export type Node = {
	Id: string,
	Name: string,
	Kind: string,           -- "stat" | "passive"
	Icon: string,
	Ranks: number,
	Cost: number,           -- shards per rank
	Per: number,            -- size of one rank
	Text: string,           -- %s = the total at this many ranks
	Fmt: string,            -- "pct" | "flat"
	Requires: { [string]: number }?, -- other nodes and the ranks they need
	Spent: number?,         -- shards spent in the tree before this unlocks
	Apply: (mods: any, ranks: number) -> (),
}

local NODES: { Node } = {
	-- stats
	{ Id = "Vigor", Name = "Vigor", Kind = "stat", Icon = "heart", Ranks = 5, Cost = 1, Per = 0.04, Fmt = "pct",
		Text = "%s max health",
		Apply = function(m, n) m.MaxHealthMult *= 1 + 0.04 * n end },
	{ Id = "Bulwark", Name = "Bulwark", Kind = "stat", Icon = "shield", Ranks = 5, Cost = 1, Per = 1, Fmt = "flat",
		Text = "%s armor",
		Apply = function(m, n) m.ArmorAdd += n end },
	{ Id = "Might", Name = "Might", Kind = "stat", Icon = "sword", Ranks = 5, Cost = 1, Per = 0.03, Fmt = "pct",
		Text = "%s damage",
		Apply = function(m, n) m.DamageMult *= 1 + 0.03 * n end },
	{ Id = "Precision", Name = "Precision", Kind = "stat", Icon = "eye", Ranks = 5, Cost = 1, Per = 0.02, Fmt = "pct",
		Text = "%s crit chance",
		Apply = function(m, n) m.CritChanceAdd += 0.02 * n end },
	{ Id = "Ferocity", Name = "Ferocity", Kind = "stat", Icon = "target", Ranks = 3, Cost = 2, Per = 0.1, Fmt = "pct",
		Text = "%s crit damage", Requires = { Precision = 2 },
		Apply = function(m, n) m.CritMultAdd += 0.1 * n end },
	{ Id = "Haste", Name = "Haste", Kind = "stat", Icon = "bolt", Ranks = 3, Cost = 1, Per = 0.03, Fmt = "pct",
		Text = "%s attack speed",
		Apply = function(m, n) m.AttackSpeedMult *= 1 + 0.03 * n end },
	{ Id = "Fleetfoot", Name = "Fleetfoot", Kind = "stat", Icon = "boot", Ranks = 3, Cost = 1, Per = 0.03, Fmt = "pct",
		Text = "%s move speed",
		Apply = function(m, n) m.MoveSpeedMult *= 1 + 0.03 * n end },
	{ Id = "Wellspring", Name = "Wellspring", Kind = "stat", Icon = "drop", Ranks = 3, Cost = 1, Per = 10, Fmt = "flat",
		Text = "%s max mana",
		Apply = function(m, n) m.MaxManaAdd += 10 * n end },

	-- passives: one rank each, deeper ones need more of the tree first
	{ Id = "SoulSiphon", Name = "Soul Siphon", Kind = "passive", Icon = "fang", Ranks = 1, Cost = 3, Per = 0, Fmt = "flat", Spent = 6,
		Text = "Every kill heals 1.5% of your max health.",
		Apply = function(m) m.KillHealPct = (m.KillHealPct or 0) + 0.015 end },
	{ Id = "Tumbler", Name = "Tumbler", Kind = "passive", Icon = "dash", Ranks = 1, Cost = 3, Per = 0, Fmt = "flat", Spent = 6,
		Text = "Your roll recovers 30% faster.",
		Apply = function(m) m.RollCooldownMult = (m.RollCooldownMult or 1) * 0.7 end },
	{ Id = "ManaTide", Name = "Mana Tide", Kind = "passive", Icon = "rune", Ranks = 1, Cost = 3, Per = 0, Fmt = "flat", Spent = 6,
		Text = "Mana refills 60% faster.",
		Apply = function(m) m.ManaRegenMult = (m.ManaRegenMult or 1) * 1.6 end },
	-- (this slot was Last Stand, a free survive every floor: no more free
	-- second chances. The id stays so heroes who bought it keep the node.)
	{ Id = "LastStand", Name = "Killing Edge", Kind = "passive", Icon = "crown", Ranks = 1, Cost = 5, Per = 0, Fmt = "flat", Spent = 15,
		Text = "+25% damage to foes under 35% health.",
		Apply = function(m) m.ExecuteBonus = (m.ExecuteBonus or 0) + 0.25 end },
	{ Id = "GeodeSense", Name = "Geode Sense", Kind = "passive", Icon = "gem", Ranks = 1, Cost = 5, Per = 0, Fmt = "flat", Spent = 15,
		Text = "Soul Geodes grow 50% more often on your floors.",
		Apply = function(m) m.GeodeChanceMult = (m.GeodeChanceMult or 1) * 1.5 end },
}

SoulTree.Nodes = NODES
SoulTree.ById = {} :: { [string]: Node }
for _, n in NODES do SoulTree.ById[n.Id] = n end

-- ===== the hero's ability ranks =====
SoulTree.ABILITY_RANKS = {
	{ Name = "Empowered", Cost = 2, Text = "+25% ability damage." },
	{ Name = "Attuned", Cost = 3, Text = "Ability cooldown and mana cost -20%." },
	{ Name = "Awakened", Cost = 5, Text = "" }, -- the ability's own (see AWAKENED)
}
SoulTree.ABILITY_DAMAGE = 1.25   -- rank 1+
SoulTree.ABILITY_EFFICIENCY = 0.8 -- rank 2+: cooldown and mana cost

-- ===== more abilities =====
-- Every hero starts with its own ability (slot 1, key Q). Two more can be
-- learned here, one after the other, for that hero only: slot 2 (key R) and
-- slot 3 (key T).
SoulTree.CLASS_ABILITIES = {
	Warrior = { "Leap", "Dash" },
	Mage = { "FrostNova", "Thunderstorm" },
	Ranger = { "Shadowstep", "FanTheHammer" },
	Assassin = { "ThousandCuts", "Dash" },
	Frostweaver = { "Meteor", "Thunderstorm" },
	Berserker = { "Whirlwind", "SoulHarvest" },
	Duelist = { "Dash", "Whirlwind" },
	Gunslinger = { "Dash", "Shadowstep" },
	Reaper = { "Shadowstep", "Whirlwind" },
	Tempest = { "FrostNova", "Meteor" },
}
SoulTree.SLOT_COSTS = { 4, 8 } -- shards for the 2nd and 3rd ability
SoulTree.SLOT_KEYS = { "Q", "R", "T" }

-- the extra abilities a hero has learned (in slot order)
function SoulTree.learned(soul, classId: string): { string }
	local out = {}
	local n = (soul.Slots or {})[classId] or 0
	for i, id in SoulTree.CLASS_ABILITIES[classId] or {} do
		if i <= n then table.insert(out, id) end
	end
	return out
end

-- what Awakened does for each ability (Abilities.lua reads ctx.rank >= 3)
SoulTree.AWAKENED = {
	Whirlwind = "A third spin, and the vortex reaches farther.",
	Meteor = "Two more meteorites crash down around the target.",
	Dash = "Everything you cut through is stunned for 1s.",
	Shadowstep = "After the first stab, step to a second enemy and stab again.",
	FrostNova = "A second nova bursts 1s later, freezing them again.",
	Leap = "A wider crash that stuns everything for 1s.",
	ThousandCuts = "Every thrust makes its target bleed.",
	FanTheHammer = "Reload and fan a second cylinder: twelve shots.",
	SoulHarvest = "Souls heal twice as much and restore 5 mana each.",
	Thunderstorm = "Ten strikes instead of six.",
}

-- ===== helpers =====
local function fmt(node: Node, ranks: number): string
	local v = node.Per * ranks
	if node.Fmt == "pct" then
		local p = math.floor(v * 1000 + 0.5) / 10
		return "+" .. (p == math.floor(p) and tostring(math.floor(p)) or string.format("%.1f", p)) .. "%"
	end
	return "+" .. (v == math.floor(v) and tostring(math.floor(v)) or string.format("%.1f", v))
end

-- what a node gives at `ranks` (for stat nodes, the running total)
function SoulTree.describe(node: Node, ranks: number): string
	if node.Kind == "passive" then return node.Text end
	return node.Text:format(fmt(node, math.max(ranks, 1)))
end

-- shards spent on nodes and ability ranks
function SoulTree.spent(soul): number
	local total = 0
	for id, r in soul.Nodes or {} do
		local n = SoulTree.ById[id]
		if n then total += n.Cost * r end
	end
	for _, r in soul.Ability or {} do
		for i = 1, math.min(r, #SoulTree.ABILITY_RANKS) do total += SoulTree.ABILITY_RANKS[i].Cost end
	end
	for _, n in soul.Slots or {} do
		for i = 1, math.min(n, #SoulTree.SLOT_COSTS) do total += SoulTree.SLOT_COSTS[i] end
	end
	return total
end

-- why a node can't take another rank right now, or nil if it can
function SoulTree.blocker(soul, id: string): string?
	local node = SoulTree.ById[id]
	if not node then return "Unknown" end
	local have = (soul.Nodes or {})[id] or 0
	if have >= node.Ranks then return "Maxed" end
	if node.Spent and SoulTree.spent(soul) < node.Spent then
		return ("Spend %d shards in the tree first"):format(node.Spent)
	end
	for req, r in node.Requires or {} do
		if ((soul.Nodes or {})[req] or 0) < r then
			return ("Needs %s %d"):format(SoulTree.ById[req].Name, r)
		end
	end
	if (soul.Shards or 0) < node.Cost then return "Not enough shards" end
	return nil
end

-- a fresh profile entry
function SoulTree.newSoul()
	return { Shards = 0, Earned = 0, Nodes = {}, Ability = {}, Slots = {}, Bosses = {}, Geodes = 0 }
end

return SoulTree
