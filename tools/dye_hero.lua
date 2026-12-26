-- Studio tool (not part of the game): makes a hero body's outfit colourable.
-- For every part of the model it finds the cloth in the colour texture, turns it
-- into shades of grey and marks it in the alpha channel, so that
-- SurfaceAppearance.Color (AlphaMode TintMask) colours the cloth and nothing
-- else. The result is also far smaller than the generated 4096 px textures.
--   local dye = require(thisModule)
--   dye.preview(model, "Mage")   -- on the model only, nothing uploaded
--   dye.upload(model)            -- uploads what preview made, as private images
-- See Client/HeroBody and Shared/HeroLooks for the game's side.
local AssetService = game:GetService("AssetService")

local function near(x: number, lo: number, hi: number, soft: number): number
	return math.clamp(math.min((x - lo) / soft + 1, (hi - x) / soft + 1), 0, 1)
end

-- how much a pixel is cloth: hue 0-360, saturation and value 0-1
local RULES: { [string]: (number, number, number, string, number?, number?) -> number } = {}
local function hue(lo: number, hi: number, sat: number)
	return function(h: number, s: number, v: number)
		return near(h, lo, hi, 14) * near(s, sat, 1, 0.08) * near(v, 0.05, 1, 0.03)
	end
end
RULES.blue = hue(180, 262, 0.2)
RULES.green = hue(58, 165, 0.14)
RULES.teal = hue(150, 215, 0.18)
RULES.purple = hue(235, 325, 0.14)
RULES.yellow = hue(36, 62, 0.35)
RULES.pale = function(_, s, v) return near(s, 0, 0.17, 0.07) * near(v, 0.3, 1, 0.08) end
RULES.grey = function(_, s, v) return near(s, 0, 0.17, 0.07) * near(v, 0.1, 1, 0.05) end
RULES.dark = function(_, s, v, part)
	if part == "Head" or part:find("Hand") then return near(v, 0, 0.16, 0.05) end
	return near(v, 0, 0.3, 0.08) * near(s, 0, 0.6, 0.1)
end
RULES.red = function(h, s, v) return math.max(near(h, 0, 13, 6), near(h, 340, 360, 8)) * near(s, 0.62, 1, 0.08) * near(v, 0.06, 0.8, 0.04) end
-- brown cloth and hide on someone whose skin and hair have the same hue
RULES.brown = function(h, s, v, part)
	if part == "Head" or part:find("Hand") then return 0 end
	return near(h, 0, 48, 8) * near(s, 0.18, 1, 0.06) * near(v, 0.06, 0.5, 0.06)
end

local made: { [any]: { { part: any, image: any } } } = {}

local dye = {}

-- where on a part's texture the triangles lie whose middle passes `test` (given
-- in the part's own space, -0.5 to 0.5 along each side): a scarf and a coat can
-- be the same grey. Returns a function of the pixel, for a rule of your own:
--   local scarf = dye.region(body.UpperTorso, function(p) return p.Y > 0.3 end)
function dye.region(part: any, test: (Vector3) -> boolean): (number, number) -> boolean
	local N = 256
	local map = buffer.create(N * N)
	local mesh = AssetService:CreateEditableMeshAsync(part.MeshContent)
	local lo, hi = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, v in mesh:GetVertices() do
		local at = mesh:GetPosition(v)
		lo, hi = lo:Min(at), hi:Max(at)
	end
	local mid, size = (lo + hi) / 2, hi - lo
	for n, f in mesh:GetFaces() do
		local v, uv = mesh:GetFaceVertices(f), mesh:GetFaceUVs(f)
		local at = ((mesh:GetPosition(v[1]) + mesh:GetPosition(v[2]) + mesh:GetPosition(v[3])) / 3 - mid) / size
		if not test(at) then continue end
		local a, b, c = mesh:GetUV(uv[1]), mesh:GetUV(uv[2]), mesh:GetUV(uv[3])
		if not a or not b or not c then continue end
		local steps = math.clamp(math.ceil(math.max((b - a).Magnitude, (c - a).Magnitude, (c - b).Magnitude) * N * 2), 1, 200)
		for i = 0, steps do
			for j = 0, steps - i do
				local p = a + (b - a) * (i / steps) + (c - a) * (j / steps)
				buffer.writeu8(map, math.clamp(math.floor(p.Y * N), 0, N - 1) * N + math.clamp(math.floor(p.X * N), 0, N - 1), 1)
			end
		end
		if n % 2000 == 0 then task.wait() end
	end
	mesh:Destroy()
	return function(x, y) return buffer.readu8(map, math.min(N - 1, math.floor(y * N)) * N + math.min(N - 1, math.floor(x * N))) == 1 end
end

