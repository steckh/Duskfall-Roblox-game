-- UIController: the way in to the screens. It holds what they share, makes the
-- ScreenGui they live in, and passes on what the server and the other
-- controllers ask for. The screens themselves:
--   HubUI         the castle's home screen, the first hero pick
--   CastleUI      Forge, Quests, Run options, Daily, Settings
--   BountyUI      the goals of the day and the week
--   GearUI        Gear, Armory
--   CollectionUI  Wardrobe, Codex
--   TrophyUI      the shelf of bosses beaten
--   NewsUI        what changed in each update
--   HudUI         the HUD of a run, notices
--   RunUI         boon pick, shop, build, run end, dawn
--   PrestigeUI    giving a run up for a Mark
-- They are drawn with UIKit; colours and fonts come from Shared/Theme.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Pacts = require(ReplicatedStorage.Shared.Pacts)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local BountyUI = require(script.Parent.BountyUI)
local CastleUI = require(script.Parent.CastleUI)
local CollectionUI = require(script.Parent.CollectionUI)
local TrophyUI = require(script.Parent.TrophyUI)
local GearUI = require(script.Parent.GearUI)
local HubUI = require(script.Parent.HubUI)
local HudUI = require(script.Parent.HudUI)
local NewsUI = require(script.Parent.NewsUI)
local PrestigeUI = require(script.Parent.PrestigeUI)
local RunUI = require(script.Parent.RunUI)
local SoulTreeUI = require(script.Parent.SoulTreeUI)
local StoreUI = require(script.Parent.StoreUI)
local StrangerUI = require(script.Parent.StrangerUI)
local UIKit = require(script.Parent.UIKit)

local UIController = {}
local ctx: any

-- what the screens share
local S: any = {
	ui = UIController,
	gui = nil, -- the ScreenGui
	ctx = nil,
	profile = nil, -- the last ProfileSync
	hero = nil, -- the hero runs start with
	pacts = {}, -- [pactId] = true for the next run
	seedText = "", -- for the next run
	boons = {}, -- [boonId] = stacks, this run
}

-- a hero's entry in the profile
function S.class(id: string?): any
	for _, c in S.profile and S.profile.classes or {} do
		if c.id == id then return c end
	end
	return nil
end

-- the chosen hero, else the first one unlocked
function S.heroToStart(): string?
	if S.hero then return S.hero end
	for _, c in S.profile and S.profile.classes or {} do
		if c.unlocked then return c.id end
	end
	return nil
end

function S.heat(): number
	local n = 0
	for _, p in Pacts.List do
		if S.pacts[p.Id] then n += p.Heat end
	end
	return n
end

function S.optionsChanged() HubUI.OptionsChanged() end
function S.heroChanged() HubUI.HeroChanged() end

-- ===== the castle =====

function UIController:RefreshHub(profile: any)
	if not profile then return end
	local first = S.profile == nil
	S.profile = profile
	if first then CastleUI.ApplySettings(profile.settings) end
	if not S.hero then S.hero = profile.selectedClass end
	HubUI.Refresh()
	CastleUI.Refresh()
	GearUI.Refresh()
	CollectionUI.Refresh()
	TrophyUI.Refresh()
end

function UIController:ShowHub(hero: string?)
	if ctx.state.choosingUpgrade then RunUI.CloseBoons() end -- (the run ended under it)
	HudUI.Show(false)
	HudUI.ClearMap()
	ctx.state.inRun = false
	HubUI.Show(hero)
end

function UIController:HideHub()
	if ctx.state.choosingUpgrade then RunUI.CloseBoons() end
	HubUI.Hide()
	HudUI.Show(false)
	ctx.state.inRun = false
end

function UIController:EnterCastle()
	UIController:HideHub()
end

function UIController:ShowHeroPick(profile: any, onDone: (() -> ())?)
	HubUI.ShowPick(profile, onDone)
end

function UIController:ShowForge() CastleUI.ShowForge() end
function UIController:ShowQuests() CastleUI.ShowQuests() end
function UIController:ShowBounties() BountyUI.Show() end
function UIController:Practice() HubUI.Practice() end
function UIController:ShowPacts() CastleUI.ShowOptions() end
function UIController:ShowDaily(which: string?) CastleUI.ShowDaily(which) end
function UIController:FillDailyBoard(d: any) CastleUI.FillDailyBoard(d) end
function UIController:ShowSettings() CastleUI.ShowSettings() end
function UIController.ApplySettings(s: any) CastleUI.ApplySettings(s) end
function UIController:ShowGear(mode: string?) GearUI.ShowGear(mode) end
function UIController:ShowArmory(classInfo: any) GearUI.ShowArmory(classInfo) end
function UIController:ShowWardrobe(kind: string?) CollectionUI.ShowWardrobe(kind) end
function UIController:ShowCodex(tab: string?) CollectionUI.ShowCodex(tab) end
function UIController:ShowTrophies() TrophyUI.Show() end
function UIController:ShowNews() NewsUI.Show() end

-- ===== a run =====

