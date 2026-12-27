--!strict
-- PrestigeService
-- The server side of Shared/Prestige: who may prestige, the marks a run starts
-- with, and the rank other players see over a hero's head. RunManager ends the
-- run itself (RunManager:PrestigeRun / PrestigeSavedRun).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Prestige = require(ReplicatedStorage.Shared.Prestige)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Net = require(ReplicatedStorage.Shared.Net)

local PrestigeService = {}
local services

-- What the rest site, the dawn and the lobby offer for this run (a live run or
-- a saved one). `why` says what is missing when it can't be taken yet.
function PrestigeService:InfoFor(player: Player, run)
	local profile = services.DataService:Get(player)
	if not profile or not run or not run.ClassId then return nil end
	local rank = Prestige.of(profile.Prestige, run.ClassId)
	local need = Prestige.floorFor(rank + 1)
	local why: string? = nil
	if rank >= Prestige.MAX then
		why = "Highest rank reached"
	elseif run.Daily then
		why = "Not in the Daily Descent"
	elseif run.Contest then
		why = "Not in a weekly run"
	elseif run.KeyStart then
		why = "Only runs from floor 1 count"
	elseif (run.Floor or 0) < need then
		why = ("Clear floor %d for rank %d"):format(need, rank + 1)
	end
	local class = Classes[run.ClassId]
	return { rank = rank, next = rank + 1, max = Prestige.MAX, floor = need, ready = why == nil, why = why,
		className = class and class.Name or run.ClassId }
end

-- take the next rank with this mark; false when it isn't allowed
function PrestigeService:Take(player: Player, run, markId: string): boolean
	local mark = Prestige.ById[markId]
	local profile = services.DataService:Get(player)
	local info = PrestigeService:InfoFor(player, run)
	if not mark or not profile or not info or not info.ready then return false end
	local _, marks = Prestige.of(profile.Prestige, run.ClassId)
	marks = table.clone(marks)
	marks[markId] = (marks[markId] or 0) + 1
	if type(profile.Prestige) ~= "table" then profile.Prestige = {} end
	profile.Prestige[run.ClassId] = { Rank = info.next, Marks = marks }
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("<b>Prestige %d.</b> %s takes the %s: %s, for good."):format(info.next, info.className, mark.Name, mark.Text),
		rarity = "Legendary", icon = mark.Icon,
	})
	if services.Analytics then services.Analytics:Custom(player, "Prestige", info.next) end
	return true
end

-- the marks a run starts with; returns the rank, which toughens its foes
function PrestigeService:ApplyToRun(profile, classId: string, modifiers): number
	local rank, marks = Prestige.of(profile.Prestige, classId)
	modifiers.DamageMult *= 1 + Prestige.ById.Might.Per * (marks.Might or 0)
	modifiers.MaxHealthMult *= 1 + Prestige.ById.Vigor.Per * (marks.Vigor or 0)
	return rank
end

function PrestigeService:EchoMult(player: Player, classId: string): number
	local profile = services.DataService:Get(player)
	return profile and Prestige.echoMult(profile.Prestige, classId) or 1
end

-- the rank before the hero's name, for everyone to see
function PrestigeService:Badge(player: Player)
	local profile = services.DataService:Get(player)
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not profile or not hum then return end
	local rank = Prestige.of(profile.Prestige, services.RunManager:GetSelectedClass(player))
	player:SetAttribute("Prestige", rank > 0 and rank or nil)
	-- the title of a feat they chose, or the one they share with a friend of the party
	local title = services.FeatService:TitleFor(player) or services.BondService:TitleFor(player)
	hum.DisplayName = (rank > 0 and ("★%d "):format(rank) or "") .. player.DisplayName .. (title and ", " .. title or "")
end

function PrestigeService:Init(s)
	services = s
end

return PrestigeService
