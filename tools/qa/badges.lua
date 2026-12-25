-- Duskfall QA: badges and the notice board, on the server, with a pretend
-- Roblox: no real badge is given (Studio only; not part of the game). Set the
-- workspace attribute QAStore before Play: this rewrites the profile it plays
-- on. Results: workspace attribute BadgesLog (BadgesDone at the end). About a
-- minute.
assert(game:GetService("RunService"):IsStudio(), "Studio only")
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local RM, DS, ES = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService)
local BA, NB = require(SSS.BadgeAwards), require(SSS.NewsBoard)
local Badges, News = require(Shared.Badges), require(Shared.News)

local lines, bad = {}, 0
local function log(s) table.insert(lines, s); workspace:SetAttribute("BadgesLog", table.concat(lines, "\n")) end
local function check(name: string, ok: any, got: any?)
	if not ok then bad += 1 end
	log((ok and "ok    " or "WRONG ") .. name .. ((not ok and got ~= nil) and ("  got " .. tostring(got)) or ""))
end
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind == Enum.MessageType.MessageError and not msg:find("TexturePack") then bad += 1 log("ERROR " .. msg:sub(1, 220)) end
end)

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
prof.UnlockedClasses.Warrior = true
if RM:GetRunState(p) then RM:EndRun(p, "Quit") end
prof.SavedRun = nil
task.wait(12) -- past the game's own catch-up for a hero who just joined

-- ===== a pretend Roblox =====
local realSend, realRetry, realIds = BA._send, BA.RETRY, {}
for i, b in Badges.List do
	realIds[b.Key] = b.Id
	b.Id = 1000 + i
end
BA.RETRY = { 0.2, 0.2, 0.2 }
local calls: { string } = {}
local answer: any = function() return true end
BA._send = function(player, badge)
	table.insert(calls, badge.Key)
	return answer(player, badge)
end
-- what was asked for since the last look, in order of name
local function asked(): string
	table.sort(calls)
	local s = table.concat(calls, " ")
	calls = {}
	return s
end
local function expect(name: string, want: string)
	task.wait(0.1)
	local got = asked()
	check(name, got == want, got == "" and "nothing" or got)
end

-- the profile as if only this had ever happened, and a fresh join
local function joinWith(fields: { [string]: any })
	prof.TotalRuns, prof.BestFloor, prof.Cleared, prof.Wins = 0, 0, nil, 0
	prof.Prestige, prof.Badges = {}, nil
	prof.Soul = { Shards = 10, Earned = 0, Nodes = {}, Ability = {}, Paths = {}, Bosses = {} }
	for k, v in fields do prof[k] = v end
	calls = {}
	BA._rejoin(p)
end

local function oldSaves()
	joinWith({})
	expect("a new hero has none", "")
	check("and an empty field", type(prof.Badges) == "table" and next(prof.Badges) == nil)
	joinWith({ TotalRuns = 1, BestFloor = 1 })
	expect("one run ended", "FirstRun")
	joinWith({ TotalRuns = 1, BestFloor = 5 })
	expect("reaching floor 5 is not beating its boss", "FirstRun")
	joinWith({ TotalRuns = 1, BestFloor = 5, Soul = { Shards = 0, Earned = 0, Nodes = {}, Ability = {}, Paths = {}, Bosses = { Boss_SlimeKing = true } } })
	expect("a boss noted by the Soul Tree", "FirstBoss FirstRun")
	joinWith({ TotalRuns = 3, BestFloor = 10 })
	expect("reaching floor 10 is not clearing it", "FirstBoss FirstRun")
	joinWith({ TotalRuns = 3, BestFloor = 11 })
	expect("reaching floor 11 is", "FirstBoss FirstRun Floor10")
	joinWith({ TotalRuns = 3, BestFloor = 20, Cleared = 20 })
	expect("floor 20 cleared, floor 21 not seen", "FirstBoss FirstRun Floor10 Floor20")
	joinWith({ TotalRuns = 9, BestFloor = 30, Cleared = 30, Wins = 2 })
	expect("a winner, with no party win made up", "FirstBoss FirstRun Floor10 Floor20 Nightmare")
	BA._rejoin(p)
	expect("joining again asks for nothing", "")
	joinWith({ TotalRuns = 1, BestFloor = 1, Prestige = { Warrior = { Rank = 0, Marks = {} } } })
	expect("rank 0 is no prestige", "FirstRun")
	joinWith({ TotalRuns = 1, BestFloor = 1, Prestige = { Mage = { Rank = 1, Marks = { "Might" } } } })
	expect("rank 1 is", "FirstRun Prestige")
	joinWith({ TotalRuns = 1, BestFloor = 1, Soul = false })
	expect("a save from before the Soul Tree", "FirstRun")
end

local function damaged()
	local Http = game:GetService("HttpService")
	for name, junk in { text = "x", number = 5, truth = true } :: { [string]: any } do
		joinWith({ TotalRuns = 1, BestFloor = 1, Badges = junk })
		expect("a field that is " .. name, "FirstRun")
		check("becomes a table", type(prof.Badges) == "table" and prof.Badges.FirstRun == true)
	end
	joinWith({ TotalRuns = 1, BestFloor = 11, Badges = { [1] = "x", [7] = true, FirstRun = true, Floor10 = 7 } })
	expect("good entries stay, bad ones are asked for again", "FirstBoss Floor10")
	local odd = false
	for k, v in prof.Badges do
		if type(k) ~= "string" or v ~= true then odd = true end
	end
	check("only names and true are left", not odd)
	check("the save can be stored", pcall(Http.JSONEncode, Http, prof.Badges))
	joinWith({ TotalRuns = 1, BestFloor = 1, Badges = { Gone = "owed" } })
	expect("a badge the game no longer has is let be", "FirstRun")
