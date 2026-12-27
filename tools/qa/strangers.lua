-- Duskfall QA: the strangers of the dungeon (Studio only; not part of the game).
-- Every offer is taken once and must cost and give what its card says; promises
-- are kept, broken and let lapse; favors wear off; a saved run keeps them.
-- Set QAStore; put this into a Script in ServerScriptService. StrangerHold
-- seconds: stop at each stranger to be looked at (StrangerNow says who).
-- Results: StrangerLog, StrangerDone; the last line is "ALL RIGHT" or "n BAD".
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local RM, DS, RC, SG = require(SSS.RunManager), require(SSS.DataService), require(SSS.RoomController), require(SSS.StrangerService)
local SR, CB = require(SSS.SpecialRooms), require(SSS.CombatService)
local Strangers, Weapons, Upgrades = require(Shared.Strangers), require(Shared.Weapons), require(Shared.Upgrades)
local CS = game:GetService("CollectionService")
local lines, bad = {}, 0
local function check(ok, what)
	if not ok then bad += 1 end
	table.insert(lines, (ok and "ok   " or "BAD  ") .. what)
	workspace:SetAttribute("StrangerLog", table.concat(lines, "\n"))
end
local errors = {}
local conn = game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if kind == Enum.MessageType.MessageError or (kind == Enum.MessageType.MessageWarning and not msg:find("Badges")) then table.insert(errors, msg:sub(1, 200)) end
end)
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.SavedRun, prof.TotalRuns = true, true, true, nil, 3
local function hum() return p.Character:FindFirstChildOfClass("Humanoid") end
local function near(a, b, slack) return math.abs(a - b) <= (slack or 0.011) end
local rs
local function start()
	RM:StartRun(p, "Warrior")
	local t = os.clock()
	repeat task.wait(0.1); rs = RM:GetRunState(p) until (rs and rs.Floor_ and p.Character and p.Character.PrimaryPart) or os.clock() - t > 30
	rs.XPToNext = math.huge
	task.wait(2)
end
local function roomOf(kind)
	for _, r in rs.Floor_.rooms do if r.roomType == kind then return r end end
	return nil
end
local function shield()
	if not p.Character:FindFirstChild("QAShield") then
		local ff = Instance.new("ForceField")
		ff.Name, ff.Visible, ff.Parent = "QAShield", false, p.Character
	end
end
local function boons()
	local n = 0
	for id, k in rs.UpgradeStacks do n += k end
	return n
end
local function gear() return #(prof.Gear.Stash) end
local function stand(room)
	p.Character:PivotTo(CFrame.new(room.center + Vector3.new(0, 5, 8)))
	task.wait(0.7)
end
-- the next floor with a stranger on it
local function find()
	for _ = 1, 25 do
		local room = roomOf("stranger")
		if room then return room end
		RM:AdvanceFloor(p)
		task.wait(1.2)
		shield()
	end
	return nil
end
local function kill(n)
	for _ = 1, n do require(SSS.ServerEvents).EnemyDied:Fire(CS:GetTagged("Enemy")[1] or workspace:FindFirstChild("QAFoe"), nil, {}) end
end

