--!strict
-- HubBanter
-- The Smith talks when you walk up to him. His first line after a run is about
-- that run (what killed you, a new record, the gear you brought back); after
-- that he has general advice. A speech bubble over his head, client-side only.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local HubBanter = {}

local player = Players.LocalPlayer
local profile: any = nil
local ctx: any = nil
local lastRunKey: string? = nil -- the run he has already talked about
local near = false
local bubble: BillboardGui? = nil
local label: TextLabel? = nil
local idleIndex = 0
local hideAt = 0
local nextCheck = 0

local TALK_RANGE = 16
local LEAVE_RANGE = 24

local FIRST_VISIT = {
	"New blood. Bring me iron from below and I'll make it sing.",
}
local IDLE = {
	"Armor drops deeper down. Bosses never come back empty-handed.",
	"Don't like a piece's bonus stats? I can reforge them. For a price.",
	"Four pieces of one set and you'll feel it. Two is a start.",
	"I put a fresh rack out every day. Something special on the end.",
	"A unique piece has a story. Some of them want to go home.",
	"Upgrades stack. A +5 Common can outlast a careless Legendary.",
	"Salvage what you won't wear. Echoes don't rust.",
	"The deeper you go, the better the steel. And the worse the things holding it.",
}

local function pick(list: { string }): string
	return list[math.random(1, #list)]
end

local function runKey(r): string?
	if type(r) ~= "table" then return nil end
	return ("%s:%s:%s:%s"):format(tostring(r.floor), tostring(r.class), tostring(r.killedBy), tostring(r.kills))
end

local function aboutRun(r): string
	if r.reason == "victory" then
		return pick({
			"You put the Nightmare down? Then the dark owes us both a drink.",
			"I saw the light come up the stairs before you did. Well fought, hero.",
		})
	end
	if r.newBest then
		return pick({
			("Floor %d! Deeper than you've ever been. The anvil's been ringing for you."):format(r.floor),
			("Floor %d. They'll be telling that one at the tables tonight."):format(r.floor),
		})
	end
	if r.reason == "leave" or r.reason == "abandoned" then
		return "Back early? Knowing when to turn around is its own kind of courage."
	end
	if r.killedBy and r.byBoss then
		return pick({
			("So the %s got you. Tough hide. Bring something heavier next time."):format(r.killedBy),
			("The %s again? Watch for its tell. Everything down there has one."):format(r.killedBy),
		})
	end
	if (r.floor or 1) <= 1 then
		return "Barely past the door. Happens to all of us. Eat something and go again."
	end
	if (r.gear or 0) >= 2 then
		return ("You came back with %d pieces of gear. Show me. I can rework what you don't like."):format(r.gear)
	end
	if (r.heat or 0) > 0 then
		return "Fighting under pacts? Brave. Or foolish. Same thing, down there."
	end
	if r.killedBy then
		return pick({
			("Done in by a %s? Keep your guard up."):format(r.killedBy),
			("A %s, eh? Next time, dodge first and swing second."):format(r.killedBy),
		})
	end
	return ("Floor %d. Not bad. Not done, either."):format(r.floor or 1)
end

local function nextLine(): string
	if not profile then return pick(IDLE) end
	local r = profile.lastRun
	local key = runKey(r)
	if key and key ~= lastRunKey then
		lastRunKey = key
		return aboutRun(r)
	end
	if (profile.totalRuns or 0) == 0 and idleIndex == 0 then
		idleIndex += 1
		return FIRST_VISIT[1]
	end
	idleIndex = idleIndex % #IDLE + 1
	return IDLE[idleIndex]
end

local function ensureBubble(head: BasePart)
	if bubble and bubble.Adornee == head and bubble.Parent then return end
	if bubble then bubble:Destroy() end
	local bb = Instance.new("BillboardGui")
	bb.Name = "SmithBubble"
	bb.Size = UDim2.new(0, 300, 0, 80)
	bb.StudsOffset = Vector3.new(0, 4.6, 0)
	bb.MaxDistance = 60
	bb.Adornee = head
	bb.Enabled = false
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 1)
	frame.Position = UDim2.new(0.5, 0, 1, 0)
	frame.Size = UDim2.new(1, 0, 1, 0)
	frame.AutomaticSize = Enum.AutomaticSize.None
	frame.BackgroundColor3 = Color3.fromRGB(28, 22, 18)
	frame.BackgroundTransparency = 0.12
	frame.Parent = bb
	local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 10); corner.Parent = frame
	local stroke = Instance.new("UIStroke"); stroke.Color = Color3.fromRGB(255, 190, 110); stroke.Thickness = 1.5; stroke.Parent = frame
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12); pad.PaddingRight = UDim.new(0, 12)
	pad.PaddingTop = UDim.new(0, 8); pad.PaddingBottom = UDim.new(0, 8)
	pad.Parent = frame
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.new(1, 0, 1, 0)
	t.Font = Enum.Font.Fondamento
	t.TextSize = 18
	t.TextWrapped = true
	t.TextColor3 = Color3.fromRGB(255, 232, 200)
	t.Text = ""
	t.Parent = frame
	bb.Parent = player:WaitForChild("PlayerGui")
	bubble = bb
	label = t
end

local function say(head: BasePart, text: string)
	ensureBubble(head)
	local bb, t = bubble :: BillboardGui, label :: TextLabel
	bb.Enabled = true
	t.Text = text
	t.MaxVisibleGraphemes = 0
	-- typewriter
	local n = utf8.len(text) or #text
	local tween = TweenService:Create(t, TweenInfo.new(math.min(2.2, n * 0.025), Enum.EasingStyle.Linear), { MaxVisibleGraphemes = n })
	tween:Play()
	hideAt = os.clock() + 7 + n * 0.03
end

function HubBanter:SetProfile(p)
	profile = p
end

function HubBanter:Init(c)
	ctx = c
	RunService.Heartbeat:Connect(function()
		-- a few looks a second are plenty to notice someone walking up
		if os.clock() < nextCheck then return end
		nextCheck = os.clock() + 0.15
		if bubble and bubble.Enabled and os.clock() > hideAt then bubble.Enabled = false end
		if ctx and ctx.state.inRun then
			near = false
			if bubble then bubble.Enabled = false end
			return
		end
		local hub = workspace:FindFirstChild("Hub")
		local smith = hub and hub:FindFirstChild("Smith")
		local head = smith and smith:FindFirstChild("Head") :: BasePart?
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not head or not root then return end
		local d = (root.Position - head.Position).Magnitude
		if not near and d <= TALK_RANGE then
			near = true
			say(head, nextLine())
		elseif near and d > LEAVE_RANGE then
			near = false
			if bubble then bubble.Enabled = false end
		end
	end)
end

return HubBanter
