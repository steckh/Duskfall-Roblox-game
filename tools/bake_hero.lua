-- Studio tool (not part of the game): turns a rigged R15 character model, for
-- example one from the avatar generator, into ReplicatedStorage.Assets.Heroes.<id>
-- for Client/HeroBody. The generated rigs rest with their arms held out; the
-- joints are rebuilt here so that at rest the arms hang down, like a Roblox
-- character's, and the game's animations fit.
--   require(thisModule).bake(model, "Warrior", 5.7)   -- feet to crown, in studs
-- and with a fourth argument "People" for the people of the castle (Server/CastleFolk).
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

-- Turning the arms down opens the seams at the shoulders and elbows, for the
-- parts are separate meshes. Each arm is set to turn about the top of its seam,
-- and a dark ball the size of the limb sits inside every joint, so an open seam
-- reads as a fold. Safe to run again on a finished body.
local function close(body: any)
	for _, p in body:GetChildren() do if p.Name == "Fold" then p:Destroy() end end
	local cloth = body.UpperTorso:FindFirstChildOfClass("SurfaceAppearance")
	local shade = cloth and cloth.AlphaMode == Enum.AlphaMode.TintMask and cloth.Color or Color3.fromRGB(70, 62, 58)
	local function fold(to: any, at: Vector3, across: number)
		local b = Instance.new("Part")
		b.Name, b.Shape, b.Size = "Fold", Enum.PartType.Ball, Vector3.one * across
		b.Material, b.Color = Enum.Material.Fabric, shade:Lerp(Color3.new(), 0.5)
		b.CanCollide, b.CanQuery, b.CanTouch, b.Massless, b.CastShadow = false, false, false, true, false
		b.CFrame = to.CFrame * CFrame.new(at)
		local w = Instance.new("Weld")
		w.Part0, w.Part1, w.C0, w.Parent = to, b, CFrame.new(at), b
		b.Parent = body
	end
	local hips = body.LowerTorso
	local waist = hips.WaistRigAttachment.Position
	for _, x in { -0.13, 0, 0.13 } do
		fold(hips, waist + Vector3.new(x * hips.Size.X, 0, 0), math.min(hips.Size.X, hips.Size.Z, body.UpperTorso.Size.Z) * 0.5)
	end
	for _, s in { "Left", "Right" } do
		local arm, fore = body[s .. "UpperArm"], body[s .. "LowerArm"]
		local joint = arm[s .. "Shoulder"]
		local made = joint:GetAttribute("Made") or joint.C0
		joint:SetAttribute("Made", made)
		local down = arm.Upright.CFrame:Inverse()
		local from, to = arm[s .. "ShoulderRigAttachment"].Position, arm[s .. "ElbowRigAttachment"].Position
		local d = (to - from).Unit
		local top = (Vector3.yAxis - d * d.Y).Unit * math.min(arm.Size.Y, arm.Size.Z) * 0.55
		joint.C0 = CFrame.new(top - down * top) * CFrame.new((s == "Left" and 1 or -1) * 0.04, 0, 0) * made
		fold(arm, from - d * 0.04 - top * 0.12, arm.Size.Z * 0.68)
		fold(fore, fore[s .. "ElbowRigAttachment"].Position, fore.Size.Z * 0.42)
		local shin = body[s .. "LowerLeg"]
		fold(shin, shin[s .. "KneeRigAttachment"].Position, math.min(shin.Size.X * 0.6, shin.Size.Z * 0.6, 0.36))
	end
end

return { close = close, bake = function(from: Model, id: string, height: number, folder: string?): string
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
	close(out)
	for _, d in out:GetDescendants() do if d:IsA("BasePart") then d.Anchored = false end end
	tmp:Destroy()

	local assets = game:GetService("ReplicatedStorage").Assets
	local heroes = assets:FindFirstChild(folder or "Heroes") or Instance.new("Folder")
	heroes.Name, heroes.Parent = folder or "Heroes", assets
	local old = heroes:FindFirstChild(id)
	if old then old:Destroy() end
	out.Parent = heroes
	return ("%s: feet at %.2f"):format(id, out:GetAttribute("Feet"))
end }
