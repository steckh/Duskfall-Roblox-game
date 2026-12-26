--!strict
-- IntroCinematic (client)
-- A narrated fly-through of the Hub that tells the story of Duskfall, shown on
-- a hero's first visit (and again from the Hub's "Intro" button). Narration is
-- Roblox text-to-speech (AudioTextToSpeech), which auto-translates for each
-- player's language; subtitles always show, so it works with the sound off
-- and if speech generation fails.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local IntroCinematic = {}

local player = Players.LocalPlayer
local playing = false
local ctx

-- Narrator: British male, slowed slightly and pitched down for gravitas
local VOICE = "1"
local SPEED = 0.9
local PITCH = -2

type Shot = { line: string, from: CFrame, to: CFrame, min: number }

local function look(from: Vector3, at: Vector3): CFrame
	return CFrame.lookAt(from, at)
end

-- the Hub's landmarks (see Hub.lua): the west front, the Rift in the nave,
-- the heroes' alcove and the throne in the apse
local FRONT = Vector3.new(0, 51, -128)
local PIT = Vector3.new(0, 51, 10)
local HEROES = Vector3.new(-54, 57, -42)
local THRONE = Vector3.new(0, 60, 176)

local SHOTS: { Shot } = {
	{
		line = "Long ago, the miners of Duskfall dug too deep.",
		-- a slow sweep over the cliff-top yard onto the sunlit west front
		from = look(FRONT + Vector3.new(-170, 95, -300), FRONT + Vector3.new(0, 70, 0)),
		to = look(FRONT + Vector3.new(-50, 28, -190), FRONT + Vector3.new(0, 55, 0)),
		min = 6,
	},
	{
		line = "Beneath the old workings they found crystal that sang in the dark. And something that sang back.",
		-- high in the vault, looking down the nave at the Rift
		from = look(Vector3.new(-17, 146, -100), PIT),
		to = look(Vector3.new(-15, 116, -58), PIT + Vector3.new(0, -8, 0)),
		min = 7,
	},
	{
		line = "The Dusk rose from below. The lanterns went out, one by one, and the mine was sealed.",
		-- over the balustrade, into the violet pit
		from = look(PIT + Vector3.new(0, 26, -30), PIT + Vector3.new(0, -16, 8)),
		to = look(PIT + Vector3.new(0, 12, -20), PIT + Vector3.new(0, -18, 10)),
		min = 7,
	},
	{
		line = "Now the hollows are waking. Every night, the dark climbs a little higher.",
		-- through the arcade toward the heroes' alcove
		from = look(Vector3.new(-50, 63, -84), HEROES + Vector3.new(0, 2, 0)),
		to = look(Vector3.new(-53, 60, -66), HEROES + Vector3.new(0, 1, 0)),
		min = 6,
	},
	{
		line = "Heroes gather in the last lit hall. Every descent is different. Every death teaches.",
		-- down the length of the nave to the throne
		from = look(Vector3.new(0, 58, -112), THRONE + Vector3.new(0, 20, 0)),
		to = look(Vector3.new(0, 63, -70), THRONE + Vector3.new(0, 16, 0)),
		min = 6,
	},
	{
		line = "Take up your blade. Choose your gifts. Descend, and bring back the light.",
		-- from the apse back toward the Rift, sinking to its edge
		from = look(Vector3.new(0, 90, 140), PIT),
		to = look(Vector3.new(0, 62, 44), PIT + Vector3.new(0, -24, 0)),
		min = 6,
	},
}

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(className)
	for k, v in props do (inst :: any)[k] = v end
	if parent then inst.Parent = parent end
	return inst
end

-- speech for one line; returns the node and its length (0 if it failed)
local skipped = false -- set by the Skip button, a gamepad, or Stop()

local FIRST_WAIT = 1.2 -- seconds of black for the first line's voice
local VOICE_LATE = 2.5 -- a voice later than this into its picture stays out

local function speech(text: string, output: AudioDeviceOutput, folder: Instance): (AudioTextToSpeech?, number)
	local ok, tts = pcall(function()
		local t = make("AudioTextToSpeech", {
			Text = text, VoiceId = VOICE, Speed = SPEED, Pitch = PITCH, Volume = 1.6,
		}, folder) :: AudioTextToSpeech
		make("Wire", { SourceInstance = t, TargetInstance = output }, t)
		return t
	end)
	if not ok or not tts then return nil, 0 end
	local okLoad, status = pcall(function() return tts:LoadAsync() end)
	if not okLoad or status ~= Enum.AssetFetchStatus.Success or tts.TimeLength <= 0 then
		tts:Destroy()
		return nil, 0
	end
	return tts, tts.TimeLength
