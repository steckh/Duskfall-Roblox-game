-- Turns the purple in a generated prop's picture into another colour and leaves
-- the rest (wax, flame, stone) as it was painted. Run it in Studio's Edit mode;
-- the new picture is uploaded and put on the part.
--   repaint(part, Color3.fromRGB(196, 148, 72), 1.45)
local AssetService = game:GetService("AssetService")

return function(part: MeshPart, to: Color3, bright: number?): string
	local img = AssetService:CreateEditableImageAsync(Content.fromUri(part.TextureID))
	local size = img.Size
	local px = img:ReadPixelsBuffer(Vector2.zero, size)
	local th, ts, tv = to:ToHSV()
	local changed = 0
	for i = 0, size.X * size.Y - 1 do
		local o = i * 4
		local c = Color3.fromRGB(buffer.readu8(px, o), buffer.readu8(px, o + 1), buffer.readu8(px, o + 2))
		local h, s, v = c:ToHSV()
		-- how purple: full from blue-violet to magenta, fading out toward red and grey
		local w = math.clamp((h - 0.52) / 0.06, 0, 1) * math.clamp((0.97 - h) / 0.05, 0, 1) * math.clamp((s - 0.08) / 0.15, 0, 1)
		if w > 0 then
			changed += 1
			local n = c:Lerp(Color3.fromHSV(th, ts, math.clamp(v * (bright or 1) * tv / 0.7, 0, 1)), w)
			buffer.writeu8(px, o, math.round(n.R * 255))
			buffer.writeu8(px, o + 1, math.round(n.G * 255))
			buffer.writeu8(px, o + 2, math.round(n.B * 255))
		end
		if i % 60000 == 0 then task.wait() end
	end
	img:WritePixelsBuffer(Vector2.zero, size, px)
	-- kept as a private asset of the game, like the heroes' dyed cloth
	local ok, content = pcall(function()
		return AssetService:CreatePlatformContentAsync(img, Enum.AssetType.Image, { Name = "Duskfall repaint" })
	end)
	img:Destroy()
	assert(ok, "upload failed: " .. tostring(content))
	part.TextureContent = content
	return ("%s: %d%% repainted, %s"):format(part:GetFullName(), changed * 100 // (size.X * size.Y), tostring(part.TextureContent.Uri))
end
