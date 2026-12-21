--!strict
-- LairService
-- What a hero can do in a beaten boss's lair, besides pass through it:
--   the Boss's Hoard   Echoes, once per UTC day
--   three keepsakes    a few Echoes each and a line of the story, once ever,
--                      with a bonus for finding all three of a lair
--   the plaque         the hero's own record, read back to them
-- A lair is shared by everyone in the server, so all of it is kept per hero, in
-- profile.Lair: { HoardDay, Keeps = { ["band_i"] = true }, Sets = { ["band"] = true } }.
-- Keys are strings because a DataStore can't hold a table with gaps in it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)
local Daily = require(ReplicatedStorage.Shared.Daily)
local LairLore = require(script.Parent.LairLore)

local LairService = {}

local KEEPSAKES = 3

local function notify(player: Player, text: string, rarity: string)
	Net:Get(Net.Names.Notify):FireClient(player, { text = text, rarity = rarity })
end

-- the hero's lair book, made on first use (profiles from before it existed)
local function bookOf(profile)
	local b = profile.Lair
	if type(b) ~= "table" then b = {}; profile.Lair = b end
	b.HoardDay = b.HoardDay or 0
	b.Keeps = b.Keeps or {}
	b.Sets = b.Sets or {}
	return b
end

-- the hero's profile, unless they are in a run (then nothing here is theirs to touch)
local function profileOf(services, player: Player)
	if not services or services.RunManager:GetRunState(player) then return nil end
	return services.DataService:Get(player)
end

local function pay(services, player: Player, profile, echoes: number, sku: string)
	profile.Echoes = (profile.Echoes or 0) + echoes
	if services.Analytics then services.Analytics:Echoes(player, echoes, "Gameplay", sku) end
end

-- sync first: the save waits on the DataStore
local function keep(services, player: Player)
	services.PlayerManager:SyncProfile(player)
	services.DataService:Save(player)
end

local function untilRefill(): string
	local left = Daily.secondsLeft()
	local h, m = math.floor(left / 3600), math.ceil((left % 3600) / 60)
	if m == 60 then h += 1; m = 0 end
	return h > 0 and ("%dh %dm"):format(h, m) or ("%dm"):format(m)
end

function LairService.openHoard(services, player: Player, band: number)
	local profile = profileOf(services, player)
	if not profile then return end
	local book = bookOf(profile)
	local day = Daily.day()
	if book.HoardDay == day then
		notify(player, ("You've had your share for today. The hoard fills again in <b>%s</b>."):format(untilRefill()), "Common")
		return
	end
	book.HoardDay = day
	local echoes = LairLore.hoardEchoes(band)
	pay(services, player, profile, echoes, "LairHoard")
	notify(player, ("<b>%s's Hoard</b>  +%d Echoes. It fills again tomorrow."):format(LairLore.Lairs[band].title, echoes), "Epic")
	keep(services, player)
end

function LairService.takeKeepsake(services, player: Player, band: number, i: number)
	local profile = profileOf(services, player)
	local item = LairLore.Lairs[band].keeps[i]
	if not profile or not item then return end
	local book = bookOf(profile)
	local key = band .. "_" .. i
	local new = not book.Keeps[key]
	book.Keeps[key] = true
	local found = 0
	for k = 1, KEEPSAKES do
		if book.Keeps[band .. "_" .. k] then found += 1 end
	end
	local echoes = LairLore.keepsakeEchoes(band)
	-- found before: the story can still be read again
	notify(player, ("<b>%s</b>  %d/%d%s\n%s"):format(item.name, found, KEEPSAKES, new and ("  +%d Echoes"):format(echoes) or "", item.lore), new and "Rare" or "Common")
	if not new then return end
	pay(services, player, profile, echoes, "LairKeepsake")
	local set = tostring(band)
	if found >= KEEPSAKES and not book.Sets[set] then
		book.Sets[set] = true
		local bonus = LairLore.setEchoes(band)
		pay(services, player, profile, bonus, "LairKeepsakeSet")
		notify(player, ("<b>All three keepsakes found.</b> This lair has no more secrets from you.  +%d Echoes"):format(bonus), "Legendary")
	end
	keep(services, player)
end

function LairService.readPlaque(services, player: Player, band: number)
	local profile = profileOf(services, player)
	if not profile then return end
	local best, wins = profile.BestFloor or 0, profile.Wins or 0
	local text = ("<b>%s</b>\nYour deepest descent: floor %d."):format(LairLore.Lairs[band].title, best)
	if wins > 0 then text ..= (" Full descents won: %d."):format(wins) end
	notify(player, text, "Rare")
end

local function prompt(on: BasePart, action: string, object: string, hold: number, fn: (Player) -> ())
	local pr = Instance.new("ProximityPrompt")
	pr.ActionText = action
	pr.ObjectText = object
	pr.HoldDuration = hold
	pr.KeyboardKeyCode = Enum.KeyCode.F -- E already works the stations
	pr.MaxActivationDistance = 11
	pr.RequiresLineOfSight = false
	pr.Parent = on
	pr.Triggered:Connect(fn)
end

-- put the prompts on a freshly built lair. `get` returns the services, which
-- may not be there yet when a lair is built in Studio just to look at it.
function LairService.wire(band: number, lair, get: () -> any)
	prompt(lair.hoard, "Take your share", "The Boss's Hoard", 0.8, function(player)
		LairService.openHoard(get(), player, band)
	end)
	for i, stone in lair.keeps do
		prompt(stone, "Pick up", LairLore.Lairs[band].keeps[i].name, 0.5, function(player)
			LairService.takeKeepsake(get(), player, band, i)
		end)
	end
	prompt(lair.plaque, "Read", "Your record", 0.2, function(player)
		LairService.readPlaque(get(), player, band)
	end)
end

return LairService
