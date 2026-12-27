-- Duskfall balance bot, client half: see bot_server.lua. Plays like a decent
-- but not perfect person: closes in or keeps its distance by weapon, aims with
-- a little error, uses the skill when it is ready, rolls out of about a third
-- of the attacks it sees coming, walks out of most danger marks (BotDodge, 0.7)
-- after a moment to see them, and picks a boon at random.
local RS = game:GetService("ReplicatedStorage")
local CS = game:GetService("CollectionService")
local Remotes = RS:WaitForChild("Remotes")
local player = game.Players.LocalPlayer
local UI = require(player.PlayerScripts.Client.RunUI)
-- (the Frostweaver's staff bursts around the hero, 14 studs: it fights up close)
local RANGED = { Mage = true, Ranger = true, Tempest = true, Gunslinger = true }

Remotes.ShowUpgradeChoices.OnClientEvent:Connect(function(d)
	task.wait(1)
	local c = d.choices[math.random(1, #d.choices)]
	Remotes.SelectUpgrade:FireServer(c.id)
	pcall(UI.CloseBoons)
end)
Remotes.RunEnded.OnClientEvent:Connect(function() task.wait(2) pcall(UI.CloseEnding) end)

local marks = {}
Remotes.PlayEffect.OnClientEvent:Connect(function(d)
	if type(d) ~= "table" or typeof(d.cframe) ~= "CFrame" then return end
	if d.name ~= "SlamWarn" and d.name ~= "LineWarn" and d.name ~= "ConeWarn" then return end
	if math.random() > (workspace:GetAttribute("BotDodge") or 0.7) then return end
	table.insert(marks, { d = d, from = os.clock() + 0.25, untilT = os.clock() + (d.time or 1) + 0.1 })
end)
-- the quickest way out of the marks it stands in, or nil
local function wayOut(at: Vector3): Vector3?
	local now = os.clock()
	for i = #marks, 1, -1 do
		local m = marks[i]
		if now > m.untilT then table.remove(marks, i) continue end
		if now < m.from then continue end
		local d, p = m.d, m.d.cframe:PointToObjectSpace(at)
		if d.name == "SlamWarn" then
			local flat = Vector3.new(p.X, 0, p.Z)
			if flat.Magnitude < (d.radius or 16) + 2 then return flat.Magnitude > 0.1 and d.cframe:VectorToWorldSpace(flat.Unit) or Vector3.xAxis end
		elseif d.name == "LineWarn" then
			if math.abs(p.X) < (d.width or 5) / 2 + 2 and math.abs(p.Z) < (d.length or 20) / 2 + 2 then return d.cframe.RightVector * (p.X >= 0 and 1 or -1) end
		elseif -p.Z > -2 and p.Magnitude < (d.radius or 20) + 2 and math.abs(math.atan2(p.X, -p.Z)) < (d.half or 0.5) + 0.15 then
			return d.cframe.RightVector * (p.X >= 0 and 1 or -1)
		end
	end
	return nil
end

local lastHit, lastSkill, lastRoll, seq, side = 0, 0, 0, {}, 1
local move = Vector3.zero
game:GetService("RunService"):BindToRenderStep("QABot", Enum.RenderPriority.Character.Value + 5, function()
	if move.Magnitude > 0 then player:Move(move, false) end
end)

while task.wait(0.08) do
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	move = Vector3.zero
	if not root or not hum or hum.Health <= 0 then continue end
	local near, dist, best = nil, math.huge, math.huge
	for _, e in CS:GetTagged("Enemy") do
		local r = e.PrimaryPart
		if r then
			local d = (r.Position - root.Position).Magnitude
			-- (whoever raises the dead goes first, as a player would have it)
			if d + (e:GetAttribute("SummonerUID") and 14 or 0) < best then near, dist, best = e, d, d + (e:GetAttribute("SummonerUID") and 14 or 0) end
			-- sees a blow coming from close by
			local s = e:GetAttribute("AttackSeq")
			if s and s ~= seq[e] then
				seq[e] = s
				if d < 16 and os.clock() - lastRoll > 2.1 and math.random() < (workspace:GetAttribute("BotRoll") or 0.35) then
					lastRoll = os.clock()
					local away = (root.Position - r.Position) * Vector3.new(1, 0, 1)
					local dir = away.Magnitude > 0.1 and away.Unit:Cross(Vector3.yAxis) * side or Vector3.zAxis
					Remotes.RequestDodge:FireServer(dir)
					root.AssemblyLinearVelocity = dir * 46
				end
			end
		end
	end
	if not near then continue end
	local to = (near.PrimaryPart.Position - root.Position) * Vector3.new(1, 0, 1)
	-- (to its side, not its middle: the biggest are seven studs from the one to the other)
	dist = math.max(0, to.Magnitude - math.max(0, near.PrimaryPart.Size.X / 2 - 2))
	if to.Magnitude < 0.1 then to = Vector3.zAxis end
	-- (a staff that bursts around its bearer has to be brought close)
	local ranged = RANGED[workspace:GetAttribute("BotClass") or ""] and (char:GetAttribute("AttackReach") or 99) > 20
	local reach = ranged and 34 or 7
	if math.random() < 0.02 then side = -side end
	if ranged then
		local want = dist > 34 and to.Unit or (dist < 20 and -to.Unit or Vector3.zero)
		move = want + to.Unit:Cross(Vector3.yAxis) * side * 0.7
	else
		move = dist > 5 and to.Unit or Vector3.zero
	end
	local out = wayOut(root.Position)
	if out then move = out * Vector3.new(1, 0, 1) end
	local aim = (CFrame.Angles(0, math.rad((math.random() - 0.5) * 16), 0) * to.Unit)
	local interval = char:GetAttribute("AttackInterval") or 0.45
	if dist < reach + 3 and os.clock() - lastHit > interval * 1.1 then
		lastHit = os.clock()
		Remotes.RequestAttack:FireServer(aim)
	end
	if dist < reach + 5 and os.clock() - lastSkill > 1.5 then
		lastSkill = os.clock()
		-- its own ability and its path's two, in turn
		local slot = workspace:GetAttribute("BotPath") and math.floor(os.clock() / 1.5) % 3 + 1 or 1
		Remotes.RequestAbility:FireServer(aim, slot)
	end
	if hum.Health < hum.MaxHealth * 0.4 and os.clock() % 2 < 0.1 then
		for i = 1, 3 do Remotes.UsePotion:FireServer(i) end
	end
end