function UIController:UpdateHUD(d: any)
	-- the summary is up: this run is over
	if RunUI.IsEnding() then return end
	if not ctx.state.inRun then
		ctx.state.inRun = true
		HubUI.Hide()
		HubUI.ClosePick()
		CastleUI.CloseAll()
		GearUI.CloseAll()
		CollectionUI.CloseAll()
		TrophyUI.Close()
		NewsUI.Close()
		BountyUI.Close()
		-- a party's leader may start while these are open
		SoulTreeUI:Close()
		StoreUI:Close()
		HudUI.Show(true)
		-- the run has begun: whatever is left of the intro is in the way
		if ctx.intro and ctx.intro:IsPlaying() then ctx.intro:Stop() end
	end
	HudUI.Update(d)
	if d.boons then
		S.boons = d.boons
		RunUI.BoonsChanged()
	end
end

function UIController:UpdateMinimap(d: any) HudUI.UpdateMinimap(d) end

function UIController:UpdateQuests(list: { any })
	HudUI.UpdateQuests(list)
	CastleUI.UpdateQuests(list)
end

function UIController:OnFloorChanged(d: any)
	RunUI.NewFloor()
	if (d.healed or 0) > 0 then UIController:Toast(("The way down mends you: +%d%% health."):format(d.healed), "Uncommon", "heartplus") end
	if d.isBoss then UIController:Toast(("Floor %d: a boss waits here."):format(d.floor), "Epic", "crown") end
end

function UIController:ShowShop(d: any) RunUI.ShowShop(d) end
-- (the Store lies over every other window: it gives way to one that needs an answer)
function UIController:ShowUpgradeChoices(d: any, word: string?)
	StoreUI:Close()
	RunUI.ShowBoons(d, word)
end
function UIController:ShowBuild() RunUI.ShowBuild() end
function UIController:ShowDawnChoice(d: any)
	StoreUI:Close()
	RunUI.ShowDawn(d)
end
-- a friend answered for the party: the question is settled
function UIController:CloseDawn()
	PrestigeUI.Close()
	RunUI.CloseDawn()
end
function UIController:ShowRespawnChoice()
	StoreUI:Close()
	RunUI.ShowRespawn()
end

function UIController:ShowRunEnd(d: any)
	ctx.state.inRun = false
	HudUI.Show(false)
	StoreUI:Close()
	RunUI.ShowEnding(d)
end

-- ===== the HUD, for the other controllers =====

-- the in-run HUD, for the party's rows and the weapon bag to live in
function UIController:HudFrame(): Frame
	return HudUI.Frame()
end
-- `h` px of party rows sit under the vitals: what is below moves down
function UIController:SetPartyRows(h: number) HudUI.SetPartyRows(h) end
-- notices start lower while a card holds their place at the top
function UIController:SetToastTop(y: number) HudUI.SetToastTop(y) end
-- an entry in the run's menu (the button left of the map)
function UIController:AddRunMenu(order: number, name: string, glyph: string, text: string, key: string?, onClick: () -> ()): TextButton
	return HudUI.AddRunMenu(order, name, glyph, text, key, onClick)
end
-- a dot on that button: something in it wants an answer
function UIController:SetRunBadge(on: boolean) HudUI.SetRunBadge(on) end

function UIController:Toast(text: string, rarity: string?, icon: string?, iconColor: Color3?)
	HudUI.Toast(text, rarity, icon, iconColor)
end

function UIController:Notify(d: any)
	-- a skill's cooldown, from the server's cast
	if d.kind == "ability" and d.slot then
		if d.slot > 1 then HudUI.SkillCast(d.slot, d.cooldown or 6) else HudUI.AbilityCast(d.cooldown or 0) end
	end
	if d.kind == "shave" then HudUI.ShaveCooldowns(d.time or 0) end
	if d.kind == "refused" and d.slot == 1 then HudUI.AbilityRefused() end
	-- the server kept another hero than the one just tapped
	if d.kind == "hero" and d.hero and S.hero ~= d.hero then
		S.hero = d.hero
		if S.profile then S.heroChanged(); GearUI.Refresh() end
	end
	-- some notices only carry data; nothing to show
	if typeof(d.text) ~= "string" or d.text == "" then return end
	local set = d.tag and Upgrades.Sets[d.tag]
	UIController:Toast(ctx.keyHint and ctx.keyHint(d.text) or d.text, d.rarity, d.icon, set and set.Color or nil)
end

function UIController:RefreshControlHints() HudUI.RefreshControlHints() end
function UIController:StartAbilityCooldown() HudUI.StartAbilityCooldown() end

function UIController:Init(c: any)
	ctx = c
	S.ctx = c
	local gui = UIKit.create("ScreenGui", {
		Name = "RogueUI", ResetOnSpawn = false, IgnoreGuiInset = true,
		-- children always draw over their parents; screens are ordered by ZIndex
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	S.gui = gui
	UIKit.fit(gui)
	ctx.toast = function(text) UIController:Toast(text) end
	ctx.onDeviceChanged = function() UIController:RefreshControlHints() end

	HudUI.Init(S)
	PrestigeUI.Init(S)
	RunUI.Init(S)
	StrangerUI.Init(S)
	HubUI.Init(S)
	CastleUI.Init(S)
	GearUI.Init(S)
	CollectionUI.Init(S)
	TrophyUI.Init(S)
	NewsUI.Init(S) -- after HubUI: it puts a dot on its News button
	BountyUI.Init(S) -- after HubUI and HudUI: it puts itself in their menus

	-- the build sheet's key works to open and to close it
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or input.KeyCode ~= Enum.KeyCode.B then return end
		if ctx.state and ctx.state.inRun and not ctx.state.choosingUpgrade then RunUI.ToggleBuild() end
	end)
	UIController:EnterCastle()
end

return UIController