end

-- cut the story short (a run started underneath it)
function IntroCinematic:Stop()
	if playing then skipped = true end
end

function IntroCinematic:IsPlaying(): boolean
	return playing
end

function IntroCinematic:Play(onDone: (() -> ())?)
	if playing then return end
	playing = true
	local cam = Workspace.CurrentCamera
	local pgui = player:WaitForChild("PlayerGui")
	local mainUI = pgui:FindFirstChild("RogueUI") :: ScreenGui?
	local wasEnabled = mainUI and mainUI.Enabled
	if mainUI then mainUI.Enabled = false end
	-- no "Use" prompts from the castle floating over the film
	ProximityPromptService.Enabled = false
	if ctx and ctx.audio then ctx.audio:SetDuck(0.35) end

	-- letterbox, subtitles, fade and skip
	local gui = make("ScreenGui", {
		Name = "IntroGui", DisplayOrder = 50, IgnoreGuiInset = true, ResetOnSpawn = false, ClipToDeviceSafeArea = false,
	}, pgui) :: ScreenGui
	-- the bars run on past a phone's notch, to the real edges of the screen
	for _, top in { true, false } do
		make("Frame", {
			BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0,
			Size = UDim2.new(1, 400, 0.12, 100), Position = top and UDim2.fromOffset(-200, -100) or UDim2.new(0, -200, 0.88, 0),
		}, gui)
	end
	local sub = make("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.new(0.8, 0, 0.1, 0), Position = UDim2.new(0.1, 0, 0.89, 0),
		Font = Enum.Font.Merriweather, TextScaled = true, TextColor3 = Color3.fromRGB(240, 226, 200),
		TextTransparency = 1, Text = "",
	}, gui) :: TextLabel
	make("UITextSizeConstraint", { MaxTextSize = 30 }, sub)
	local fade = make("Frame", {
		BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0), ZIndex = 5,
	}, gui) :: Frame
	local title = make("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0.2, 0), Position = UDim2.new(0, 0, 0.4, 0),
		Font = Enum.Font.Fondamento, TextScaled = true, TextColor3 = Color3.fromRGB(255, 196, 120),
		Text = "DUSKFALL", TextTransparency = 1, ZIndex = 6,
	}, gui) :: TextLabel
	make("UITextSizeConstraint", { MaxTextSize = 110 }, title)
	local skip = make("TextButton", {
		Text = "Skip  »", Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = Color3.fromRGB(230, 220, 200),
		BackgroundColor3 = Color3.fromRGB(30, 26, 34), BackgroundTransparency = 0.3,
		Size = UDim2.new(0, 110, 0, 38), Position = UDim2.new(1, -130, 0.12, 14), ZIndex = 7, AutoButtonColor = true,
	}, gui) :: TextButton
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, skip)

	skipped = false
	skip.Activated:Connect(function() skipped = true end)
	-- a gamepad has no cursor for the button: A or B skips too
	local padSkip = game:GetService("UserInputService").InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.ButtonA or input.KeyCode == Enum.KeyCode.ButtonB then
			skipped = true
		end
	end)

	-- narration: generate every line up front, in parallel
	local folder = make("Folder", { Name = "IntroAudio" }, SoundService)
	local output = make("AudioDeviceOutput", {}, folder) :: AudioDeviceOutput
	-- one line at a time: speech generation is rate limited per client, so
	-- each line is generated while the one before it plays, with retries
	local voices: { [number]: { tts: AudioTextToSpeech?, len: number } } = {}
	local onShot = 0
	task.spawn(function()
		local tries = 4
		for i, shot in SHOTS do
			if skipped then break end
			if i < onShot then continue end -- the film is past this one
			local t, len = nil, 0
			for attempt = 1, tries do
				t, len = speech(shot.line, output, folder)
				if t or skipped then break end
				task.wait(1.5 * attempt)
			end
			voices[i] = { tts = t, len = len }
			-- no voice for the first line: there is none tonight, only words
			if i == 1 and not t then tries = 1 end
		end
	end)

	-- a cooler, darker grade while the story is told
	local Lighting = game:GetService("Lighting")
	local grade = make("ColorCorrectionEffect", {
		Name = "IntroGrade", Brightness = -0.06, Contrast = 0.18, Saturation = -0.35,
		TintColor = Color3.fromRGB(214, 214, 255),
	}, Lighting)

	-- camera: lerp between each shot's two frames
	cam.CameraType = Enum.CameraType.Scriptable
	local shotFrom, shotTo, shotStart, shotLen = SHOTS[1].from, SHOTS[1].to, os.clock(), 1
	RunService:BindToRenderStep("DuskfallIntro", Enum.RenderPriority.Camera.Value + 2, function()
		local a = math.clamp((os.clock() - shotStart) / shotLen, 0, 1)
		local e = a * a * (3 - 2 * a)
		cam.CameraType = Enum.CameraType.Scriptable
		cam.CFrame = shotFrom:Lerp(shotTo, e)
		cam.FieldOfView = 55
	end)

	local function wait(seconds: number)
		local t0 = os.clock()
		while os.clock() - t0 < seconds and not skipped do task.wait() end
	end
	local function tween(obj: Instance, t: number, props)
		TweenService:Create(obj, TweenInfo.new(t, Enum.EasingStyle.Sine), props):Play()
	end

	-- give the first line a moment to generate
	local t0 = os.clock()
	while not voices[1] and os.clock() - t0 < FIRST_WAIT and not skipped do task.wait() end

	for i, shot in SHOTS do
		if skipped then break end
		onShot = i
		local v = voices[i]
		local spoken = (v and v.len or 0)
		-- without speech, give readers time for the subtitle
		local readTime = #string.split(shot.line, " ") * 0.38
		local len = math.max(shot.min, (spoken > 0 and spoken or readTime) + 1.2)
		shotFrom, shotTo, shotStart, shotLen = shot.from, shot.to, os.clock(), len + 0.8
		tween(fade, i == 1 and 1.4 or 0.6, { BackgroundTransparency = 1 })
		sub.Text = shot.line
		tween(sub, 0.5, { TextTransparency = 0 })
		-- the picture doesn't wait for the voice: it joins in if it is ready soon
		local s0, spoke = os.clock(), false
		wait(0.4)
		while not skipped and os.clock() - s0 < len - 0.2 do
			local late = voices[i]
			if not spoke and late and late.tts and os.clock() - s0 < VOICE_LATE then
				spoke = true
				late.tts:Play()
				len = math.max(len, os.clock() - s0 + late.len + 0.8)
			end
			task.wait()
		end
		tween(sub, 0.4, { TextTransparency = 1 })
		if i < #SHOTS then tween(fade, 0.6, { BackgroundTransparency = 0 }) end
		wait(0.6)
	end

	-- title card
	if not skipped then
		tween(fade, 1, { BackgroundTransparency = 0 })
		wait(1)
		tween(title, 1.2, { TextTransparency = 0 })
		wait(2.6)
		tween(title, 0.8, { TextTransparency = 1 })
		wait(0.9)
	end

	-- hand the camera back
	RunService:UnbindFromRenderStep("DuskfallIntro")
	folder:Destroy()
	grade:Destroy()
	cam.CameraType = Enum.CameraType.Custom
	cam.FieldOfView = 70
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then cam.CameraSubject = hum end
	-- start behind the hero, facing where they face, not where the last shot looked
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		local flat = root.CFrame.LookVector
		cam.CFrame = CFrame.lookAt(root.Position - flat * 12 + Vector3.new(0, 6, 0), root.Position + Vector3.new(0, 2, 0))
	end
	fade.BackgroundTransparency = 0
	title.TextTransparency = 1
	skip.Visible = false
	padSkip:Disconnect()
	sub.Visible = false
	tween(fade, 0.8, { BackgroundTransparency = 1 })
	task.delay(0.9, function() gui:Destroy() end)
	if mainUI then mainUI.Enabled = wasEnabled == true end
	ProximityPromptService.Enabled = true
	if ctx and ctx.audio then ctx.audio:SetDuck(1) end
	playing = false
	if onDone then onDone() end
end

function IntroCinematic:Init(c)
	ctx = c
	ctx.intro = IntroCinematic
end

return IntroCinematic
