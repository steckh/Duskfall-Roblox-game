--!strict
-- Monetization
-- Configures which hero classes are unlocked with ROBUX (via Game Passes) instead
-- of Echoes. A gated class can ONLY be obtained by owning its Game Pass.
--
-- SETUP (you must do this in the Roblox Creator Dashboard):
--   1. Open your experience on create.roblox.com -> Associated Items -> Passes.
--   2. Create a Game Pass for each gated hero, set its Robux price, and publish it.
--   3. Copy each Game Pass ID (a number) and paste it below, replacing the 0.
-- Until a real ID is filled in (non-zero), that class stays locked and the buy
-- button does nothing useful. Purchase prompts only work in a PUBLISHED experience
-- (not in Studio), so test Robux unlocks after publishing.

local Monetization = {}

-- classId -> Game Pass ID (replace each 0 with your real Game Pass ID)
Monetization.ClassGamePass = {
	Reaper = 2130263698,
	Tempest = 2130437464,
	Gunslinger = 2130809343,
}

-- ===== cosmetics (looks only, never stats) ===================================
-- Create one Game Pass per premium cosmetic below, plus a Supporter pass, the
-- same way as the hero passes above, and paste each ID in place of its 0.
-- Suggested prices: single cosmetics 49-99 Robux, Supporter 199 Robux.
-- Until an ID is set the item shows "Coming soon" in the Wardrobe.
Monetization.CosmeticPass = {
	SlashGilded = 2132615538,
	SlashPrism = 2128673379,
	AuraShadow = 2128757410,
	TrailStar = 2129993677,
	TrailRainbow = 2130473694,
	SlashSoulfire = 2128793545,
	SlashAbyss = 2132825230,
	AuraCrown = 2132669425,
	AuraSouls = 2132135560,
	TrailComet = 2130083547,
	TrailShadow = 2129517346,
}
-- the Supporter pass: the Duskfire slash and the Lanternlight aura
Monetization.SupporterPass = 2132825229 -- Game Pass "Supporter"

-- ===== the Store ============================================================
-- Developer Products are bought again and again (shards, Echoes, consumables);
-- Game Passes are bought once. Create each one on the Creator Dashboard
-- (Monetization -> Developer Products / Passes), set the suggested Robux price,
-- and paste its ID in place of the 0. Until then the item shows "Coming soon".
-- Every item is a specific, named thing with its price shown: nothing random.

