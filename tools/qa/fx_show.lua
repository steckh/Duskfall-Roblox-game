-- fx_show (server, Studio only)
-- Plays ability effects over and over in a real room, to look at them.
-- Attributes on workspace: QAStore first (as in every test here); FxHero and
-- FxFloor before it starts; then FxShow, a list such as "Meteor,frost:line",
-- played one after another, FxEvery seconds apart. A name alone is an effect of
-- its own; kind:flavour is one of the paths' (Client/PathEffects).
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local RS = game:GetService("ReplicatedStorage")
local Net = require(RS.Shared.Net)
local Server = game:GetService("ServerScriptService").Server
local RM = require(Server.RunManager)
local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
local remote = Net:Get(Net.Names.PlayEffect)
local function until_(s: number, f) local t = os.clock() repeat if f() then return true end task.wait(0.1) until os.clock() - t > s return false end

RM:StartRun(p, workspace:GetAttribute("FxHero") or "Mage", 4242)
assert(until_(15, function() local s = RM:GetRunState(p) return s and s.Floor_ end), "no run")
task.wait(1)
local st = RM:GetRunState(p)
st.XPToNext = 1e9
local floor = workspace:GetAttribute("FxFloor") or 1
if floor > 1 then
	st.Floor = floor - 1
	RM:AdvanceFloor(p)
	until_(15, function() return st.Floor == floor and st.Floor_ end)
	task.wait(1.5)
end
-- the first room has no foes; the hero stands at one side, looking in
local room
for _, r in st.Floor_.rooms do if r.isSpawn then room = r end end
local root = p.Character:WaitForChild("HumanoidRootPart") :: BasePart
local mid = room.center
local from = mid + Vector3.new(0, 3, 12)
root.CFrame = CFrame.lookAt(from, Vector3.new(mid.X, from.Y, mid.Z))
local spot = Vector3.new(mid.X, mid.Y + 3, mid.Z - 4)
workspace:SetAttribute("FxSpot", spot)
local id, C = p.UserId, Color3.fromRGB
local HUES = { holy = C(255, 226, 140), hex = C(170, 60, 210), fire = C(255, 110, 40), ice = C(150, 215, 255), poison = C(140, 215, 70), dark = C(120, 70, 200),
	wind = C(200, 235, 220), rock = C(220, 160, 90), bone = C(200, 230, 180), sword = C(255, 226, 140), bomb = C(255, 120, 50), arrow = C(140, 230, 150) }
