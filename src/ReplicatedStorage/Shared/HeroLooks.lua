--!strict
-- HeroLooks
-- How a hero looks beyond their class: a male or female body and the colour of
-- their outfit. Free for everyone and only for show. Roblox does not tell a
-- game a player's gender, so the player picks. Saved per hero as
-- profile.HeroLook[classId] = { Body, Dye }; carried on the character as the
-- HeroLook attribute, "F:Crimson", which every client draws (HeroBody).

local rgb = Color3.fromRGB

local HeroLooks = {}

export type Look = { Body: string, Dye: string }

HeroLooks.BODIES = { { "M", "Male" }, { "F", "Female" } }

-- "Own" is the colour the outfit was made in
HeroLooks.DYES = {
	{ Id = "Own", Name = "Original" },
	{ Id = "Black", Name = "Midnight Black", Color = rgb(38, 37, 44) },
	{ Id = "White", Name = "Ivory White", Color = rgb(236, 230, 218) },
	{ Id = "Grey", Name = "Ash Grey", Color = rgb(122, 124, 132) },
	{ Id = "Crimson", Name = "Crimson", Color = rgb(160, 32, 40) },
	{ Id = "Orange", Name = "Ember Orange", Color = rgb(206, 98, 34) },
	{ Id = "Gold", Name = "Old Gold", Color = rgb(206, 158, 62) },
	{ Id = "Green", Name = "Forest Green", Color = rgb(50, 110, 58) },
	{ Id = "Teal", Name = "Deep Teal", Color = rgb(30, 122, 126) },
	{ Id = "Blue", Name = "Royal Blue", Color = rgb(44, 82, 184) },
	{ Id = "Purple", Name = "Arcane Purple", Color = rgb(108, 56, 172) },
	{ Id = "Pink", Name = "Rose", Color = rgb(206, 96, 142) },
	{ Id = "Brown", Name = "Leather Brown", Color = rgb(104, 70, 44) },
}

local dyeById: { [string]: any } = {}
for _, d in HeroLooks.DYES do dyeById[d.Id] = d end

function HeroLooks.dye(id: any): any
	return dyeById[id]
end

-- anything (a save, a remote) into a look that exists
function HeroLooks.clean(raw: any): Look
	local t = type(raw) == "table" and raw or {}
	return { Body = t.Body == "F" and "F" or "M", Dye = dyeById[t.Dye] and t.Dye or "Own" }
end

function HeroLooks.of(profile: any, classId: string): Look
	local all = profile and profile.HeroLook
	return HeroLooks.clean(type(all) == "table" and all[classId] or nil)
end

function HeroLooks.encode(look: any): string
	local l = HeroLooks.clean(look)
	return l.Body .. ":" .. l.Dye
end

function HeroLooks.decode(text: any): Look
	local body, dye = nil, nil
	if type(text) == "string" then body, dye = text:match("^(%a):(%a+)$") end
	return HeroLooks.clean({ Body = body, Dye = dye })
end

return HeroLooks
