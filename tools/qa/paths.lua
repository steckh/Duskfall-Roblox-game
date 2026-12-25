-- Duskfall QA: casts every path ability (Studio only; not part of the game).
-- For each path: learns it to mastery on the test profile, starts a run, puts
-- a few foes in front of the hero and casts R and T at them. Reports the harm
-- done, allies raised, healing and wards, and every error.
--
-- Set the workspace attribute QAStore before Play. PathClasses "Mage,Reaper"
-- narrows it; PathWatch 14 waits out allies and lasting zones. Results: workspace attribute PathLog (PathDone at the end).
local SSS = game.ServerScriptService.Server
local RM, DS, AS, ES, PS = require(SSS.RunManager), require(SSS.DataService), require(SSS.AbilityService), require(SSS.EnemyService), require(SSS.PathService)
local Paths = require(game.ReplicatedStorage.Shared.Paths)
local Abilities = require(game.ReplicatedStorage.Shared.Abilities)
local Classes = require(game.ReplicatedStorage.Shared.Classes)

local errors, seen = {}, {}
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind ~= Enum.MessageType.MessageError and kind ~= Enum.MessageType.MessageWarning then return end
	local key = msg:sub(1, 200)
	if not seen[key] then seen[key] = true; table.insert(errors, (kind == Enum.MessageType.MessageError and "E: " or "W: ") .. key) end
end)
local lines = {}
local function log(s) table.insert(lines, s); workspace:SetAttribute("PathLog", table.concat(lines, "\n")) end

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone = true; prof.HeroPicked = true; prof.SeenIntro = true
prof.Soul = prof.Soul or { Shards = 0, Nodes = {}, Ability = {}, Paths = {}, Bosses = {} }
local want = workspace:GetAttribute("PathClasses")
local watch = workspace:GetAttribute("PathWatch") or 3.4 -- seconds to watch each cast

local function run(path)
	local id = path.Class
	prof.UnlockedClasses[id] = true
	prof.Soul.Paths = prof.Soul.Paths or {}
	prof.Soul.Paths[id] = { Active = path.Id, Steps = { [path.Id] = 3 } }
	RM:StartRun(p, id)
	local t = os.clock()
	while not (RM:GetRunState(p) and RM:GetRunState(p).Floor_) and os.clock() - t < 12 do task.wait(0.1) end
	task.wait(1)
	local st = RM:GetRunState(p)
	if not st then log(path.Id .. ": NO RUN") return end
	st.XPToNext = 1e9 -- no level: nobody casts while choosing a boon
	local char = p.Character
	local root, hum = char.HumanoidRootPart, char:FindFirstChildOfClass("Humanoid")
	local ff = Instance.new("ForceField"); ff.Visible = false; ff.Parent = char
	for slot = 2, 3 do
		local a = Abilities[st.ExtraAbilities[slot - 1]]
		if not a then log(path.Id .. " slot " .. slot .. ": NO ABILITY") continue end
		local aim = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z).Unit
		local foes = {}
		for i, off in { { 0, 9 }, { 4, 11 }, { -4, 11 }, { 0, 15 } } do
			local side = aim:Cross(Vector3.yAxis)
			local e = ES:Spawn(workspace:GetAttribute("PathFoe") or "Skeleton", root.Position + aim * off[2] + side * off[1], 1, RM:RunId(p), { noElite = true })
			if e then
				local h = e:FindFirstChildOfClass("Humanoid")
				-- the last one is weak, so on-kill effects show
				h.MaxHealth = (i == 4 and watch < 5) and 12 or 100000; h.Health = h.MaxHealth
				table.insert(foes, { h = h, m = e, full = h.MaxHealth })
			end
		end
		task.wait(0.2)
		st.Mana = 1000
		hum.Health = hum.MaxHealth * 0.5
		local allies, most, best, ward = PS:Allies(p), 0, hum.Health, 0
		local from, moved = root.Position, 0
		local ok, err = pcall(function() AS:HandleRequest(p, aim, slot) end)
		if not ok then table.insert(errors, "E: cast " .. a.Id .. ": " .. tostring(err)) end
		for _ = 1, watch * 10 do
			task.wait(0.1)
			AS:HandleAim(p, aim)
			most = math.max(most, PS:Allies(p) - allies)
			best = math.max(best, hum.Health)
			ward = math.max(ward, tonumber(st.Ward) or (type(st.Ward) == "table" and (st.Ward.left or st.Ward.amount or 1)) or 0)
			moved = math.max(moved, (root.Position - from).Magnitude)
		end
		local harm, hit = 0, 0
		for _, f in foes do
			local lost = f.m.Parent and f.full - f.h.Health or f.full
			if lost > 0 then hit += 1; harm += lost end
			if f.m.Parent then f.h.Health = 0 end
		end
		-- worth: harm in the hero's own blows, for each second of cooldown
		local blow = (st.DerivedStats and st.DerivedStats.Damage) or 1
		log(("%s/%s: harm=%d hit=%d/%d allies+%d heal=%d ward=%.0f moved=%.0f blows=%.1f cd=%d worth=%.2f"):format(path.Id, a.Id, harm, hit, #foes, most,
			best - hum.MaxHealth * 0.5, ward, moved, harm / blow, a.Cooldown, harm / blow / a.Cooldown))
		task.wait(0.3)
	end
	ff:Destroy() -- (or the next test finds a hero nothing can hurt)
	RM:EndRun(p, "Quit")
	task.wait(0.5)
end

for _, c in Classes.getOrdered() do
	if want and not table.find(want:split(","), c.Id) then continue end
	for _, path in Paths.ByClass[c.Id] or {} do
		local ok, err = pcall(run, path)
		if not ok then log(path.Id .. ": TEST ERROR " .. tostring(err)); pcall(function() RM:EndRun(p, "Quit") end) task.wait(1) end
	end
end
log("ERRORS:\n" .. (#errors > 0 and table.concat(errors, "\n") or "none"))
workspace:SetAttribute("PathDone", true)