local aim = CFrame.lookAt(from, spot)
local LOOKS: { [string]: () -> any } = {
	Meteor = function() return { cframe = CFrame.new(spot), from = from } end, Meteorite = function() return { cframe = CFrame.new(spot) } end,
	FrostNova = function() return { cframe = aim } end, Whirlwind = function() return { cframe = aim } end,
	Leap = function() return { from = from, to = spot } end, Dash = function() return { from = from - Vector3.new(14, 0, 8), to = from + Vector3.new(14, 0, -8) } end,
	Shadowstep = function() return { from = from - Vector3.new(6, 0, 4), to = from + Vector3.new(5, 0, -6) } end,
	Flurry = function() return {} end, Fan = function() return {} end, SoulHarvest = function() return {} end,
	Souls = function() return { points = { spot, spot + Vector3.new(7, 0, 2), spot - Vector3.new(7, 0, -2) } } end,
	Storm = function() return { strikes = 6 } end, Lightning = function() return { cframe = CFrame.new(spot + Vector3.new(math.random(-6, 6), 0, math.random(-6, 6))) } end,
	LastStand = function() return {} end, Phoenix = function() return {} end, LevelUp = function() return {} end,
	Cleave = function() return { cframe = aim, range = 10 } end, Explosion = function() return { cframe = CFrame.new(spot) } end,
	SlamImpact = function() return { cframe = CFrame.new(spot - Vector3.new(0, 3, 0)), radius = 12 } end, RockFall = function() return { cframe = CFrame.new(spot - Vector3.new(0, 3, 0)), radius = 7 } end,
	Chain = function() return { points = { from, spot, spot + Vector3.new(9, 0, 3) } } end, Pulse = function() return { cframe = aim, radius = 12, color = C(190, 150, 255) } end,
	Summon = function() return { cframe = CFrame.new(spot - Vector3.new(0, 3, 0)) } end, BossEnrage = function() return { cframe = CFrame.new(spot) } end,
}
-- what foes and hazards do
local ray = RaycastParams.new() ray.FilterDescendantsInstances = { p.Character }
local under = workspace:Raycast(spot + Vector3.new(0, 3, 0), Vector3.new(0, -12, 0), ray)
local low = under and under.Position or spot - Vector3.new(0, 3, 0)
local function at(dx: number, dz: number): CFrame return CFrame.new(low + Vector3.new(dx, 0, dz)) end
local FOES: { [string]: () -> any } = {
	SlamWarn = function() return { cframe = at(0, 0), radius = 10, time = 1.2 } end,
	LineWarn = function() return { cframe = CFrame.lookAt(low, low + Vector3.new(1, 0, 0.3)), length = 24, width = 6, time = 1.2 } end,
	ConeWarn = function() return { cframe = CFrame.lookAt(low, low + Vector3.new(1, 0, 0.3)), radius = 18, half = 0.5, time = 1.2 } end,
	PatchPoison = function() return { name = "Patch", kind = "poison", cframe = at(-7, 0), radius = 5, time = 3 } end,
	PatchSpore = function() return { name = "Patch", kind = "spore", cframe = at(5, -6), radius = 5, time = 3 } end,
	PatchFrost = function() return { name = "Patch", kind = "frost", cframe = at(6, 5), radius = 5, time = 3 } end,
	PatchFire = function() return { name = "Patch", kind = "fire", cframe = at(-5, -11), radius = 5, time = 3 } end,
	LobLava = function() return { name = "Lob", look = "lava", cframe = at(-14, -6), goal = low + Vector3.new(6, 0, 0), size = 3, time = 1 } end,
	LobIce = function() return { name = "Lob", look = "ice", cframe = at(14, -6), goal = low + Vector3.new(-6, 0, 0), size = 3, time = 1 } end,
	LobRock = function() return { name = "Lob", look = "rock", cframe = at(14, 0), goal = low, size = 3, time = 1 } end,
	Shatter = function() return { cframe = CFrame.new(spot), radius = 4 } end,
	Wave = function() return { cframe = CFrame.lookAt(spot - Vector3.new(12, 1, 0), spot + Vector3.new(12, -1, 0)), length = 24, width = 7, time = 1 } end,
	Breath = function() return { cframe = CFrame.lookAt(spot - Vector3.new(10, 0, 0), spot), radius = 18, half = 0.5, time = 1 } end,
	CeilingWarn = function() return { hid = 0, cframe = at(0, 0), radius = 6, time = 1.2 } end,
	KegFuse = function() return { hid = 0, cframe = at(0, 0), radius = 9, time = 1 } end, KegBlast = function() return { hid = 0, cframe = at(0, 0), radius = 9 } end,
	CartBell = function() return { hid = 0, cframe = CFrame.lookAt(low, low + Vector3.new(1, 0, 0)), from = low - Vector3.new(20, 0, 0), length = 40, width = 6.8, time = 1.5 } end,
	CrystalHum = function() return { hid = 0, cframe = at(0, 0), inner = 5, outer = 12, time = 1.1 } end, CrystalBurst = function() return { hid = 0, cframe = at(0, 0), inner = 5, outer = 12 } end,
	IceBreak = function() return { hid = 0, cframe = at(0, 0), radius = 5.5 } end,
	Vents = function() return { hid = 0, cframe = at(0, 0), spots = { low, low + Vector3.new(11, 0, -3), low - Vector3.new(11, 0, 3) }, radius = 4.5, glow = 1, jet = 1 } end,
	SetBonus = function() return { color = C(255, 200, 90) } end,
}
for k, v in FOES do LOOKS[k] = v end
-- "shot:orb", "shot:enemy", "shot:stone", "shot:cannon"…: a volley across the view
local shots = 0
local function volley(style: string)
	local Net = require(game.ReplicatedStorage.Shared.Net)
	for i, hue in { "fire", "ice", "hex", "poison" } do
		shots += 1
		local n, o = 900000 + shots, spot + Vector3.new(-15, 0, 8 - i * 4)
		Net:Get(Net.Names.Projectile):FireClient(p, { id = n, style = style, color = HUES[hue], origin = o, dir = Vector3.xAxis, speed = 22, range = 30, hostile = style == "enemy" })
		task.delay(1.3, function() Net:Get(Net.Names.ProjectileEnd):FireClient(p, { id = n, pos = o + Vector3.new(28, 0, 0), hit = true }) end)
	end
end
local function data(name: string): any
	local kind, flavour = name:match("^(%l+):?(%l*)$")
	if not kind then
		local d = (LOOKS[name] or function() return { cframe = CFrame.new(spot) } end)()
		d.name, d.userId = d.name or name, id
		return d
	end
	local tied = kind == "aura" or kind == "ward" or kind == "spin"
	local far = kind == "line" or kind == "beam" or kind == "zap" or kind == "lob" or kind == "orb" or kind == "twister"
	return { name = "Path", kind = kind, flavour = flavour ~= "" and flavour or nil, shape = flavour ~= "" and flavour or nil, userId = tied and id or nil,
		cframe = CFrame.new(far and from + Vector3.new(-6, 0, -2) or spot), to = far and spot + Vector3.new(10, 0, -4) or nil, color = HUES[flavour] or C(190, 200, 255), radius = 9, time = (kind == "lob" or kind == "fall") and 0.5 or 2.5 }
end
workspace:SetAttribute("FxReady", true)
while true do
	local list = workspace:GetAttribute("FxShow")
	if not list or list == "" then task.wait(0.2) continue end
	for name in list:gmatch("[^,]+") do
		if workspace:GetAttribute("FxShow") ~= list then break end
		workspace:SetAttribute("FxNow", name)
		if name:match("^shot:") then volley(name:sub(6)) else remote:FireClient(p, data(name)) end
		task.wait(workspace:GetAttribute("FxEvery") or 2)
	end
end
