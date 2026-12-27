--!strict
-- InputController
-- Every gameplay control goes through Roblox's Input Action System: one
-- InputContext ("PlayContext") holds an InputAction per verb, and each action
-- has a keyboard/mouse binding, a gamepad binding and an on-screen touch
-- button. The handlers below don't care which device fired them.
--
--   action     keyboard/mouse   gamepad      touch
--   Attack     left mouse       R2           Strike
--   Dodge      Left Shift       X            Roll
--   Ability    Q (+ right mouse, if chosen in Settings)  B / L2  Skill
--   Interact   E                Y            Use
--   Potion     1-5              D-pad up     (tap a potion slot)
--
-- Mouse players hit exactly where the cursor points. Touch and gamepad players
-- have no cursor, so attacks and abilities go where the hero is walking or
-- facing, bent a little onto a foe that is already almost in line.
--
-- The server stays the authority on cooldowns, damage and state; the client
-- only asks.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")

local Net = require(ReplicatedStorage.Shared.Net)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Util = require(ReplicatedStorage.Shared.Util)
local UIKit = require(script.Parent.UIKit)

local player = Players.LocalPlayer
local InputController = {}
local ctx

-- ===== device ============================================================

local function preferred(): Enum.PreferredInput
	return UserInputService.PreferredInput
end

local function usingMouse(): boolean
	return preferred() == Enum.PreferredInput.KeyboardAndMouse
end

-- ===== aiming ============================================================

local ASSIST_CONE = math.cos(math.rad(15)) -- touch/gamepad: ±15° of the hero's facing
local ASSIST_REACH = 40 -- until the server has published the weapon's reach

local function flat(v: Vector3): Vector3?
	local f = Vector3.new(v.X, 0, v.Z)
	if f.Magnitude < 0.01 then return nil end
	return f.Unit
end

-- walls block the assist, the same way they block shots on the server
local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude
sightParams.RespectCanCollide = true
local function refreshSight()
	local list: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then table.insert(list, p.Character) end
	end
	for _, n in { "Enemies", "Orbs", "ClientProjectiles" } do
		local f = workspace:FindFirstChild(n)
		if f then table.insert(list, f) end
	end
	sightParams.FilterDescendantsInstances = list
end

-- the living foe closest to the line along `facing`: inside the narrow cone,
-- within the weapon's reach and in plain sight. Anything else gets no help.
local function assistTarget(origin: Vector3, facing: Vector3, reach: number): Vector3?
	local folder = workspace:FindFirstChild("Enemies")
	if not folder then return nil end
	refreshSight()
	local eye = origin + Vector3.new(0, 1, 0)
	local best, bestScore = nil, math.huge
	for _, m in folder:GetChildren() do
		-- (a keg is hit when it is meant, never by help)
		if m:IsA("Model") and not m:GetAttribute("Dead") and not m:GetAttribute("Hazard") then
			local pos = m:GetPivot().Position
			local to = Vector3.new(pos.X - origin.X, 0, pos.Z - origin.Z)
			local d = to.Magnitude
			if d > 0.1 and d <= reach and to.Unit:Dot(facing) >= ASSIST_CONE then
				local along = to:Dot(facing)
				local score = (to - facing * along).Magnitude + d * 0.15
				if score < bestScore and not workspace:Raycast(eye, pos - eye, sightParams) then
					best, bestScore = pos, score
				end
			end
		end
	end
	return best
end