function dye.preview(model: any, rule: any, big: number?): string
	local pick = type(rule) == "function" and rule or RULES[rule]
	local work, sum, weight = {}, { 0, 0, 0 }, 0
	for _, p in model:GetChildren() do
		local sa = p:IsA("MeshPart") and p:FindFirstChildOfClass("SurfaceAppearance")
		if not sa then continue end
		-- the texture it was made with, so this can be run again
		local source = sa:GetAttribute("Source") or sa.ColorMap
		sa:SetAttribute("Source", source)
		local from = AssetService:CreateEditableImageAsync(Content.fromUri(source))
		local px = (p.Name == "UpperTorso" or p.Name == "LowerTorso" or p.Name == "Head") and (big or 1024) or 512
		local size = Vector2.new(px, px)
		local img = AssetService:CreateEditableImage({ Size = size })
		img:DrawImageTransformed(size / 2, size / from.Size, 0, from, { CombineType = Enum.ImageCombineType.Overwrite })
		from:Destroy()
		local buf = img:ReadPixelsBuffer(Vector2.zero, size)
		local mask = buffer.create(px * px)
		local cover = 0
		for i = 0, px * px - 1 do
			local o = i * 4
			local r, g, b = buffer.readu8(buf, o) / 255, buffer.readu8(buf, o + 1) / 255, buffer.readu8(buf, o + 2) / 255
			local hi, lo = math.max(r, g, b), math.min(r, g, b)
			local d = hi - lo
			local h = 0
			if d > 0 then
				h = (hi == r and ((g - b) / d) % 6 or (hi == g and (b - r) / d + 2 or (r - g) / d + 4)) * 60
			end
			local w = pick(h, hi > 0 and d / hi or 0, hi, p.Name, (i % px + 0.5) / px, (i // px + 0.5) / px)
			if w > 0 then
				buffer.writeu8(mask, i, w * 255)
				cover += w
				sum[1] += r * w; sum[2] += g * w; sum[3] += b * w
				weight += w
			end
			if i % 262144 == 262143 then task.wait() end
		end
		table.insert(work, { part = p, sa = sa, img = img, buf = buf, mask = mask, px = px, cover = cover / (px * px) })
	end
	if weight < 1 then return model.Name .. ": no cloth found" end
	local mean = { sum[1] / weight, sum[2] / weight, sum[3] / weight }
	local lum = 0.3 * mean[1] + 0.59 * mean[2] + 0.11 * mean[3]
	local k = math.max(0.62, mean[1], mean[2], mean[3])
	local own = Color3.new(mean[1] / k, mean[2] / k, mean[3] / k)
	local notes = {}
	made[model] = {}
	for _, j in work do
		for i = 0, j.px * j.px - 1 do
			local o = i * 4
			local w = buffer.readu8(j.mask, i) / 255
			if w > 0 then
				local r, g, b = buffer.readu8(j.buf, o), buffer.readu8(j.buf, o + 1), buffer.readu8(j.buf, o + 2)
				local v = math.min(255, (0.3 * r + 0.59 * g + 0.11 * b) / lum * k)
				buffer.writeu8(j.buf, o, r + (v - r) * w)
				buffer.writeu8(j.buf, o + 1, g + (v - g) * w)
				buffer.writeu8(j.buf, o + 2, b + (v - b) * w)
			end
			buffer.writeu8(j.buf, o + 3, w * 255)
			if i % 262144 == 262143 then task.wait() end
		end
		j.img:WritePixelsBuffer(Vector2.zero, Vector2.new(j.px, j.px), j.buf)
		j.sa.ColorMapContent = Content.fromObject(j.img)
		j.sa.AlphaMode = Enum.AlphaMode.TintMask
		j.sa.Color = own
		table.insert(made[model], { part = j.part, image = j.img })
		table.insert(notes, ("%s %d%%"):format(j.part.Name, j.cover * 100))
	end
	return ("%s: cloth %s; %s"):format(model.Name, own:ToHex(), table.concat(notes, ", "))
end

function dye.upload(model: any): string
	local n = 0
	for _, m in made[model] or {} do
		local sa = m.part:FindFirstChildOfClass("SurfaceAppearance")
		local content
		for try = 1, 4 do
			local ok, res = pcall(function()
				return AssetService:CreatePlatformContentAsync(m.image, Enum.AssetType.Image,
					{ Name = ("Duskfall hero %s %s"):format(model.Name, m.part.Name) })
			end)
			if ok then content = res break end
			local wait = type(res) == "table" and res.RetryAfter
			if try == 4 or not (type(res) == "table" and (res.Retryable or wait)) then
				return ("%s: stopped at %s after %d: %s"):format(model.Name, m.part.Name, n, type(res) == "table" and tostring(res.Code) .. " " .. tostring(res.Message) or tostring(res))
			end
			task.wait(wait or 4)
		end
		sa.ColorMapContent = content
		m.image:Destroy()
		n += 1
	end
	made[model] = nil
	return ("%s: %d images"):format(model.Name, n)
end

return dye