export type Product = {
	Id: string, Name: string, Blurb: string, Icon: string, Color: Color3,
	Section: string, Price: number, ProductId: number,
	Grant: { Shards: number?, Echoes: number?, Feathers: number?, DeepStarts: number? },
	Badge: string?,
}
Monetization.Products = {
	-- Soul Shards: the Soul Tree's currency. Bosses and geodes still give them
	-- free; these are for players who'd rather not wait.
	{ Id = "Shards5", Name = "Pouch of Shards", Blurb = "5 Soul Shards for the Soul Tree.", Icon = "gem",
		Color = Color3.fromRGB(140, 220, 255), Section = "Shards", Price = 149, ProductId = 3749122485, Grant = { Shards = 5 } },
	{ Id = "Shards15", Name = "Satchel of Shards", Blurb = "15 Soul Shards. Enough for an ability's Awakening.", Icon = "gem",
		Color = Color3.fromRGB(140, 220, 255), Section = "Shards", Price = 399, ProductId = 3749122752, Grant = { Shards = 15 }, Badge = "Popular" },
	{ Id = "Shards40", Name = "Chest of Shards", Blurb = "40 Soul Shards: a whole branch of the tree.", Icon = "chest",
		Color = Color3.fromRGB(140, 220, 255), Section = "Shards", Price = 1499, ProductId = 3749123360, Grant = { Shards = 40 } },
	-- Echoes: the castle currency (Echo Forge, heroes, Smith, Wardrobe)
	{ Id = "Echoes1000", Name = "Handful of Echoes", Blurb = "1,000 Echoes for the Forge, the Smith and the Wardrobe.", Icon = "coin",
		Color = Color3.fromRGB(190, 150, 255), Section = "Echoes", Price = 49, ProductId = 3749123542, Grant = { Echoes = 1000 } },
	{ Id = "Echoes3000", Name = "Purse of Echoes", Blurb = "3,000 Echoes.", Icon = "coin",
		Color = Color3.fromRGB(190, 150, 255), Section = "Echoes", Price = 129, ProductId = 3749123602, Grant = { Echoes = 3000 }, Badge = "Popular" },
	{ Id = "Echoes8000", Name = "Coffer of Echoes", Blurb = "8,000 Echoes.", Icon = "chest",
		Color = Color3.fromRGB(190, 150, 255), Section = "Echoes", Price = 299, ProductId = 3749123174, Grant = { Echoes = 8000 }, Badge = "Best value" },
	-- consumables
	{ Id = "Feather1", Name = "Phoenix Feather", Blurb = "When you'd die, a feather burns and you rise at half health. One per run.", Icon = "wing",
		Color = Color3.fromRGB(255, 150, 70), Section = "Run aids", Price = 25, ProductId = 3749123664, Grant = { Feathers = 1 } },
	{ Id = "Feather5", Name = "Bundle of Feathers", Blurb = "5 Phoenix Feathers.", Icon = "wing",
		Color = Color3.fromRGB(255, 150, 70), Section = "Run aids", Price = 99, ProductId = 3749123857, Grant = { Feathers = 5 }, Badge = "Save 20%" },
	{ Id = "DeepStart1", Name = "Descent Key", Blurb = "Start a run past a boss you've already beaten, with levels to match.", Icon = "scroll",
		Color = Color3.fromRGB(120, 230, 160), Section = "Run aids", Price = 49, ProductId = 3749123924, Grant = { DeepStarts = 1 } },
	{ Id = "DeepStart5", Name = "Ring of Descent Keys", Blurb = "5 Descent Keys.", Icon = "scroll",
		Color = Color3.fromRGB(120, 230, 160), Section = "Run aids", Price = 199, ProductId = 3749123985, Grant = { DeepStarts = 5 }, Badge = "Save 20%" },
	-- sold only from the Soul Tree's reset button (its section isn't a store tab)
	{ Id = "SoulReset", Name = "Soul Rewind", Blurb = "Reset your Soul Tree. Every shard spent comes back.", Icon = "scroll",
		Color = Color3.fromRGB(140, 220, 255), Section = "Services", Price = 49, ProductId = 3749621401, Grant = { SoulReset = true } },
}
function Monetization.product(id: string)
	for _, p in Monetization.Products do if p.Id == id then return p end end
	return nil
end
Monetization.SECTIONS = { "Shards", "Echoes", "Run aids", "Passes" }

export type Pass = { Id: string, Name: string, Blurb: string, Icon: string, Color: Color3, Price: number, PassId: number }
Monetization.Passes = {
	{ Id = "Grimoire", Name = "Grimoire of Echoes", Icon = "book", Color = Color3.fromRGB(200, 140, 255), Price = 399, PassId = 2128845246,
		Blurb = "Give any hero any signature ability: a Warrior who calls Meteor, a Mage with Shadowstep." },
	{ Id = "Armory", Name = "Exalted Armory", Icon = "sword", Color = Color3.fromRGB(255, 205, 110), Price = 499, PassId = 2130245631,
		Blurb = "Seven Exalted weapons for every hero's armory, each with its own look. Epic-tier: dungeon finds still go further." },
	{ Id = "EchoBoost", Name = "Echo Lantern", Icon = "star", Color = Color3.fromRGB(190, 150, 255), Price = 299, PassId = 2130143682,
		Blurb = "+50% Echoes from every run, forever." },
}

-- the Descent Key's starting floors: the first floor after each boss
function Monetization.deepStartFloors(bestFloor: number): { number }
	local out = {}
	local f = 6
	while f <= (bestFloor or 0) do
		table.insert(out, f)
		f += 5
	end
	return out
end
Monetization.FEATHER_HEAL = 0.5
Monetization.ECHO_BOOST = 1.5

function Monetization.productByRobloxId(productId: number): Product?
	if productId == 0 then return nil end
	for _, p in Monetization.Products do if p.ProductId == productId then return p end end
	return nil
end
function Monetization.pass(id: string): Pass?
	for _, p in Monetization.Passes do if p.Id == id then return p end end
	return nil
end

function Monetization.isGated(classId: string): boolean
	return Monetization.ClassGamePass[classId] ~= nil
end

function Monetization.gamePassId(classId: string): number?
	return Monetization.ClassGamePass[classId]
end

-- a list of {classId, passId} for all configured gated classes
function Monetization.allGated(): { { classId: string, passId: number } }
	local out = {}
	for classId, passId in Monetization.ClassGamePass do
		table.insert(out, { classId = classId, passId = passId })
	end
	return out
end

return Monetization
