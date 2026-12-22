-- Studio tool (not part of the game): shrinks the shine (roughness) and metal
-- maps of a hero body. The avatar generator makes them up to 4096 px, though
-- the colour beside them is 512 or 1024 and nobody can see the difference; all
-- 18 bodies together held about 13 times more shine and metal than colour. A
-- metal map that is black all over is taken off, which looks the same.
-- What each part had before is kept in ServerStorage.HeroMapsBackup.
--   print(require(thisModule).run(model, os.clock() + 200))   -- uploads private images
-- Safe to run again: parts that are done are skipped.
-- AFTERWARDS run `mend`: Studio joins the maps of a part into one "texture pack"
-- and uploads that by itself, but Roblox refuses packs that come too fast, and
-- a part without one can show no texture in the game. `mend` finds the parts
-- without a pack and sends them again, slowly, until none are left.
local AssetService = game:GetService("AssetService")
local HttpService = game:GetService("HttpService")

local BIG = { UpperTorso = true, LowerTorso = true, Head = true }
local NO_METAL = 3 -- of 255, on average

local function backup(model: any): any
	local folder = game.ServerStorage:FindFirstChild("HeroMapsBackup")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "HeroMapsBackup"
		folder.Parent = game.ServerStorage
	end
	local v = folder:FindFirstChild(model.Name)
	if not v then
		v = Instance.new("StringValue")
		v.Name = model.Name
		v.Value = "{}"
		v.Parent = folder
	end
	return v
end

-- half the size at a time, so every pixel of the big one counts
local function shrink(from: any, px: number): any
	while from.Size.X > px do
		local half = from.Size / 2
		local img = AssetService:CreateEditableImage({ Size = half })
		img:DrawImageTransformed(half / 2, Vector2.new(0.5, 0.5), 0, from, { CombineType = Enum.ImageCombineType.Overwrite })
		from:Destroy()
		from = img
	end
	return from
end
local function mean(img: any): number
	local s = img.Size
	local buf = img:ReadPixelsBuffer(Vector2.zero, s)
	local sum, n = 0, s.X * s.Y
	for i = 0, n - 1 do sum += buffer.readu8(buf, i * 4) end
	return sum / n
end
local function upload(img: any, name: string): any
	-- Roblox takes about 60 uploads a minute, and says so with "RateLimited"
	for try = 1, 12 do
		local ok, res = pcall(function()
			return AssetService:CreatePlatformContentAsync(img, Enum.AssetType.Image, { Name = name })
		end)
		if ok then return res end
		local slow = tostring(type(res) == "table" and tostring(res.Code) .. tostring(res.Message) or res):find("RateLimited") ~= nil
		local wait = slow and 12 + math.random() * 6 or (type(res) == "table" and res.RetryAfter)
		if try == 12 or not (slow or type(res) == "table" and (res.Retryable or wait)) then
			error(type(res) == "table" and tostring(res.Code) .. " " .. tostring(res.Message) or tostring(res), 0)
		end
		task.wait(wait or 4)
	end
	return nil
end

local tool = {}
function tool.run(model: any, stopAt: number): string
	local store = backup(model)
	local old = HttpService:JSONDecode(store.Value)
	-- the open hand and the fist share their maps
	local users: { [string]: { any } } = {}
	local jobs = {}
	for _, p in model:GetChildren() do
		local sa = p:IsA("MeshPart") and p:FindFirstChildOfClass("SurfaceAppearance")
		if not sa then continue end
		old[p.Name] = old[p.Name] or {}
		for _, map in { "RoughnessMap", "MetalnessMap" } do
			local id = sa[map]
			if id == "" or old[p.Name][map] then continue end
			if not users[id] then
				users[id] = {}
				table.insert(jobs, { id = id, map = map, px = BIG[p.Name] and 512 or 256, name = p.Name })
			end
			table.insert(users[id], { sa = sa, part = p.Name })
		end
	end
	local nextJob, busy, made, bare, failed = 0, 0, 0, 0, {}
	for _ = 1, 4 do
		busy += 1
		task.spawn(function()
			while nextJob < #jobs and os.clock() < stopAt do
				nextJob += 1
				local j = jobs[nextJob]
				local ok, err = pcall(function()
					local img = shrink(AssetService:CreateEditableImageAsync(Content.fromUri(j.id)), j.px)
					local content = nil
					if j.map == "MetalnessMap" and mean(img) < NO_METAL then
						bare += 1
					else
						content = upload(img, ("Duskfall %s %s %s"):format(model.Name, j.name, j.map == "MetalnessMap" and "metal" or "shine"))
						made += 1
					end
					img:Destroy()
					for _, u in users[j.id] do
						old[u.part][j.map] = j.id
						if content then u.sa[j.map .. "Content"] = content else u.sa[j.map] = "" end
					end
				end)
				if not ok then table.insert(failed, j.name .. " " .. j.map .. ": " .. tostring(err)) end
				task.wait()
			end
			busy -= 1
		end)
	end
	while busy > 0 do task.wait(0.1) end
	store.Value = HttpService:JSONEncode(old)
	return ("%s: %d of %d, %d made, %d taken off%s"):format(model.Name, made + bare, #jobs, made, bare, #failed > 0 and "; FAILED " .. table.concat(failed, " | ") or "")
end
-- the pack Studio made for a surface, or nil (scripts can't read the property,
-- but it is there when the surface is written to a file)
local SerializationService = game:GetService("SerializationService")
function tool.pack(sa: any): string?
	local s = buffer.tostring(SerializationService:SerializeInstancesAsync({ sa }))
	local from = s:find("TexturePackContent", 1, true)
	if not from then return nil end
	return s:sub(from, s:find("PRNT", from, true) or #s):match("rbxassetid://%d+")
end
function tool.missing(root: any): { any }
	local list = {}
	for _, d in root:GetDescendants() do
		if d:IsA("SurfaceAppearance") and d.ColorMap ~= "" and not tool.pack(d) then table.insert(list, d) end
	end
	return list
end
function tool.mend(root: any, stopAt: number, report: ((string) -> ())?): string
	local pause = 1.5
	local left = tool.missing(root)
	while #left > 0 and os.clock() < stopAt do
		for i, sa in left do
			if os.clock() > stopAt then break end
			local shine = sa.RoughnessMap
			sa.RoughnessMap = ""
			sa.RoughnessMap = shine
			task.wait(pause)
			if report and i % 10 == 0 then report(("%d of %d sent"):format(i, #left)) end
		end
		task.wait(8)
		left = tool.missing(root)
		pause = math.min(pause + 1, 5)
		if report then report(#left .. " left") end
	end
	return #left .. " without a pack"
end
-- put the maps from before back on
function tool.undo(model: any)
	local store = backup(model)
	for part, maps in HttpService:JSONDecode(store.Value) do
		local sa = model[part]:FindFirstChildOfClass("SurfaceAppearance")
		for map, id in maps do sa[map] = id end
	end
	store.Value = "{}"
end
return tool