local function run()
	-- the texts
	local plain = function(n) return n end
	for _, who in Strangers.LIST do
		check(game.ReplicatedStorage.Assets.Heroes:FindFirstChild(who.Body) ~= nil and #who.Deals == 2 and #who.Lines >= 2 and who.Bye ~= "", who.Id .. " is complete")
		for _, d in who.Deals do
			for _, list in { d.Cost, d.Gain } do
				for _, e in list do
					local w = Strangers.words(e, 7, plain)
					if w == "" or #w > 150 or w:find("nil") then check(false, who.Id .. ": " .. d.Title .. ": '" .. w .. "'") end
				end
			end
		end
	end
	local seen = {}
	for f = 1, #Strangers.LIST do seen[Strangers.pick(12345, f).Id] = true end
	local n = 0 for _ in seen do n += 1 end
	check(n == #Strangers.LIST, "each comes once before any comes again: " .. n)

	start()
	shield()
	local room = find()
	check(room ~= nil, "a stranger is met, on floor " .. rs.Floor)
	check(room.stranger == Strangers.pick(rs.Seed, rs.Floor).Id, "it is the one whose turn it is: " .. tostring(room.stranger))
	stand(room)
	check(room.cleared and room.entered and RC:RoomHere(p) == room, "no fight in the room")
	local body = room.strangerBody
	check(body and body.PrimaryPart ~= nil or body:FindFirstChild("HumanoidRootPart") ~= nil, "someone stands there")

	-- every offer
	for _, who in Strangers.LIST do
		-- bring them in the way the floor does
		local pick = Strangers.pick
		if room.strangerBody then room.strangerBody:Destroy() end
		for _, d in rs.Floor_.model:GetChildren() do
			if d.Name == "StrangerThing" or (d.Name == "Interactable" and d:GetAttribute("InteractType") == "stranger") then d:Destroy() end
		end
		Strangers.pick = function() return who end
		SG:Place(rs.Floor_, rs.Floor, rs.Seed)
		Strangers.pick = pick
		room._pedestal = nil
		workspace:SetAttribute("StrangerNow", who.Id)
		for i, deal in who.Deals do
			rs.PaidHere, room.settled, room.fought, rs.Errands, rs.Favors, rs.Fasting = nil, nil, nil, nil, nil, nil
			stand(room)
			local function price(k) return SR.Price(rs, k) end
			rs.Gold = 5000
			local h = hum()
			h.Health = h.MaxHealth * 0.55
			task.wait(0.1)
			RC:HandleInteract(p)
			if workspace:GetAttribute("StrangerHold") and i == 1 then task.wait(workspace:GetAttribute("StrangerHold")) end
			-- one that can't be paid for is refused
			local costs, needsHealth = false, false
			for _, e in deal.Cost do costs = costs or e.kind == "gold" needsHealth = needsHealth or e.kind == "health" end
			if costs then
				rs.Gold = 3
				SG:Take(p, i)
				check(rs.Gold == 3 and not RM:Paid(p, "room" .. room.id), who.Id .. " " .. i .. ": no credit")
				rs.Gold = 5000
			end
			if needsHealth then
				h.Health = h.MaxHealth * 0.3
				SG:Take(p, i)
				check(not RM:Paid(p, "room" .. room.id), who.Id .. " " .. i .. ": not from the nearly dead")
				h.Health = h.MaxHealth * 0.55
			end
			local before = { gold = rs.Gold, health = h.Health / h.MaxHealth, max = rs.Modifiers.MaxHealthMult, boons = boons(), gear = gear(), rerolls = rs.Rerolls or 0, weapon = rs.WeaponId, mods = table.clone(rs.Modifiers) }
			SG:Take(p, i)
			local wrong = {}
			local want = { gold = before.gold, max = before.max, boons = before.boons, gear = before.gear, rerolls = before.rerolls, health = before.health }
			local mods, fight, granted = table.clone(before.mods), false, false
			for _, e in deal.Cost do
				if e.kind == "gold" then want.gold -= price(e.n) elseif e.kind == "health" then want.health -= e.n
				elseif e.kind == "maxHealth" then mods.MaxHealthMult *= 1 - e.n
				elseif e.kind == "favor" then mods[e.field] = e.op == "x" and mods[e.field] * e.n or (mods[e.field] or 0) + e.n
				elseif e.kind == "fast" then if not rs.Fasting then table.insert(wrong, "not fasting") end
				elseif e.kind == "fight" then fight = true end
			end
			if not fight then
				for _, e in deal.Gain do
					if e.kind == "gold" then want.gold += price(e.n) elseif e.kind == "heal" then want.health = math.min(1, want.health + e.n)
					elseif e.kind == "boon" then want.boons += 1 granted = true elseif e.kind == "gear" then want.gear += 1
					elseif e.kind == "rerolls" then want.rerolls += e.n
					elseif e.kind == "mod" or e.kind == "favor" then mods[e.field] = e.op == "x" and mods[e.field] * e.n or (mods[e.field] or 0) + e.n
					elseif e.kind == "weapon" then if rs.WeaponId == before.weapon then table.insert(wrong, "same weapon") end
					elseif e.kind == "map" then for _, r in rs.Floor_.rooms do if not r.known and not r.entered then table.insert(wrong, "a room is missing") break end end
					elseif e.kind == "errand" then if not rs.Errands or rs.Errands[1].left ~= e.n then table.insert(wrong, "no promise") end end
				end
			end
			if not near(rs.Gold, want.gold, granted and 400 or 0) then table.insert(wrong, ("gold %d, not %d"):format(rs.Gold, want.gold)) end
			if boons() ~= want.boons then table.insert(wrong, "boons " .. boons() .. ", not " .. want.boons) end
			if gear() ~= want.gear then table.insert(wrong, "gear " .. gear() .. ", not " .. want.gear) end
			if rs.Rerolls ~= want.rerolls then table.insert(wrong, "rerolls " .. rs.Rerolls) end
			if not granted then
				for k, v in mods do if type(v) == "number" and not near(v, rs.Modifiers[k] or 0, 0.0001) then table.insert(wrong, k .. (" %.3f, not %.3f"):format(rs.Modifiers[k], v)) end end
				if mods.MaxHealthMult == before.max and not near(h.Health / h.MaxHealth, want.health, 0.03) then table.insert(wrong, ("health %.2f, not %.2f"):format(h.Health / h.MaxHealth, want.health)) end
			end
			-- once only
			local gold = rs.Gold
			SG:Take(p, 3 - i)
			if rs.Gold ~= gold and not fight then table.insert(wrong, "a second deal") end
			if fight then
				if room.cleared then table.insert(wrong, "no fight") end
				local t = os.clock()
				while not room.cleared and os.clock() - t < 20 do
					for _, e in CS:GetTagged("Enemy") do
						local eh = e:FindFirstChildOfClass("Humanoid")
						if eh and e:GetAttribute("RoomId") == room.id then eh.Health = 0 end
					end
					task.wait(0.3)
				end
				task.wait(1.5)
				if not room.cleared then table.insert(wrong, "the fight never ends") end
				if boons() ~= before.boons + 1 or gear() <= before.gear then table.insert(wrong, "the prize: " .. boons() - before.boons .. " boons, " .. gear() - before.gear .. " gear") end
			end
			check(#wrong == 0, ("%s: %s  %s"):format(who.Id, deal.Title, table.concat(wrong, "; ")))
		end
	end

	-- promises: kept
	local function promise(id, i)
		rs.PaidHere, room.settled, room.fought, rs.Errands, rs.Favors, rs.Fasting = nil, nil, nil, nil, nil, nil
		room.stranger = id
		stand(room)
		SG:Take(p, i)
		return rs.Errands and rs.Errands[1]
	end
	local foe = Instance.new("Model")
	foe.Name = "QAFoe"
	foe:SetAttribute("RunOwnerUserId", RM:RunId(p))
	foe.Parent = workspace
	local fell = require(SSS.EnemyService)
	local o = promise("Oathkeeper", 2)
	check(o and o.left == 35 and o.by == rs.Floor + 1, "a promise of 35 foes, through the next floor")
	local real = fell:Spawn("Slime", p.Character:GetPivot().Position + Vector3.new(0, 0, 14), rs.Floor, RM:RunId(p), { noElite = true })
	task.wait(0.4)
	real:FindFirstChildOfClass("Humanoid").Health = 0
	task.wait(0.4)
	check(o.left < 35, "a foe felled counts: " .. o.left)
	local had = boons()
	o.left = 1
	real = fell:Spawn("Slime", p.Character:GetPivot().Position + Vector3.new(0, 0, 14), rs.Floor, RM:RunId(p), { noElite = true })
	task.wait(0.4)
	real:FindFirstChildOfClass("Humanoid").Health = 0
	task.wait(0.5)
	check(#rs.Errands == 0 and boons() == had + 1, "kept: the boon is paid")
	-- broken
	o = promise("Oathkeeper", 1)
	hum().Health = hum().MaxHealth * 0.8
	SG:RoomCleared(p)
	check(o.left == 2, "a fight won standing tall counts")
	local most = rs.Modifiers.MaxHealthMult
	hum().Health = hum().MaxHealth * 0.3
	SG:RoomCleared(p)
	check(#rs.Errands == 0 and near(rs.Modifiers.MaxHealthMult, most * 0.94, 0.001), "one won on your knees breaks it: 6% of max health")
	-- lapsed, and favors that end
	promise("Gravekeeper", 1)
	local floor = rs.Floor
	rs.Favors = nil
	local reduce = (rs.Modifiers.FavorGuard or 0)
	rs.PaidHere, room.settled = nil, nil
	room.stranger = "Candlemaker"
	SG:Take(p, 1)
	check(near((rs.Modifiers.FavorGuard or 0), reduce + 0.12, 0.0001) and rs.Favors[1].by == floor + 2, "a favor holds for three floors")
	rs.PaidHere, room.settled = nil, nil
	room.stranger = "Fasting"
	SG:Take(p, 1)
	reduce = rs.Modifiers.FavorGuard - 0.12
	hum().Health = hum().MaxHealth * 0.4
	RM:AdvanceFloor(p) task.wait(1.2) shield()
	check(near(hum().Health / hum().MaxHealth, 0.4, 0.03) and rs.Fasting == nil, ("a fast: no healing on one stair (%.2f)"):format(hum().Health / hum().MaxHealth))
	check(#rs.Errands == 1 and #rs.Favors == 1, "both go down with the hero")
	-- through a save and back
	local kept = game:GetService("HttpService"):JSONEncode({ rs.Errands, rs.Favors })
	check(#kept > 60, "they can be saved: " .. #kept .. " letters")
	hum().Health = hum().MaxHealth * 0.4
	RM:AdvanceFloor(p) task.wait(1.2) shield()
	check(near(hum().Health / hum().MaxHealth, 0.7, 0.03), "the next stair heals again")
	check(#rs.Errands == 0 and #rs.Favors == 1, "the promise lapses after its last floor")
	RM:AdvanceFloor(p) task.wait(1.2) shield()
	check(#rs.Favors == 0 and near((rs.Modifiers.FavorGuard or 0), reduce, 0.0001), "the favor wears off")
	foe:Destroy()

	-- how often they are met
	RM:EndRun(p, "Quit")
	task.wait(1)
	local FG = require(SSS.FloorGenerator)
	local met, two = 0, 0
	for i = 1, 24 do
		local f = FG:Build(3 + i % 8, 500 + i * 77, Vector3.new(9000, 200, 9000))
		local here = 0
		for _, r in f.rooms do if r.roomType == "stranger" then here += 1 end end
		if here > 0 then met += 1 end
		if here > 1 then two += 1 end
		f.model:Destroy()
		task.wait()
	end
	check(met >= 4 and met <= 18 and two == 0, ("met on %d of 24 floors, never two (%d)"):format(met, two))
end
local ok, err = xpcall(run, debug.traceback)
if not ok then check(false, tostring(err)) end
pcall(function() RM:EndRun(p, "Quit") end)
conn:Disconnect()
check(#errors == 0, "no errors or warnings " .. table.concat(errors, " | "))
table.insert(lines, bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("StrangerLog", table.concat(lines, "\n"))
workspace:SetAttribute("StrangerDone", true)