-- where the attack goes, and which way the hero should face for it
local function aimDirection(): (Vector3?, Vector3?)
	local character = player.Character
	local root = character and Util.getRoot(character)
	if not root then return nil end
	local facing = flat(root.CFrame.LookVector) or Vector3.zAxis
	if usingMouse() then
		-- aim where the cursor points, ignoring scenery: mouse.Hit stops on
		-- invisible helpers, walls and the hero's own body and bends the shot
		local cam = workspace.CurrentCamera
		local m = UserInputService:GetMouseLocation()
		if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
			m = cam.ViewportSize / 2
		end
		-- where the cursor ray meets the ground plane at hero height
		local ray = cam:ViewportPointToRay(m.X, m.Y)
		local y = root.Position.Y
		if ray.Direction.Y < -0.02 then
			local tHit = (y - ray.Origin.Y) / ray.Direction.Y
			if tHit > 0 then
				local dir = flat(ray.Origin + ray.Direction * tHit - root.Position)
				if dir and (ray.Origin + ray.Direction * tHit - root.Position).Magnitude > 1.5 then return dir end
			end
		end
		-- looking at the horizon: the cursor's direction from above
		return flat(ray.Direction) or facing
	end
	-- touch / gamepad: walking direction is the player's intent; a foe almost
	-- on that line gets the hit. The hero keeps facing the line itself, or shot
	-- after shot would turn them along with a foe that walks past.
	local hum = character:FindFirstChildOfClass("Humanoid")
	local line = (hum and flat(hum.MoveDirection)) or facing
	local reach = (character:GetAttribute("AttackReach") :: number?) or ASSIST_REACH
	local enemy = assistTarget(root.Position, line, reach)
	return (enemy and flat(enemy - root.Position)) or line, line
end

-- a mouse click on a menu button must not also swing the sword
local function mouseOverButton(): boolean
	if not usingMouse() then return false end
	local pos = UserInputService:GetMouseLocation()
	local inset = GuiService:GetGuiInset()
	local objs = player.PlayerGui:GetGuiObjectsAtPosition(pos.X - inset.X, pos.Y - inset.Y)
	for _, o in objs do
		if o:IsA("GuiButton") and o.Visible and o.Active then return true end
	end
	return false
end

-- ===== verbs ==============================================================

local attackDueAt = 0 -- when the weapon is ready again
-- a menu was up at the last check, a moment ago: the gamepad button that
-- closes it (B) must not cast as well
local menuUp = false

local function canAct(): boolean
	-- (the server holds a hero who is down, asleep or knocked out by the root)
	local root = Util.getRoot(player.Character)
	return ctx.state.inRun and not ctx.state.choosingUpgrade and not menuUp and root ~= nil and not root.Anchored
end

local function tryAttack()
	if not canAct() then return end
	-- pace requests (and the swing animation) by the weapon's real attack
	-- interval, which the server publishes on the character; the server still
	-- has the final say
	local now = os.clock()
	if now < attackDueAt then return end
	local char = player.Character
	-- counted from when it was due, not from this frame, or every swing of a held
	-- button would lose part of a frame
	local interval = (char and char:GetAttribute("AttackInterval") :: number?) or 0.45
	attackDueAt = (now - attackDueAt < 0.1 and attackDueAt or now) + interval
	local dir, line = aimDirection()
	-- face the swing so it reads on touch/gamepad too
	local root = char and Util.getRoot(char)
	if line and root and not usingMouse() then
		root.CFrame = CFrame.lookAt(root.Position, root.Position + line)
	end
	Net:Get(Net.Names.RequestAttack):FireServer(dir)
	if ctx.triggerSwing then ctx.triggerSwing() end
	if ctx.onAction then ctx.onAction("Attack") end
end

-- dodge roll: the client moves its own character (it owns the physics) and the
-- server grants the invulnerability frames
local DODGE_COOLDOWN = GameConfig.RollCooldown
local ROLL_TIME = 0.32
local ROLL_SPEED = 52
local lastDodge = -math.huge
-- the Soul Tree's Tumbler shortens it (the server publishes the multiplier)
local function rollCooldown(): number
	local c = player.Character
	return DODGE_COOLDOWN * ((c and c:GetAttribute("RollCooldownMult")) or 1)
end

