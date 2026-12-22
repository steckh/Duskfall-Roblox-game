-- Duskfall QA: two runs with one seed must meet the same foes and the same
-- elites (Studio only; not part of the game). Put it into ServerScriptService
-- while playing with the workspace attribute QAStore set, and read the
-- workspace attribute ElitesLog.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS = require(SSS.RunManager), require(SSS.DataService)
local CS = game:GetService("CollectionService")
local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true

local function walk(seed: number, reverse: boolean): ({ [number]: string }, number)
	RM:StartRun(p, "Warrior", seed, { "Teeming" })
	task.wait(1)
	local st = RM:GetRunState(p)
	-- elites start on floor 3 and are common enough to compare by floor 8
	st.Floor = 7
	RM:AdvanceFloor(p)
	task.wait(1.5)
	local shield = Instance.new("ForceField")
	shield.Visible = false
	shield.Parent = p.Character
	local out, elites = {}, 0
	local rooms = {}
	for _, room in st.Floor_.rooms do
		if (room.roomType == nil or room.roomType == "combat") and room.id ~= st.Floor_.exitRoomId and not room.entered then table.insert(rooms, room) end
	end
	-- the second hero takes the rooms the other way round
	table.sort(rooms, function(a, b) if reverse then return a.id > b.id end return a.id < b.id end)
	for _, room in rooms do
		p.Character.HumanoidRootPart.CFrame = CFrame.new(room.center + Vector3.new(0, 4, 0))
		task.wait(0.8)
		local foes = {}
		for _, e in CS:GetTagged("Enemy") do
			if e:GetAttribute("RoomId") == room.id and e:GetAttribute("RunOwnerUserId") == RM:RunId(p) then
				local kind = e:GetAttribute("Elite")
				if kind then elites += 1 end
				table.insert(foes, tostring(e:GetAttribute("EnemyId") or e.Name) .. (kind and ("*" .. kind) or ""))
			end
		end
		table.sort(foes)
		out[room.id] = table.concat(foes, ",")
		for _ = 1, 20 do
			local n = 0
			for _, e in CS:GetTagged("Enemy") do
				local h = e:FindFirstChildOfClass("Humanoid")
				if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and h then n += 1 if h.Health > 0 then h.Health = 0 end end
			end
			if n == 0 then break end
			task.wait(0.2)
		end
	end
	RM:EndRun(p, "Quit")
	task.wait(1.5)
	return out, elites
end
local lines, bad, total = {}, 0, 0
for _, seed in { 777, 4242 } do
	local a, ea = walk(seed, false)
	local b, eb = walk(seed, true)
	for id, s in a do
		total += 1
		if s ~= b[id] then bad += 1 table.insert(lines, ("seed %d room %d: %s | %s"):format(seed, id, s, tostring(b[id]))) end
	end
	table.insert(lines, ("seed %d: %d and %d elites"):format(seed, ea, eb))
end
table.insert(lines, ("%d of %d rooms the same"):format(total - bad, total))
workspace:SetAttribute("ElitesLog", table.concat(lines, "\n"))
