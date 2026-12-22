-- Studio tool (not part of the game): turns a rigged R15 character model, for
-- example one from the avatar generator, into ReplicatedStorage.Assets.Heroes.<id>
-- for Client/HeroBody. The generated rigs rest with their arms held out; the
-- joints are rebuilt here so that at rest the arms hang down, like a Roblox
-- character's, and the game's animations fit.
--   require(thisModule)(model, "Warrior", 5.7)   -- feet to crown, in studs
local JOINTS = {
	{ "LowerTorso", "HumanoidRootPart", "Root" }, { "UpperTorso", "LowerTorso", "Waist" }, { "Head", "UpperTorso", "Neck" },
	{ "RightUpperArm", "UpperTorso", "RightShoulder" }, { "RightLowerArm", "RightUpperArm", "RightElbow" }, { "RightHand", "RightLowerArm", "RightWrist" },
	{ "LeftUpperArm", "UpperTorso", "LeftShoulder" }, { "LeftLowerArm", "LeftUpperArm", "LeftElbow" }, { "LeftHand", "LeftLowerArm", "LeftWrist" },
	{ "RightUpperLeg", "LowerTorso", "RightHip" }, { "RightLowerLeg", "RightUpperLeg", "RightKnee" }, { "RightFoot", "RightLowerLeg", "RightAnkle" },
	{ "LeftUpperLeg", "LowerTorso", "LeftHip" }, { "LeftLowerLeg", "LeftUpperLeg", "LeftKnee" }, { "LeftFoot", "LeftLowerLeg", "LeftAnkle" },
}

-- the pose the model was made in, from its rig attachments
local function rest(m: any)
	m.HumanoidRootPart.CFrame = CFrame.new()
	for _, j in JOINTS do
		local n = j[3] .. "RigAttachment"
		m[j[1]].CFrame = m[j[2]].CFrame * m[j[2]][n].CFrame * m[j[1]][n].CFrame:Inverse()
	end
end
local function feet(m: any): number
	return math.min(m.LeftFoot.Position.Y - m.LeftFoot.Size.Y / 2, m.RightFoot.Position.Y - m.RightFoot.Size.Y / 2)
end

return function(from: Model, id: string, height: number): string
	local tmp: any = from:Clone()
	for _, d in tmp:GetDescendants() do if d:IsA("BasePart") then d.Anchored = true end end
	rest(tmp)
	local tall = tmp.Head.Position.Y + tmp.Head.Size.Y / 2 - feet(tmp)
	tmp:ScaleTo(tmp:GetScale() * height / tall)
	rest(tmp)

	local out: any = Instance.new("Model")
	out.Name = id
	for _, p in tmp:GetChildren() do
		if not p:IsA("BasePart") then continue end
		local c = p:Clone()
		for _, d in c:GetChildren() do
			if not d:IsA("SurfaceAppearance") and not (d:IsA("Attachment") and d.Name:find("RigAttachment")) then d:Destroy() end
		end
		c.CanCollide, c.CanQuery, c.CanTouch, c.Massless = false, false, false, true
		if c.Name == "HumanoidRootPart" then c.Transparency = 1 end
		c.Parent = out
	end
	out.PrimaryPart = out.HumanoidRootPart
	out:SetAttribute("Feet", feet(tmp))

	-- turn[part]: from the part's own frame to one in which the limb hangs down
	local turn: { [string]: CFrame } = {}
	for _, s in { "Left", "Right" } do
		local want = CFrame.Angles(0, 0, math.rad(s == "Left" and -7 or 7)):VectorToWorldSpace(-Vector3.yAxis)
		local function hang(part: any, a: string, b: string): CFrame
			local d = (part[s .. b .. "RigAttachment"].Position - part[s .. a .. "RigAttachment"].Position).Unit
			local axis = d:Cross(want)
			if axis.Magnitude < 1e-4 then return CFrame.new() end
			return CFrame.fromAxisAngle(axis.Unit, math.acos(math.clamp(d:Dot(want), -1, 1)))
		end
		turn[s .. "UpperArm"] = hang(out[s .. "UpperArm"], "Shoulder", "Elbow")
		turn[s .. "LowerArm"] = hang(out[s .. "LowerArm"], "Elbow", "Wrist")
		turn[s .. "Hand"] = turn[s .. "LowerArm"]
	end
	for _, j in JOINTS do
		local child, parent, n = out[j[1]], out[j[2]], j[3] .. "RigAttachment"
		local m = Instance.new("Motor6D")
		m.Name, m.Part0, m.Part1 = j[3], parent, child
		m.C0 = parent[n].CFrame * (turn[ j[2] ] or CFrame.new()):Inverse()
		m.C1 = child[n].CFrame * (turn[ j[1] ] or CFrame.new()):Inverse()
		child.CFrame = parent.CFrame * m.C0 * m.C1:Inverse()
		m.Parent = child
	end
	for n, k in turn do
		local a = Instance.new("Attachment")
		a.Name, a.CFrame, a.Parent = "Upright", k:Inverse(), out[n]
	end
	for _, d in out:GetDescendants() do if d:IsA("BasePart") then d.Anchored = false end end
	tmp:Destroy()

	local assets = game:GetService("ReplicatedStorage").Assets
	local heroes = assets:FindFirstChild("Heroes") or Instance.new("Folder")
	heroes.Name, heroes.Parent = "Heroes", assets
	local old = heroes:FindFirstChild(id)
	if old then old:Destroy() end
	out.Parent = heroes
	return ("%s: feet at %.2f"):format(id, out:GetAttribute("Feet"))
end
