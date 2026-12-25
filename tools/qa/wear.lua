-- Duskfall health-cost test (Studio only; not part of the game).
-- Plays the early floors with bot_client.lua doing the fighting. The hero can't
-- die: each hit is measured from full health, so one run shows what every floor
-- costs and which foe took it. Read the workspace attribute "WearSay".
--
-- Use: set QAStore (test saves), put bot_client.lua in PlayerScripts and this in
-- a Script in ServerScriptService while playing. BotClasses "Warrior,Mage",
-- BotFloors 5 and BotRoll 0.15 (share of blows the bot rolls from) narrow it.
local SSS = game.ServerScriptService.Server
local RM = require(SSS.RunManager)
local DS = require(SSS.DataService)
local CombatService = require(SSS.CombatService)
local CS = game:GetService("CollectionService")
local p = game.Players:GetPlayers()[1]
local CLASSES = (workspace:GetAttribute("BotClasses") or "Warrior,Mage,Ranger,Assassin"):split(",")
local FLOORS = workspace:GetAttribute("BotFloors") or 3
local lines = {}
local function log(s) table.insert(lines, s) workspace:SetAttribute("WearSay", table.concat(lines, "\n")) end
local prof = DS:Get(p)
for _, id in CLASSES do prof.UnlockedClasses[id] = true end
prof.TutorialDone = true prof.HeroPicked = true prof.SeenIntro = true
local lost, by, hits = 0, {}, 0
local old = CombatService.ApplyDamageToPlayer
CombatService.ApplyDamageToPlayer = function(self, who, amount, from)
	local h = who.Character and who.Character:FindFirstChildOfClass("Humanoid")
	if not h or h.Health <= 0 then return end
	h.Health = h.MaxHealth
	old(self, who, amount, from)
	local d = (h.MaxHealth - h.Health) / h.MaxHealth
	if d > 0.001 then
		lost += d hits += 1
		local rs = RM:GetRunState(who)
		local n = rs and rs.LastHitBy or "?"
		by[n] = (by[n] or 0) + d
	end
	h.Health = h.MaxHealth
end
local function foes() local n = 0 for _, e in CS:GetTagged("Enemy") do if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and e.Parent then n += 1 end end return n end
local ok, err = pcall(function()
	for _, classId in CLASSES do
		workspace:SetAttribute("BotClass", classId)
		RM:StartRun(p, classId) task.wait(1.5)
		local hp, fell = 1, nil
		for _ = 1, FLOORS do
			local st = RM:GetRunState(p)
			if not st then log(classId .. " no run") break end
			local tb = os.clock()
			while not st.Floor_ and os.clock() - tb < 15 do task.wait(0.1) end
			local f, fd, t0 = st.Floor, st.Floor_, os.clock()
			lost, by, hits = 0, {}, 0
			local met, fights, stuck = 0, 0, 0
			for _, room in fd.rooms do
				if room.entered or room.cleared then continue end
				p.Character.HumanoidRootPart.CFrame = CFrame.new(room.center + Vector3.new(0, 4, 0))
				task.wait(0.8)
				local n = foes()
				if n > 0 then met += n fights += 1 end
				local rt = os.clock()
				while (foes() > 0 or (room.entered and not room.cleared)) and os.clock() - rt < 60 do task.wait(0.1) end
				if foes() > 0 then stuck += 1 for _, e in CS:GetTagged("Enemy") do local h = e:FindFirstChildOfClass("Humanoid") if h then h.Health = 0 end end task.wait(0.5) end
			end
			hp -= lost
			if hp <= 0 and not fell then fell = f end
			local b = {} for n, d in by do table.insert(b, { n, d }) end
			table.sort(b, function(x, y) return x[2] > y[2] end)
			local s = {} for i = 1, math.min(5, #b) do table.insert(s, ("%s %.0f%%"):format(b[i][1], b[i][2] * 100)) end
			log(("%s f%d: %.0fs, %d fights, %d foes, hits %d, lost %.0f%% of max (%s) lvl %d%s"):format(classId, f, os.clock() - t0, fights, met, hits, lost * 100, table.concat(s, ", "), RM:GetRunState(p).Level, stuck > 0 and " stuck " .. stuck or ""))
			hp = math.min(1, hp + 0.3)
			if f == FLOORS then break end
			RM:AdvanceFloor(p) task.wait(1.5)
		end
		log(classId .. (fell and " would have died on floor " .. fell or " survives"))
		RM:EndRun(p, "Quit") task.wait(5)
	end
end)
log(ok and "DONE" or "ERR " .. tostring(err))