local straight = false -- a click on the HUD: the cursor is down there, so go where the hero faces
local function tryDodge()
	if not canAct() then return end
	local now = os.clock()
	local cd = rollCooldown()
	if now - lastDodge < cd then return end
	local char = player.Character
	local root = char and Util.getRoot(char)
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 then return end
	lastDodge = now
	-- roll where the hero is walking, or toward the aim when standing still
	local dir = flat(hum.MoveDirection) or not straight and aimDirection() or flat(root.CFrame.LookVector) or Vector3.zAxis
	Net:Get(Net.Names.RequestDodge):FireServer(dir)
	ctx.dodgeReadyAt = now + cd
	ctx.dodgeCooldown = cd
	if ctx.onAction then ctx.onAction("Dodge") end

	root.CFrame = CFrame.lookAt(root.Position, root.Position + dir)
	local att = Instance.new("Attachment")
	att.Parent = root
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.xAxis
	lv.SecondaryTangentAxis = Vector3.zAxis
	lv.MaxForce = 1e6
	lv.Parent = root
	local t0 = os.clock()
	local conn
	conn = RunService.Heartbeat:Connect(function()
		local a = (os.clock() - t0) / ROLL_TIME
		if a >= 1 or not root.Parent then
			conn:Disconnect()
			lv:Destroy()
			att:Destroy()
			return
		end
		-- fast out of the gate, easing into the landing
		local v = dir * ROLL_SPEED * (1 - a * a * 0.7)
		lv.PlaneVelocity = Vector2.new(v.X, v.Z)
	end)
	if ctx.playRollFor then ctx.playRollFor(char) end
	if ctx.audio then ctx.audio:Play("Whoosh") end
end

local aiming = 0 -- (the latest cast that is still telling where it aims)
local function tryAbility(slot: number?)
	if not canAct() then return end
	slot = slot or 1
	-- a path's skill that isn't learned yet, or not ready
	if slot ~= 1 and not (ctx.extraKnown and ctx.extraKnown[slot] and (not ctx.slotRemaining or ctx.slotRemaining(slot) <= 0.1)) then return end
	-- abilities aim the hero first on touch/gamepad
	local char = player.Character
	local root = char and Util.getRoot(char)
	local dir, line = aimDirection()
	if straight and root then dir = flat(root.CFrame.LookVector) or dir end
	if line and root and not usingMouse() then
		root.CFrame = CFrame.lookAt(root.Position, root.Position + line)
	end
	Net:Get(Net.Names.RequestAbility):FireServer(dir, slot)
	if slot == 1 then
		if ctx.startAbilityCooldown then ctx.startAbilityCooldown() end
	else
		-- a path's ability can go on for a moment: keep telling it where to aim
		aiming += 1
		local mine = aiming
		task.spawn(function()
			for _ = 1, 9 do
				task.wait(0.15)
				local d = aimDirection()
				if not canAct() or aiming ~= mine then return end
				if d then Net:Get(Net.Names.AbilityAim):FireServer(d) end
			end
		end)
	end
	if ctx.onAction then ctx.onAction("Ability") end
end

local function usePotion(slot: number)
	if not ctx.state.inRun then return end
	Net:Get(Net.Names.UsePotion):FireServer(slot)
end