end

local function failures()
	Badges.ByKey.FirstRun.Id = 0
	joinWith({ TotalRuns = 1, BestFloor = 1, Badges = { PartyWin = "owed" } })
	expect("Id 0 is never asked for; one owed from before is", "PartyWin")
	check("it is kept as owed", prof.Badges.FirstRun == "owed", prof.Badges.FirstRun)
	Badges.ByKey.FirstRun.Id = 1001
	BA._rejoin(p)
	expect("once the Id is in, they get it", "FirstRun")

	answer = function() return false end
	joinWith({ TotalRuns = 1, BestFloor = 1 })
	task.wait(1.5)
	expect("refused: tried four times, then left", "FirstRun FirstRun FirstRun FirstRun")
	BA._catchUp(p)
	task.wait(1)
	expect("not again this session", "")
	check("still owed", prof.Badges.FirstRun == "owed", prof.Badges.FirstRun)
	local n = 0
	answer = function()
		n += 1
		if n == 1 then error("pretend: Roblox is down") end
		return true
	end
	BA._rejoin(p)
	task.wait(1)
	expect("an error, then given on the second try", "FirstRun FirstRun")
	check("and noted", prof.Badges.FirstRun == true, prof.Badges.FirstRun)
	answer = function() return true end

	local before = #BA.Record
	realSend(p, Badges.ByKey.FirstRun)
	check("Studio only writes it down", #BA.Record == before + 1 and BA.Record[#BA.Record] == p.UserId .. "/FirstRun")
end

local function killBoss(run)
	local at = p.Character.HumanoidRootPart.Position + Vector3.new(0, 3, 12)
	local boss = ES:Spawn("Boss_SlimeKing", at, run.Floor, RM:RunId(p), { noElite = true })
	task.wait(0.2)
	boss:FindFirstChildOfClass("Humanoid").Health = 0
	task.wait(0.5)
end

local function live()
	joinWith({})
	RM:StartRun(p, "Warrior")
	local t = os.clock()
	while not (RM:GetRunState(p) and RM:GetRunState(p).Floor_) and os.clock() - t < 12 do task.wait(0.1) end
	task.wait(1)
	local run = RM:GetRunState(p)
	if not run then check("a run starts", false) return end
	expect("starting a run gives nothing", "")
	killBoss(run)
	expect("the first boss falls", "FirstBoss")
	killBoss(run)
	expect("the second gives nothing", "")
	RM:_noteCleared(p, 9)
	expect("floor 9 cleared gives nothing", "")
	RM:_noteCleared(p, 10)
	RM:_noteCleared(p, 10)
	expect("floor 10 cleared, told twice, given once", "Floor10")

	run.Floor = 30
	RM:ReachDawn(p)
	expect("a win alone", "Floor20 Nightmare")
	-- the same dawn again, as if a friend had been there when the boss fell and
	-- had left through the door first
	run.Won = false
	local membersOf = RM.MembersOf
	RM.MembersOf = function(self, id) return id == RM:RunId(p) and { p, p } or membersOf(self, id) end
	local ok, err = pcall(killBoss, run)
	RM.MembersOf = membersOf
	check("the boss falls to two", ok, err)
	RM:ReachDawn(p)
	expect("a win in a party", "PartyWin")
	RM:ReachDawn(p)
	expect("the dawn again gives nothing", "")
	check("prestige is taken", RM:PrestigeRun(p, "Might"))
	task.wait(1)
	expect("the first prestige, and the first run over", "FirstRun Prestige")
	BA._rejoin(p)
	expect("all seven are kept", "")
end

local function news()
	local newest = News.latest()
	check("there is a newest update", newest ~= nil)
	if not newest then return end
	local clean, top = true, 0
	for _, e in News.released() do
		if not e.Released then clean = false end
		top = math.max(top, e.Number)
	end
	check("nothing unreleased is listed", clean and newest.Number == top)
	prof.TotalRuns, prof.NewsSeen = 0, nil
	check("a new hero is told nothing", NB.untold(prof) == nil)
	check("and starts from today's news", prof.NewsSeen == newest.Number, prof.NewsSeen)
	prof.TotalRuns = 3
	check("nor when they come back", NB.untold(prof) == nil)
	for name, seen in { older = newest.Number - 1, damaged = "x" } :: { [string]: any } do
		prof.NewsSeen = seen
		check("told when the last one seen is " .. name, NB.untold(prof) == newest.Number)
	end
	prof.NewsSeen = nil
	check("told when nothing was kept", NB.untold(prof) == newest.Number)
	prof.NewsSeen = newest.Number
	local board = workspace.Hub:FindFirstChild("NewsBoard")
	local plank = board and board:FindFirstChild("Board")
	check("the board stands in the castle", plank and plank:GetAttribute("HubInteract") == "news")
end

for _, t in { { "old saves", oldSaves }, { "damaged", damaged }, { "failures", failures }, { "live", live }, { "news", news } } do
	local name, fn = t[1] :: string, t[2] :: any
	local ok, err = pcall(fn)
	if not ok then bad += 1 log("TEST ERROR " .. name .. ": " .. tostring(err)) end
end
BA._send, BA.RETRY = realSend, realRetry
for _, b in Badges.List do b.Id = realIds[b.Key] end
log(bad == 0 and "ALL RIGHT" or bad .. " WRONG")
workspace:SetAttribute("BadgesDone", true)
