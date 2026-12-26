--!strict
-- ClientMain (LocalScript bootstrap)
-- Boots the client: builds the UI, wires every server->client remote to the right
-- controller, and shares a tiny `ctx` table so controllers can read run state.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Net = require(ReplicatedStorage.Shared.Net)
local LightScenes = require(ReplicatedStorage.Shared.LightScenes)

local controllers = script.Parent
local UIController = require(controllers.UIController)
local InputController = require(controllers.InputController)
local CombatFeedback = require(controllers.CombatFeedback)
local Effects = require(controllers.Effects)
local EquipmentController = require(controllers.EquipmentController)
local EnemyAnimator = require(controllers.EnemyAnimator)
local ShadeBody = require(controllers.ShadeBody)
local Bobber = require(controllers.Bobber)
local ProjectileController = require(controllers.ProjectileController)
local BossBar = require(controllers.BossBar)
local SoulTreeUI = require(controllers.SoulTreeUI)
local StoreUI = require(controllers.StoreUI)
local OfferController = require(controllers.OfferController)
local AudioController = require(controllers.AudioController)
local IntroCinematic = require(controllers.IntroCinematic)
local Tutorial = require(controllers.Tutorial)
local HubBanter = require(controllers.HubBanter)
local PerfController = require(controllers.PerfController)
local RestUI = require(controllers.RestUI)
local VitalsFX = require(controllers.VitalsFX)
local HubLife = require(controllers.HubLife)
local UISkin = require(controllers.UISkin)
local AdminUI = require(controllers.AdminUI)
local PartyUI = require(controllers.PartyUI)
local WeaponBagUI = require(controllers.WeaponBagUI)
local FloorTitle = require(controllers.FloorTitle)
local ViewClear = require(controllers.ViewClear)
local GoalPanel = require(controllers.GoalPanel)
local CampUI = require(controllers.CampUI)
local StairPanel = require(controllers.StairPanel)
local YardPanel = require(controllers.YardPanel)
local SignalUI = require(controllers.SignalUI)
local DarkEyes = require(controllers.DarkEyes)
local LampEffects = require(controllers.LampEffects)
local LootPrompts = require(controllers.LootPrompts)
local WaterSheen = require(controllers.WaterSheen)
local TrophyShelf = require(controllers.TrophyShelf)

-- shared client context
local ctx = {
	state = { inRun = false },
	flashFrame = nil,
}

-- init order: UI first (creates the ScreenGui others attach to)
UISkin.Init() -- before the UI is built: dresses every menu as it appears
UIController:Init(ctx)
CombatFeedback:Init(ctx)
Effects:Init(ctx)
EquipmentController:Init(ctx)
AudioController:Init(ctx) -- after Equipment: wraps ctx.triggerSwing
IntroCinematic:Init(ctx)
EnemyAnimator:Init()
ShadeBody:Init(ctx) -- after Equipment: it holds the shade's weapon
Bobber:Init()
ProjectileController:Init()
BossBar:Init()
SoulTreeUI:Init(ctx)
StoreUI:Init(ctx)
OfferController:Init(ctx)
InputController:Init(ctx)
Tutorial:Init(ctx) -- after Input: wraps ctx.onAction
HubBanter:Init(ctx)
PerfController:Init()
RestUI:Init()
VitalsFX:Init()
HubLife:Init()
AdminUI:Init()
PartyUI:Init(ctx)
WeaponBagUI:Init(ctx)
FloorTitle:Init()
ViewClear:Init()
GoalPanel:Init()
CampUI:Init()
StairPanel:Init()
YardPanel:Init()
SignalUI:Init(ctx)
DarkEyes:Init()
LampEffects:Init()
LootPrompts:Init()
WaterSheen:Init()
TrophyShelf:Init()

-- no auto-jump on phones (the server sets it too; the client owns movement)
local function noAutoJump(char: Model)
	local hum = char:WaitForChild("Humanoid", 10)
	if hum and hum:IsA("Humanoid") then hum.AutoJumpEnabled = false end
end
if Players.LocalPlayer.Character then task.spawn(noAutoJump, Players.LocalPlayer.Character) end
Players.LocalPlayer.CharacterAdded:Connect(noAutoJump)

-- ===== wire server -> client remotes =====
local function on(remoteName: string, handler: (...any) -> ())
	Net:Get(remoteName).OnClientEvent:Connect(function(...)
		local ok, err = pcall(handler, ...)
		if not ok then warn(("[client %s] %s"):format(remoteName, tostring(err))) end
	end)
end