-- the first filled potion slot (for the gamepad's single potion button)
local function quickPotion()
	local potions = ctx.potions or {}
	for i = 1, 5 do
		if potions[i] then usePotion(i) return end
	end
	if ctx.toast then ctx.toast("No potions") end
end

-- A press a moment too early isn't lost: it goes off as soon as it can.
local EARLY = 0.25
local waiting: { [string]: { at: number, go: () -> () } } = {}
local function press(verb: string, left: number, go: () -> ())
	if left > 0 and left <= EARLY then
		waiting[verb] = { at = os.clock() + left, go = go }
	else
		waiting[verb] = nil
		go()
	end
end
local function pressAttack() press("attack", attackDueAt - os.clock(), tryAttack) end
local function pressDodge() press("dodge", (ctx.dodgeReadyAt or 0) - os.clock(), tryDodge) end
local function pressAbility(slot: number)
	local left = 0
	if slot ~= 1 then
		left = ctx.slotRemaining and (ctx.slotRemaining(slot)) or 0
	elseif ctx.abilityRemaining and ctx.hungerFull ~= true then
		left = (ctx.abilityRemaining())
	end
	press("ability", left, function() tryAbility(slot) end)
end

local function pressSlot(name: string)
	straight = true
	if name == "Roll" then tryDodge() else tryAbility(({ Ability = 1, Ability2 = 2, Ability3 = 3 })[name]) end
	straight = false
end

local function interact()
	if menuUp or ctx.state.choosingUpgrade then return end -- (the stairs mustn't answer from behind a menu)
	Net:Get(Net.Names.RequestInteract):FireServer()
end

-- ===== touch buttons =======================================================

local touchGui: ScreenGui
local touchButtons: { [string]: TextButton } = {}
local cooldownFills: { [string]: Frame } = {}

local INK = Color3.fromRGB(240, 228, 205)
local PANEL = Color3.fromRGB(28, 22, 34)
local RIM = Color3.fromRGB(200, 160, 90)

local function touchButton(name: string, label: string, size: number, x: number, y: number, rim: Color3?): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.Text = label
	b.Font = Enum.Font.Merriweather
	b.TextSize = math.max(15, math.floor(size * 0.23))
	b.TextColor3 = INK
	b.TextTransparency = 1
	b.AutoButtonColor = true
	b.BackgroundColor3 = PANEL
	b.BackgroundTransparency = 0.35
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.Size = UDim2.fromOffset(size, size)
	b.Position = UDim2.new(1, x, 1, y)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = b
	-- a riveted iron ring, its metal tinted by what the button does; the words
	-- are a copy on top, since a layer hides its parent's own text
	UIKit.layer(b, "medal", { ImageColor3 = (rim or RIM):Lerp(UIKit.IRON, 0.35), ZIndex = 1, Position = UDim2.fromOffset(-4, -4), Size = UDim2.new(1, 8, 1, 8) })
	local words = Instance.new("TextLabel")
	words.Name = "Words"
	words.BackgroundTransparency = 1
	words.TextStrokeTransparency = 0.5
	words.Size = UDim2.fromScale(1, 1)
	words.ZIndex = 3
	words.Parent = b
	for _, k in { "Text", "Font", "TextSize", "TextColor3" } do
		local function copy() (words :: any)[k] = (b :: any)[k] end
		b:GetPropertyChangedSignal(k):Connect(copy)
		copy()
	end
	-- cooldown shade that drains from the top
	local holder = Instance.new("Frame")
	holder.Name = "Cooldown"
	holder.BackgroundTransparency = 1
	holder.ClipsDescendants = true
	holder.Size = UDim2.fromScale(1, 1)
	holder.ZIndex = 2
	holder.Parent = b
	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = Color3.new(0, 0, 0)
	fill.BackgroundTransparency = 0.4
	fill.BorderSizePixel = 0
	fill.AnchorPoint = Vector2.new(0, 1)
	fill.Position = UDim2.fromScale(0, 1)
	fill.Size = UDim2.fromScale(1, 0)
	fill.Parent = holder
	local fc = Instance.new("UICorner")
	fc.CornerRadius = UDim.new(1, 0)
	fc.Parent = fill
	cooldownFills[name] = fill
	b.Parent = touchGui
	touchButtons[name] = b
	return b
end

local unlockTouch: (() -> ())? = nil -- lets go of the touch Lock
local function buildTouchGui()
	touchGui = Instance.new("ScreenGui")
	touchGui.Name = "TouchControls"
	touchGui.ResetOnSpawn = false
	touchGui.DisplayOrder = 5
	touchGui.Enabled = false
	touchGui.Parent = player:WaitForChild("PlayerGui")
	-- sized for a ~520px-tall screen; phones shrink it, tablets grow it
	local scale = Instance.new("UIScale")
	scale.Parent = touchGui
	local function rescale()
		local vp = workspace.CurrentCamera.ViewportSize
		scale.Scale = math.clamp(vp.Y / 560, 0.72, 1.2)
	end
	rescale()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
	-- laid out around the default jump button in the bottom-right corner. On a
	-- phone the map and the weapon bag end about 310 above the bottom edge
	touchButton("Attack", "Strike", 104, -205, -95, Color3.fromRGB(255, 120, 80))
	touchButton("Dodge", "Roll", 68, -100, -214)
	touchButton("Ability", "Skill", 72, -300, -175, Color3.fromRGB(150, 120, 255))
	-- learned abilities: shown once the hero knows them (see AbilityBar)
	touchButton("Ability2", "Skill 2", 58, -335, -255, Color3.fromRGB(150, 120, 255)).Visible = false
	touchButton("Ability3", "Skill 3", 58, -259, -269, Color3.fromRGB(150, 120, 255)).Visible = false
	touchButton("Interact", "Use", 58, -200, -215, Color3.fromRGB(120, 220, 140))

	-- shift lock for touch: the hero faces where the camera looks and the
	-- camera sits over the right shoulder, like Shift Lock on a computer
	local lockBtn = touchButton("ShiftLock", "Lock", 50, -45, -250, Color3.fromRGB(150, 200, 255))
	local locked = false
	local function paint()
		lockBtn.Text = locked and "Locked" or "Lock"
		lockBtn.TextSize = 13
		lockBtn.TextColor3 = locked and Color3.fromRGB(150, 200, 255) or INK
		lockBtn.BackgroundColor3 = locked and Color3.fromRGB(70, 90, 130) or PANEL
	end
	paint()
	local function setLock(on: boolean)
		if locked == on then return end
		locked = on
		paint()
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if not locked and hum then
			hum.AutoRotate = true
			hum.CameraOffset = Vector3.zero
		end
	end
	lockBtn.Activated:Connect(function() setLock(not locked) end)
	-- its button goes away with the touch controls, so it can't stay on without them
	unlockTouch = function() setLock(false) end
	RunService:BindToRenderStep("TouchShiftLock", Enum.RenderPriority.Camera.Value + 1, function()
		if not locked then return end
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local root = char and Util.getRoot(char)
		if not hum or not root or hum.Health <= 0 or root.Anchored or player:GetAttribute("Downed") then return end
		hum.AutoRotate = false
		hum.CameraOffset = Vector3.new(1.75, 0, 0)
		local look = workspace.CurrentCamera.CFrame.LookVector
		look = Vector3.new(look.X, 0, look.Z)
		if look.Magnitude > 0.01 then
			root.CFrame = CFrame.lookAt(root.Position, root.Position + look.Unit)
		end
	end)
end

-- ===== the action map =====================================================

local context: InputContext
local actions: { [string]: InputAction } = {}

-- keys typed into a text box (the seed field) are not commands
local function typing(): boolean
	return UserInputService:GetFocusedTextBox() ~= nil
end

local function guarded(fn: () -> ()): () -> ()
	return function()
		if typing() then return end
		fn()
	end
end

local function makeAction(name: string, key: Enum.KeyCode?, pad: Enum.KeyCode?, button: GuiButton?): InputAction
	local a = Instance.new("InputAction")
	a.Name = name
	a.Type = Enum.InputActionType.Bool
	if key then
		local b = Instance.new("InputBinding")
		b.Name = "KeyboardBinding"
		b.KeyCode = key
		b.Parent = a
	end
	if pad then
		local b = Instance.new("InputBinding")
		b.Name = "GamepadBinding"
		b.KeyCode = pad
		b.Parent = a
	end
	if button then
		local b = Instance.new("InputBinding")
		b.Name = "TouchBinding"
		b.UIButton = button
		b.Parent = a
	end
	a.Parent = context
	actions[name] = a
	return a
end

local function buildActions()
	local folder = ReplicatedStorage:FindFirstChild("Inputs")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Inputs"
		folder.Parent = ReplicatedStorage
	end
	context = Instance.new("InputContext")
	context.Name = "PlayContext"
	context.Priority = 2000
	context.Sink = false
	context.Parent = folder

	local attack = makeAction("Attack", Enum.KeyCode.MouseLeftButton, Enum.KeyCode.ButtonR2, touchButtons.Attack)
	-- right mouse / L2 is a second ability key (the hero carries no shield)
	-- right mouse turns the camera unless the player chooses it for the ability
	-- (Settings); gamepad L2 always casts
	local abilityRmb = makeAction("AbilityRmb", Enum.KeyCode.MouseRightButton, nil, nil)
	-- learned abilities (Soul Tree): R / L2 and T / L1
	local ability2 = makeAction("Ability2", Enum.KeyCode.R, Enum.KeyCode.ButtonL2, touchButtons.Ability2)
	local ability3 = makeAction("Ability3", Enum.KeyCode.T, Enum.KeyCode.ButtonL1, touchButtons.Ability3)
	local dodge = makeAction("Dodge", Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonX, touchButtons.Dodge)
	local ability = makeAction("Ability", Enum.KeyCode.Q, Enum.KeyCode.ButtonB, touchButtons.Ability)
	local use = makeAction("Interact", Enum.KeyCode.E, Enum.KeyCode.ButtonY, touchButtons.Interact)
	-- (no potion keys: potions are gone from the game)

	attack.Pressed:Connect(function()
		if mouseOverButton() then return end
		pressAttack()
	end)
	abilityRmb.Pressed:Connect(function()
		if player:GetAttribute("OptRmbAbility") ~= true or mouseOverButton() then return end
		guarded(function() pressAbility(1) end)()
	end)
	ability2.Pressed:Connect(guarded(function() pressAbility(2) end))
	ability3.Pressed:Connect(guarded(function() pressAbility(3) end))
	dodge.Pressed:Connect(guarded(pressDodge))
	ability.Pressed:Connect(guarded(function() pressAbility(1) end))
	use.Pressed:Connect(guarded(interact))


	-- held attack keeps swinging. What is under the cursor is asked last: it
	-- searches every screen, and only matters once a swing is due
	RunService.Heartbeat:Connect(function()
		if attack:GetState() == true and canAct() and os.clock() >= attackDueAt and not mouseOverButton() then
			tryAttack()
		end
		for verb, w in waiting do
			if os.clock() >= w.at then
				waiting[verb] = nil
				w.go()
			end
		end
	end)
end

-- ===== device-aware text ==================================================

-- what to call each verb on the player's current device
local NAMES = {
	[Enum.PreferredInput.KeyboardAndMouse] = { Interact = "E", Attack = "LMB", Ability = "Q / RMB", Dodge = "Shift", Potion = "1-5", Ability2 = "R", Ability3 = "T" },
	[Enum.PreferredInput.Gamepad] = { Interact = "Y", Attack = "R2", Ability = "B", Dodge = "X", Potion = "D-pad ↑", Ability2 = "L2", Ability3 = "L1" },
	[Enum.PreferredInput.Touch] = { Interact = "Use", Attack = "Strike", Ability = "Skill", Dodge = "Roll", Potion = "tap a potion" },
}

local function names()
	local n = NAMES[preferred()] or NAMES[Enum.PreferredInput.KeyboardAndMouse]
	if n == NAMES[Enum.PreferredInput.KeyboardAndMouse] then
		n = table.clone(n)
		n.Ability = player:GetAttribute("OptRmbAbility") == true and "Q / RMB" or "Q"
	end
	return n
end

-- rewrite "press E" / "[E]" hints written for keyboard players
local function keyHint(text: string): string
	if preferred() == Enum.PreferredInput.KeyboardAndMouse then return text end
	local n = names()
	local verb = preferred() == Enum.PreferredInput.Touch and "tap" or "press"
	text = text:gsub("%[E%]", "[" .. n.Interact .. "]")
	text = text:gsub("[Pp]ress E", verb .. " " .. n.Interact)
	return text
end

-- world signs (hub labels, shrine hints) keep their keyboard text in an
-- attribute and are rewritten whenever the device changes
local hinted: { [TextLabel]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local function rewriteLabel(lbl: TextLabel)
	local original = lbl:GetAttribute("KeyboardText")
	if original == nil then
		if not (lbl.Text:find("press E") or lbl.Text:find("Press E") or lbl.Text:find("%[E%]")) then return end
		original = lbl.Text
		lbl:SetAttribute("KeyboardText", original)
	end
	lbl.Text = keyHint(original :: string)
end

local function watchWorldLabels()
	local function consider(d: Instance)
		if d:IsA("TextLabel") and d:FindFirstAncestorWhichIsA("BillboardGui") then
			rewriteLabel(d)
			-- names, damage numbers and other signs without a key need no watching
			if d:GetAttribute("KeyboardText") == nil or hinted[d] then return end
			hinted[d] = true
			d:GetPropertyChangedSignal("Text"):Connect(function()
				-- the server changed it: take the new text as the keyboard one
				local kb = d:GetAttribute("KeyboardText")
				if kb ~= nil and d.Text ~= keyHint(kb :: string) then
					d:SetAttribute("KeyboardText", nil)
					rewriteLabel(d)
				end
			end)
		end
	end
	for _, d in workspace:GetDescendants() do consider(d) end
	workspace.DescendantAdded:Connect(consider)
end

-- A full-screen menu is open (Hub, hero pick, gear, shop, boon pick, run end,
-- skill tree...). Touch controls would sit on top of it and you can't walk
-- while one is up, so they hide. Overlays are found by shape, not by name:
-- any visible, mostly opaque frame covering the whole screen.
local NOT_MENUS = { HUD = true, HitFlash = true, Toasts = true }
local function menuOpen(): boolean
	local pg = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not pg then return false end
	-- nothing to press during the opening film but its own Skip
	if pg:FindFirstChild("IntroGui") then return true end
	local main = pg:FindFirstChild("RogueUI")
	if main then
		for _, c in main:GetChildren() do
			if c:IsA("GuiObject") and c.Visible and not NOT_MENUS[c.Name]
				and c.Size.X.Scale >= 1 and c.Size.Y.Scale >= 1 and c.BackgroundTransparency < 0.5 then
				return true
			end
		end
	end
	for _, name in { "SoulTreeGui", "StoreGui" } do
		local g = pg:FindFirstChild(name)
		if g and (g :: ScreenGui).Enabled then return true end
	end
	return UIKit.anyOpen()
end

-- In first person Roblox locks the mouse to the screen centre. A visible
-- Modal button frees it, so menus (boon picks, shops...) stay clickable when
-- you're zoomed all the way in.
local freeMouse: TextButton? = nil
local function mouseFreer(): TextButton
	if freeMouse and freeMouse.Parent then return freeMouse end
	local g = Instance.new("ScreenGui")
	g.Name = "MouseFree"
	g.ResetOnSpawn = false
	g.DisplayOrder = -10
	local b = Instance.new("TextButton")
	b.Name = "Modal"
	b.Text = ""
	b.BackgroundTransparency = 1
	b.Size = UDim2.fromOffset(0, 0)
	b.Modal = true
	b.Visible = false
	b.Parent = g
	g.Parent = player:WaitForChild("PlayerGui")
	freeMouse = b
	return b
end

local lastMenu: boolean? = nil
local function refreshMenuState()
	local isTouch = preferred() == Enum.PreferredInput.Touch
	local menu = menuOpen()
	menuUp = menu
	touchGui.Enabled = isTouch and not menu
	local fm = mouseFreer()
	if fm.Visible ~= menu then
		fm.Visible = menu
		if menu then
			UserInputService.MouseIconEnabled = true
			-- the camera re-locks the mouse every frame in first person: undo it
			-- right after the camera has run, for as long as the menu is up
			RunService:BindToRenderStep("FreeMouse", Enum.RenderPriority.Camera.Value + 1, function()
				if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
					UserInputService.MouseBehavior = Enum.MouseBehavior.Default
				end
			end)
		else
			pcall(function() RunService:UnbindFromRenderStep("FreeMouse") end)
		end
	end
	if menu ~= lastMenu then
		lastMenu = menu
		-- Roblox's own thumbstick and jump button
		pcall(function() GuiService.TouchControlsEnabled = not menu end)
	end
end

local function refreshDevice()
	refreshMenuState()
	if preferred() ~= Enum.PreferredInput.Touch and unlockTouch then unlockTouch() end
	for d in hinted do
		if d:GetAttribute("KeyboardText") ~= nil then rewriteLabel(d) end
	end
	if ctx.onDeviceChanged then ctx.onDeviceChanged() end
end

-- ===== Init ===============================================================

function InputController:Init(c)
	ctx = c
	ctx.keyHint = keyHint
	ctx.controlNames = names
	ctx.usePotion = usePotion
	ctx.pressSlot = pressSlot
	ctx.preferredInput = preferred

	buildTouchGui()
	buildActions()
	watchWorldLabels()
	refreshDevice()
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refreshDevice)
	task.spawn(function()
		while true do
			task.wait(0.2)
			refreshMenuState()
		end
	end)

	-- touch buttons show combat only in a run, and their cooldowns. This runs
	-- every frame, on phones: write only what changed
	local shown: { [string]: boolean } = {}
	local function show(name: string, on: boolean)
		if shown[name] == on then return end
		shown[name] = on
		touchButtons[name].Visible = on
	end
	local filled: { [string]: number } = {}
	local function shade(name: string, left: number, total: number)
		-- in steps smaller than a pixel of the button
		local frac = left > 0 and math.ceil(math.clamp(left / total, 0, 1) * 128) / 128 or 0
		if filled[name] == frac then return end
		filled[name] = frac
		cooldownFills[name].Size = UDim2.fromScale(1, frac)
	end
	local rollText = "Roll"
	local hungry = false
	RunService.RenderStepped:Connect(function()
		if not touchGui.Enabled then return end
		local inRun = ctx.state.inRun == true
		show("Attack", inRun)
		show("Dodge", inRun)
		show("Ability", inRun)
		local known = ctx.extraKnown
		for slot = 2, 3 do
			local name = slot == 2 and "Ability2" or "Ability3"
			show(name, inRun and known ~= nil and known[slot] == true)
			if ctx.slotRemaining then
				local r, t = ctx.slotRemaining(slot)
				shade(name, r, t)
			end
		end
		local dr = (ctx.dodgeReadyAt or 0) - os.clock()
		shade("Dodge", dr, dr > 0 and rollCooldown() or 1)
		local text = dr > 0.05 and ("%.1f"):format(dr) or "Roll"
		if text ~= rollText then
			rollText = text
			touchButtons.Dodge.Text = text
		end
		local ar, at = 0, 1
		if ctx.abilityRemaining then ar, at = ctx.abilityRemaining() end
		shade("Ability", ar, at)
		-- the Hollow is full: the skill lets it out (HudUI)
		local full = ctx.hungerFull == true
		if full ~= hungry then
			hungry = full
			touchButtons.Ability.Text = full and "Let go" or "Skill"
			touchButtons.Ability.TextColor3 = full and Color3.fromRGB(226, 178, 255) or INK
			touchButtons.Ability.BackgroundColor3 = full and Color3.fromRGB(84, 44, 130) or PANEL
		end
	end)
end

return InputController
