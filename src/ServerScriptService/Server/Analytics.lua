--!strict
-- Analytics
-- Wraps Roblox AnalyticsService so the Creator Dashboard can answer the
-- launch questions: where do new players drop off, how deep do runs go,
-- what kills people, and where do Echoes come from and go.
--
-- Events only record from a published place, on the server. In Studio every
-- call is a no-op, so nothing here changes gameplay. Each call is wrapped in
-- pcall: analytics must never break a run.
--
-- Dashboards:
--   Funnels > Onboarding   first session, steps below
--   Funnels > Run Depth    one session per run, one step per floor reached
--   Economy > Echoes       every Echo gained or spent, by transaction type
--   Custom  > RunEnd       value = floor reached; fields class, reason, killer
--   Custom  > RoomCleared  rooms cleared per run (value), batched at run end

local AnalyticsService = game:GetService("AnalyticsService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")

local ServerEvents = require(ServerScriptService.Server.ServerEvents)
local GameConfig = require(game:GetService("ReplicatedStorage").Shared.GameConfig)

local Analytics = {}

local services: any = nil

-- Onboarding steps. Numbers are permanent: append, never renumber.
Analytics.ONBOARDING = {
	Joined = 1,
	IntroFinished = 2,
	FirstRunStarted = 3,
	FirstRoomCleared = 4,
	ReachedFloor2 = 5,
	ReachedFloor3 = 6,
	ReachedBossFloor = 7,
	DefeatedFirstBoss = 8,
	FinishedFirstRun = 9,
	StartedSecondRun = 10,
}
local STEP_NAMES = {}
for name, n in Analytics.ONBOARDING do
	-- "ReachedFloor2" -> "Reached Floor2"; readable enough in the dashboard
	STEP_NAMES[n] = (name:gsub("(%l)(%u)", "%1 %2"))
end

local RUN_FUNNEL = "Run Depth"
local MAX_FUNNEL_FLOOR = 60 -- steps 1..60; deeper floors share the last step

local runSessions: { [Player]: string } = {}
local roomsCleared: { [Player]: number } = {}

local function F(a: string?, b: string?, c: string?)
	local t = {}
	if a then t[Enum.AnalyticsCustomFieldKeys.CustomField01.Name] = a end
	if b then t[Enum.AnalyticsCustomFieldKeys.CustomField02.Name] = b end
	if c then t[Enum.AnalyticsCustomFieldKeys.CustomField03.Name] = c end
	return t
end

-- Studio never sends events, it only prints a line per call; skip them there
-- so the Output stays readable. Set the workspace attribute AnalyticsInStudio
-- to true to see them while testing.
local IS_STUDIO = game:GetService("RunService"):IsStudio()

local function safe(fn: (...any) -> (), ...)
	if IS_STUDIO and not workspace:GetAttribute("AnalyticsInStudio") then return end
	local ok, err = pcall(fn, ...)
	if not ok then warn("[Analytics] " .. tostring(err)) end
end

-- Only new players feed the onboarding funnel. Repeats are ignored by Roblox
-- anyway, but each call still uses rate limit.
local function isNewcomer(player: Player): boolean
	local profile = services and services.DataService:Get(player)
	return profile ~= nil and (profile.TotalRuns or 0) < 2
end

function Analytics:Onboarding(player: Player, step: number)
	if not isNewcomer(player) then return end
	safe(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, step, STEP_NAMES[step])
	end)
end

-- Echo bookkeeping. Call AFTER profile.Echoes has changed; delta > 0 is a
-- gain, delta < 0 a spend. kind: "Gameplay", "Shop", "TimedReward", ...
function Analytics:Echoes(player: Player, delta: number, kind: string, sku: string?)
	if delta == 0 then return end
	local profile = services and services.DataService:Get(player)
	if not profile then return end
	safe(function()
		AnalyticsService:LogEconomyEvent(
			player,
			delta > 0 and Enum.AnalyticsEconomyFlowType.Source or Enum.AnalyticsEconomyFlowType.Sink,
			"Echoes",
			math.abs(delta),
			profile.Echoes or 0,
			kind,
			sku
		)
	end)
end

function Analytics:Custom(player: Player, name: string, value: number?, fields: any?)
	safe(function()
		AnalyticsService:LogCustomEvent(player, name, value or 1, fields)
	end)
end

function Analytics:RoomCleared(player: Player)
	roomsCleared[player] = (roomsCleared[player] or 0) + 1
	if roomsCleared[player] == 1 then
		Analytics:Onboarding(player, Analytics.ONBOARDING.FirstRoomCleared)
	end
end

local function runStep(player: Player, floor: number)
	local id = runSessions[player]
	if not id then return end
	local step = math.clamp(floor, 1, MAX_FUNNEL_FLOOR)
	safe(function()
		AnalyticsService:LogFunnelStepEvent(player, RUN_FUNNEL, id, step, "Floor " .. step)
	end)
end

function Analytics:Init(s)
	services = s

	ServerEvents.RunStarted:Connect(function(player: Player, runState)
		local profile = services.DataService:Get(player)
		local runs = profile and profile.TotalRuns or 0
		if runs == 0 then
			Analytics:Onboarding(player, Analytics.ONBOARDING.FirstRunStarted)
		elseif runs == 1 then
			Analytics:Onboarding(player, Analytics.ONBOARDING.StartedSecondRun)
		end
		runSessions[player] = HttpService:GenerateGUID(false)
		roomsCleared[player] = 0
		-- floor 1 is logged by the FloorReached that StartRun fires next
	end)

	ServerEvents.FloorReached:Connect(function(player: Player, floor: number)
		runStep(player, floor)
		if floor == 2 then
			Analytics:Onboarding(player, Analytics.ONBOARDING.ReachedFloor2)
		elseif floor == 3 then
			Analytics:Onboarding(player, Analytics.ONBOARDING.ReachedFloor3)
		end
		if GameConfig.IsBossFloor(floor) then
			Analytics:Onboarding(player, Analytics.ONBOARDING.ReachedBossFloor)
		end
	end)

	ServerEvents.BossDied:Connect(function(_model, killer: Player?)
		if killer then
			Analytics:Onboarding(killer, Analytics.ONBOARDING.DefeatedFirstBoss)
		end
	end)

	ServerEvents.RunEnded:Connect(function(player: Player, summary)
		local profile = services.DataService:Get(player)
		local last = profile and profile.LastRun or {}
		-- TotalRuns was already bumped, so the first run ends at 1
		if profile and (profile.TotalRuns or 0) <= 1 then
			Analytics:Onboarding(player, Analytics.ONBOARDING.FinishedFirstRun)
		end
		Analytics:Custom(player, "RunEnd", summary.floor or 0, F(
			"Class - " .. tostring(last.class or "?"),
			"Reason - " .. tostring(last.reason or "?"),
			"Killer - " .. tostring(last.killedBy or "none")
		))
		Analytics:Custom(player, "RoomCleared", roomsCleared[player] or 0, F("Class - " .. tostring(last.class or "?")))
		runSessions[player] = nil
		roomsCleared[player] = nil
	end)

	Players.PlayerAdded:Connect(function(player)
		-- wait for the profile so isNewcomer can tell
		for _ = 1, 40 do
			if services.DataService:Get(player) then break end
			task.wait(0.25)
		end
		Analytics:Onboarding(player, Analytics.ONBOARDING.Joined)
	end)

	Players.PlayerRemoving:Connect(function(player)
		runSessions[player] = nil
		roomsCleared[player] = nil
	end)
end

return Analytics