on(Net.Names.UpdateHUD, function(d) UIController:UpdateHUD(d) end)
on(Net.Names.ShowUpgradeChoices, function(choices)
	AudioController:Play("Chime")
	UIController:ShowUpgradeChoices(choices, Tutorial:BoonWord())
end)
on(Net.Names.CombatFeedback, function(d)
	CombatFeedback:Handle(d)
	AudioController:OnCombatFeedback(d)
end)
on(Net.Names.Notify, function(d) UIController:Notify(d) end)
-- the light follows this player, not whoever moved last
on(Net.Names.LightScene, function(d)
	if d.kind == "cave" then LightScenes.cave(d.floor, d.gloom, PerfController.low()) else LightScenes.hub() end
end)
on(Net.Names.QuestUpdate, function(list) UIController:UpdateQuests(list) end)
-- the hero is held while the next floor is built: black until it stands
on(Net.Names.FloorSoon, function(d) FloorTitle:Soon(d.floor, d.dark) end)
on(Net.Names.FloorChanged, function(d)
	ctx.state.yard = d.practice == true
	if d.practice then FloorTitle:Hide() else FloorTitle:Show(d.floor, d.dark) end
	-- a friend may have moved the party on while these questions were open here
	RestUI:CloseRest()
	UIController:CloseDawn()
	UIController:OnFloorChanged(d)
	AudioController:OnFloorChanged(d)
	-- tell the server once the new floor is under our feet, so it lets go of us
	task.spawn(function()
		local params = RaycastParams.new()
		for _ = 1, 60 do
			local char = Players.LocalPlayer.Character
			local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				params.FilterDescendantsInstances = { char }
				if workspace:Raycast(root.Position, Vector3.new(0, -16, 0), params) then break end
			end
			task.wait(0.1)
		end
		Net:Get(Net.Names.FloorReady):FireServer()
	end)
end)
on(Net.Names.RunEnded, function(d)
	FloorTitle:Hide()
	RestUI:CloseRest()
	RestUI:CloseLobby()
	AudioController:SetInRun(false)
	UIController:ShowRunEnd(d)
	OfferController:OnRunEnd(d)
end)
local introChecked = false
on(Net.Names.ProfileSync, function(profile)
	ctx.profile = profile
	UIController:RefreshHub(profile)
	Tutorial:SetProfile(profile)
	HubBanter:SetProfile(profile)
	-- a hero's first visit opens with the story, then the hero pick
	if not introChecked then
		introChecked = true
		local function pickHero()
			if not profile.heroPicked and not ctx.state.inRun then
				UIController:ShowHeroPick(profile)
			end
		end
		if not profile.seenIntro and not ctx.state.inRun then
			task.spawn(function()
				IntroCinematic:Play(function()
					Net:Get(Net.Names.MarkIntroSeen):FireServer()
				end)
				pickHero()
			end)
		else
			pickHero()
		end
	end
end)
on(Net.Names.PlayEffect, function(d)
	Effects:Handle(d)
	AudioController:OnEffect(d)
end)
on(Net.Names.Minimap, function(d) UIController:UpdateMinimap(d) end)
on(Net.Names.OpenShop, function(d) UIController:ShowShop(d) end)
on(Net.Names.SoulData, function(d) SoulTreeUI:Show(d) end)
on(Net.Names.StoreData, function(d)
	OfferController:SetStoreData(d)
	StoreUI:Show(d)
end)
on(Net.Names.OpenHub, function(d)
	AudioController:SetInRun(false)
	if d and d.focus == "smith" then
		UIController:ShowGear("wares")
		return
	end
	if d and d.focus == "news" then
		UIController:ShowNews()
		return
	end
	if d and (d.focus == "codex" or d.focus == "mastery") then
		UIController:ShowCodex(d.focus == "mastery" and "Mastery" or nil)
		return
	end
	if d and d.focus == "forge" then
		UIController:ShowForge()
		return
	end
	if d and d.focus == "trophies" then
		UIController:ShowTrophies()
		return
	end
	UIController:ShowHub()
end)
on(Net.Names.ShowRespawnChoice, function(d) UIController:ShowRespawnChoice() end)
on(Net.Names.ShowDawn, function(d) UIController:ShowDawnChoice(d) end)
-- rest sites every 10 floors, and the lobbies for saved runs
on(Net.Names.RestOffer, function(d)
	StoreUI:Close()
	RestUI:ShowRest(d)
end)
on(Net.Names.SanctuaryInfo, function(d)
	AudioController:SetInRun(false)
	UIController:HideHub()
	RestUI:ShowLobby(d)
end)
on(Net.Names.UpdateHUD, function() RestUI:CloseLobby() end)

print("[RoguelikeRPG] Client booted.")
