--!strict
-- UISkin: what the screens share while a menu is open.
--   * the world behind an open menu is blurred
--   * Roblox's player list steps aside, during a run too (the map stands in
--     its corner)
--   * MenuOpen() tells other screens that a full-screen menu is up
-- The look itself (windows, cards, buttons) lives in UIKit.
local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")

local UIKit = require(script.Parent.UIKit)

local UISkin = {}

local BLUR = 14
-- full-screen questions that aren't named *Overlay
local MENUS = { HeroPick = true, RunEnd = true, HubScreen = true }

local function menuOpen(pg: PlayerGui): boolean
	local rogue = pg:FindFirstChild("RogueUI")
	if rogue and (rogue :: ScreenGui).Enabled then
		for _, c in rogue:GetChildren() do
			if c:IsA("GuiObject") and c.Visible and (MENUS[c.Name] or c.Name:match("Overlay$")) then return true end
		end
	end
	for _, n in { "SoulTreeGui", "StoreGui" } do
		local g = pg:FindFirstChild(n) :: ScreenGui?
		if g and g.Enabled then return true end
	end
	return false
end

-- for screens that should step aside while a menu is up
function UISkin.MenuOpen(): boolean
	local pg = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	return pg ~= nil and menuOpen(pg)
end

function UISkin.Init()
	local pg = Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
	local blur = Instance.new("BlurEffect")
	blur.Name = "MenuBlur"
	blur.Size = 0
	blur.Parent = Lighting
	local want = 0
	local listShown = true
	-- Roblox's own health bar comes up over the floor plate when a hero is hurt.
	-- The HUD has one already. The call can fail while Roblox's screens load.
	local healthOff = false
	task.spawn(function()
		while true do
			task.wait(0.2)
			if not healthOff then
				healthOff = pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false) end)
			end
			local open = menuOpen(pg) or UIKit.anyOpen()
			local rogue = pg:FindFirstChild("RogueUI")
			local hud = rogue and rogue:FindFirstChild("HUD") :: GuiObject?
			-- Roblox's player list also lies over the intro's Skip button and takes its clicks
			local list = not open and not (hud ~= nil and hud.Visible) and not pg:FindFirstChild("IntroGui")
			if list ~= listShown and pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, list) end) then
				listShown = list
			end
			local size = open and BLUR or 0
			if size ~= want then
				want = size
				TweenService:Create(blur, TweenInfo.new(0.2), { Size = size }):Play()
			end
		end
	end)
end

return UISkin
