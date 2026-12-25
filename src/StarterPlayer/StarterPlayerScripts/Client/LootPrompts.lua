--!strict
-- LootPrompts
-- Weapons on the ground, geodes and a fallen friend all answer to the same key,
-- and Roblox shows only the nearest prompt. So this device offers a weapon only to
-- the hero it fell for, and offers none while a friend in reach is down.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local LootPrompts = {}
local LOOK_EVERY = 0.25
local REACH = 14 -- studs to a fallen friend (their prompt opens at 10)

local function friendDown(at: Vector3): boolean
	for _, p in Players:GetPlayers() do
		if p == Players.LocalPlayer or not p:GetAttribute("Downed") then continue end
		local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and root:FindFirstChild("RevivePrompt") and (root.Position - at).Magnitude < REACH then return true end
	end
	return false
end

function LootPrompts:Init()
	local me = Players.LocalPlayer
	task.spawn(function()
		while true do
			task.wait(LOOK_EVERY)
			local prompts = CollectionService:GetTagged("LootPrompt")
			if #prompts == 0 then continue end
			local root = me.Character and me.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local busy = root ~= nil and friendDown(root.Position)
			for _, prompt in prompts :: { any } do
				local on = prompt:GetAttribute("Owner") == me.UserId and not busy
				if prompt.Enabled ~= on then prompt.Enabled = on end
			end
		end
	end)
end

return LootPrompts
