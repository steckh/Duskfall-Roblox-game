-- Duskfall co-op test, client half: see coop.lua. Does what the server half
-- orders with the same messages and inputs a player's device sends, and reports
-- this client's errors.
local RS = game:GetService("ReplicatedStorage")
local CS = game:GetService("CollectionService")
local player = game.Players.LocalPlayer
local order = RS:WaitForChild("QAOrder", 60)
if not order then return end
local Remotes = RS:WaitForChild("Remotes")

local seen = {}
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind ~= Enum.MessageType.MessageError then return end
	local key = msg:sub(1, 200)
	if not seen[key] then seen[key] = true order:FireServer("error", key) end
end)

local function root(p: Player?): BasePart?
	local c = (p or player).Character
	return c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local offered = 0
Remotes:WaitForChild("ShowUpgradeChoices").OnClientEvent:Connect(function() offered += 1 end)
local camps = nil
Remotes:WaitForChild("CampState").OnClientEvent:Connect(function(d)
	if type(d) == "table" and d.kind == "camps" then camps = d end
end)
-- combined abilities, words and gestures this client was shown
local combos, words, signal = 0, 0, nil
Remotes:WaitForChild("PlayEffect").OnClientEvent:Connect(function(d)
	if type(d) == "table" and d.name == "Combo" then
		combos += 1
		task.wait(0.1)
		for _, x in workspace:GetChildren() do
			if x:IsA("BasePart") and x:FindFirstChildWhichIsA("BillboardGui") and x:FindFirstChildWhichIsA("TextLabel", true) then words += 1 break end
		end
	end
end)
local title = nil
Remotes:WaitForChild("PartyState").OnClientEvent:Connect(function(d)
	for _, m in d.members or {} do title = m.title or title end
end)
Remotes:WaitForChild("Signal").OnClientEvent:Connect(function(d) signal = d.id end)
local swing: thread? = nil
local ops = {}
-- swing at someone, or at the nearest foe, until told to stop
function ops.fight(target: Player?)
	if swing then task.cancel(swing) end
	swing = task.spawn(function()
		while true do
			task.wait(0.1)
			local me = root()
			if not me then continue end
			local at: Vector3? = nil
			if target then
				local r = root(target)
				at = r and r.Position
			else
				local best = math.huge
				for _, e in CS:GetTagged("Enemy") do
					local r = e.PrimaryPart
					local d = r and (r.Position - me.Position).Magnitude or math.huge
					if d < best then best, at = d, r.Position end
				end
			end
			if at then
				local flat = (at - me.Position) * Vector3.new(1, 0, 1)
				if flat.Magnitude > 0.1 then Remotes.RequestAttack:FireServer(flat.Unit) end
			end
		end
	end)
end
function ops.rest() if swing then task.cancel(swing) swing = nil end end
function ops.fire(name: string, ...) Remotes[name]:FireServer(...) end
-- hold a fallen friend's prompt as a key would
function ops.revive(friend: Player)
	local r = root(friend)
	local prompt = r and r:FindFirstChild("RevivePrompt") :: ProximityPrompt?
	if not prompt then order:FireServer("say", "no prompt on " .. friend.Name) return end
	prompt:InputHoldBegin()
	task.wait(prompt.HoldDuration + 0.4)
	prompt:InputHoldEnd()
end
-- what this client sees
function ops.look()
	local floor, foes, up = 0, 0, {}
	for _, e in CS:GetTagged("Enemy") do if e.PrimaryPart then foes += 1 end end
	local hero = root()
	if hero then
		local params = RaycastParams.new()
		params.FilterDescendantsInstances = { player.Character :: Instance }
		local hit = workspace:Raycast(hero.Position, Vector3.new(0, -14, 0), params)
		floor = hit and 1 or 0
	end
	for _, g in player.PlayerGui:GetChildren() do
		if g:IsA("ScreenGui") and g.Enabled then table.insert(up, g.Name) end
	end
	local cam = workspace.CurrentCamera
	local button = player.PlayerGui:FindFirstChild("Signals", true)
	local cord = false
	for _, p in game.Players:GetPlayers() do cord = cord or (root(p) and (root(p) :: BasePart):FindFirstChildWhichIsA("Beam") ~= nil) or false end
	local shine, dressed = false, true
	for _, p in game.Players:GetPlayers() do
		local held = p ~= player and p.Character and p.Character:FindFirstChild("EquippedWeapon")
		if p ~= player then dressed = dressed and held ~= nil and p.Character:FindFirstChild("HeroBody") ~= nil end
		shine = shine or (held and held:FindFirstChild("Shine") ~= nil) or false
	end
	-- what this client has of each friend's body
	local bodies = {}
	for _, p in game.Players:GetPlayers() do
		if p == player then continue end
		local c = p.Character
		local parts, names = 0, {}
		for _, d in c and c:GetChildren() or {} do
			if d:IsA("Model") or d:IsA("Folder") then
				local n, far = 0, 0
				local head = c:FindFirstChild("Head") :: BasePart?
				for _, q in d:GetDescendants() do
					if q:IsA("BasePart") then
						n += 1
						if head and (q.Position - head.Position).Magnitude > 12 then far += 1 end
					end
				end
				table.insert(names, ("%s(%d parts, %d astray)"):format(d.Name, n, far))
			elseif d:IsA("BasePart") then parts += 1 elseif not d:IsA("Script") and not d:IsA("LocalScript") then table.insert(names, d.Name) end
		end
		table.insert(bodies, ("%s: %s, %d parts, %s"):format(p.Name, c and tostring(c.Parent) or "no character", parts, table.concat(names, " ")))
	end
	order:FireServer("look", {
		bodies = table.concat(bodies, " / "),
		shine = shine, dressed = dressed,
		title = title, combos = combos, words = words, signal = signal, cord = cord, button = button and (button :: any).Visible,
		ground = floor == 1, foes = foes, guis = up, offered = offered, camps = camps,
		held = hero and hero.Anchored, camera = hero and (cam.CFrame.Position - hero.Position).Magnitude,
		others = (function() local n = 0 for _, p in game.Players:GetPlayers() do if p ~= player and root(p) then n += 1 end end return n end)(),
	})
end
function ops.leave() game:GetService("StudioTestService"):LeaveTest() end

order.OnClientEvent:Connect(function(op: string, ...)
	local ok, err = pcall(ops[op], ...)
	if not ok then order:FireServer("error", "TEST " .. op .. ": " .. tostring(err)) end
end)
task.wait(1)
order:FireServer("ready")
