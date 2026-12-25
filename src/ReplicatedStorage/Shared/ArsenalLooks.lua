--!strict
-- ArsenalLooks
-- What the weapons of Shared/Arsenal look like: more shapes for the builders
-- of Shared/WeaponModels, and one look for each weapon. WeaponModels calls this
-- with its kit and takes both in. The axes, the grip and the fractions are the
-- ones described at the top of WeaponModels.

return function(kit: any): any
	local add, rod, seg, spike, fang = kit.add, kit.rod, kit.seg, kit.spike, kit.fang
	local ball, diamond, arc, strip, rz = kit.ball, kit.diamond, kit.arc, kit.strip, kit.rz

	local rgb = Color3.fromRGB
	local v3 = Vector3.new
	local rad = math.rad
	local MAT = Enum.Material
	local NEON, METAL, WOODEN, CLOTH, SMOOTH = MAT.Neon, MAT.Metal, MAT.Wood, MAT.Fabric, MAT.SmoothPlastic
	local CYL, ROUND = Enum.PartType.Cylinder, Enum.PartType.Ball
	local X, Y, Z = Vector3.xAxis, Vector3.yAxis, Vector3.zAxis
	local at = CFrame.new

	local IRON, BRIGHT = rgb(72, 74, 84), rgb(214, 220, 232)
	local DARK, GOLD, BRASS = rgb(38, 36, 46), rgb(232, 186, 84), rgb(178, 134, 70)
	local ASH, LEATHER, RED, NAVY, BONE = rgb(148, 118, 84), rgb(62, 42, 34), rgb(122, 30, 38), rgb(38, 48, 86), rgb(226, 214, 186)

	-- each family's new shapes, by the name a look uses
	local M: { [string]: { [string]: (any, any, any) -> () } } = {
		blade = {}, guard = {}, axe = {}, mace = {}, spear = {}, stave = {}, bow = {}, crossbow = {}, gun = {}, tome = {}, scythe = {},
	}

	-- ===== blades (swords and daggers) =====
	-- g: w and t of the blade, y0 where it leaves the guard, the colours in use

	-- a taper of wax-pale steel with a flame for a point
	function M.blade.candle(b, _k, g)
		local len = 0.36 - g.y0
		add(b, "Blade", v3(g.w, len, g.t), g.steel, g.mat, at(0, g.y0 + len / 2, 0))
		add(b, "Edge", v3(g.w * 0.22, len, g.t * 0.6), g.edge, METAL, at(g.w * 0.55, g.y0 + len / 2, 0))
		spike(b, at(0, 0.36, 0), g.w, 0.06, g.t, g.steel, g.mat)
		spike(b, at(0, 0.41, 0), g.w * 1.1, 0.09, g.t * 1.5, g.core, NEON)
		spike(b, at(0, 0.41, 0) * rz(180), g.w * 1.1, 0.035, g.t * 1.5, g.core, NEON)
	end

	-- three dressed blocks, set a little off true, ground to a point
	function M.blade.block(b, _k, g)
		local h = (0.38 - g.y0) / 3
		for i = 0, 2 do
			local w = g.w * (1 - i * 0.1)
			add(b, "Blade", v3(w, h * 0.96, g.t * 1.4), g.steel, g.mat, at((i % 2 == 0 and 1 or -1) * 0.006, g.y0 + h * (i + 0.5), 0))
			add(b, "Mark", v3(w * 0.5, 0.012, g.t * 1.6), g.core, g.coreMat, at(0, g.y0 + h * (i + 0.5), 0) * rz(i * 40 - 30))
		end
		spike(b, at(0, 0.38, 0), g.w * 0.78, 0.12, g.t * 1.3, g.edge, g.mat)
	end

	-- widens toward the tip; `drops` hang from the edge
	function M.blade.falchion(b, k, g)
		local pts = { v3(0, g.y0, 0), v3(0, 0.02, 0), v3(-0.012, 0.18, 0), v3(-0.035, 0.36, 0) }
		strip(b, pts, g.w * 0.62, g.w * 1.25, g.t, g.steel, g.mat, g.core, -1, g.coreMat)
		fang(b, at(-0.036, 0.35, 0) * rz(9) * at(-g.w * 0.58, 0, 0), g.w * 1.2, 0.13, g.t, 1, g.edge, g.mat)
		if k.drops then
			for i = 1, 3 do ball(b, "Drop", v3(g.w * (0.42 + i * 0.08), -0.12 + i * 0.13, 0), 0.022 + i * 0.006, k.drops, NEON) end
		end
	end

	-- a flight feather: one shaft, barbs sweeping up on both sides
	function M.blade.feather(b, _k, g)
		add(b, "Shaft", v3(g.w * 0.16, 0.46 - g.y0, g.t * 1.3), g.core, g.coreMat, at(0, (g.y0 + 0.46) / 2, 0))
		for i = 0, 3 do
			local y = g.y0 + (0.2 - g.y0) * i / 3
			for _, side in { -1, 1 } do
				seg(b, "Blade", v3(side * g.w * 0.16, y, 0), v3(side * g.w * (0.44 - i * 0.04), y + 0.2, 0), g.w * 0.5, g.t * (1 - i * 0.12), Z, i % 2 == 0 and g.steel or g.edge, g.mat)
			end
		end
		spike(b, at(0, 0.37, 0), g.w * 0.8, 0.13, g.t, g.edge, g.mat)
	end

	-- snapped off short, the missing pieces still hanging where they were
	function M.blade.broken(b, _k, g)
		local top = 0.14
		add(b, "Blade", v3(g.w, top - g.y0, g.t), g.steel, g.mat, at(0, (g.y0 + top) / 2, 0))
		add(b, "Fuller", v3(g.w * 0.2, top - g.y0, g.t * 1.4), g.core, g.coreMat, at(0, (g.y0 + top) / 2, 0))
		fang(b, at(-g.w / 2, top, 0), g.w, 0.07, g.t, 1, g.steel, g.mat)
		fang(b, at(g.w / 2 + 0.008, top + 0.09, 0) * rz(180), g.w * 0.9, 0.06, g.t, 1, g.edge, g.mat)
		add(b, "Piece", v3(g.w * 0.86, 0.11, g.t), g.steel, g.mat, at(0.008, top + 0.15, 0) * rz(-5))
		add(b, "Piece", v3(g.w * 0.3, 0.1, g.t * 1.4), g.core, g.coreMat, at(0.008, top + 0.15, 0) * rz(-5))
		spike(b, at(0, 0.38, 0) * rz(6), g.w * 0.8, 0.12, g.t, g.edge, g.mat)
	end

	-- a slim blade rising out of a broken ring, like a sun going under
	function M.blade.eclipse(b, _k, g)
		local cy = g.y0 + 0.1
		strip(b, arc(0, cy, 0.105, -50, 230, 6), 0.03, 0.03, g.t * 1.2, g.core, g.coreMat)
		add(b, "Blade", v3(g.w * 0.8, 0.3 - g.y0, g.t), g.steel, g.mat, at(0, (g.y0 + 0.3) / 2, 0))
		add(b, "Fuller", v3(g.w * 0.2, 0.34 - cy, g.t * 1.4), g.core, g.coreMat, at(0, (cy + 0.34) / 2, 0))
		spike(b, at(0, 0.3, 0), g.w * 0.8, 0.2, g.t, g.edge, g.mat)
	end

	-- a ribbon of steel turned round a bright core
	function M.blade.twist(b, _k, g)
		add(b, "Core", v3(g.w * 0.3, 0.42 - g.y0, g.w * 0.3), g.core, g.coreMat, at(0, (g.y0 + 0.42) / 2, 0))
		local n = 6
		local h = (0.4 - g.y0) / n
		for i = 0, n - 1 do
			add(b, "Blade", v3(g.w * (1 - i * 0.06), h * 1.15, g.t), i % 2 == 0 and g.steel or g.edge, g.mat,
				at(0, g.y0 + h * (i + 0.5), 0) * CFrame.Angles(0, rad(i * 36), 0) * rz(12))
		end
		spike(b, at(0, 0.4, 0), g.w * 0.6, 0.1, g.w * 0.4, g.edge, g.mat)
	end

	-- the hand of a clock: a thin bar, a pierced disc and a spade point
	function M.blade.clockhand(b, _k, g)
		add(b, "Blade", v3(g.w * 0.34, 0.3 - g.y0, g.t), g.steel, g.mat, at(0, (g.y0 + 0.3) / 2, 0))
		strip(b, arc(0, 0.1, g.w * 0.5, -90, 270, 6), 0.035, 0.035, g.t, g.edge, METAL)
		ball(b, "Gem", v3(0, 0.1, 0), g.w * 0.4, g.core, NEON)
		spike(b, at(0, 0.27, 0), g.w * 0.95, 0.23, g.t, g.edge, g.mat)
		spike(b, at(0, 0.27, 0) * rz(180), g.w * 0.95, 0.07, g.t, g.edge, g.mat)
	end

	-- two thin blades from one hilt, one shorter than the other
	function M.blade.pair(b, _k, g)
		for _, side in { -1, 1 } do
			local top = side == 1 and 0.36 or 0.2
			local x = side * g.w * 0.36
			add(b, "Blade", v3(g.w * 0.42, top - g.y0, g.t), side == 1 and g.steel or g.edge, g.mat, at(x, (g.y0 + top) / 2, 0))
			fang(b, at(x - side * g.w * 0.21, top, 0), g.w * 0.42, 0.13, g.t, side, g.core, g.coreMat)
		end
		add(b, "Band", v3(g.w * 1.3, 0.04, g.t * 1.3), g.metal, METAL, at(0, g.y0 + 0.05, 0))
	end

	-- ===== guards =====
	-- prongs that turn up toward the point
	function M.guard.horns(b, k, g)
		add(b, "Guard", v3(g.gw, 0.036, 0.055), g.metal, METAL, at(0, g.gy, 0))
		for _, side in { -1, 1 } do spike(b, at(side * g.gw * 0.46, g.gy, 0) * rz(side * -10), 0.036, 0.09, 0.045, k.gem or g.metal, METAL) end
	end
	-- a bowl of bars over the knuckles
	function M.guard.basket(b, k, g)
		add(b, "Guard", v3(g.gw * 0.7, 0.036, 0.06), g.metal, METAL, at(0.02, g.gy, 0))
		strip(b, arc(0.01, (g.gy - 0.47) / 2, 0.14, 62, -62, 3), 0.03, 0.03, 0.05, k.gem or g.metal, METAL)
	end

	-- half a ring blade, for throwing
	function M.blade.halfmoon(b, k, g)
		local cy = 0.12
		strip(b, arc(0, cy, 0.31, -96, 150, 6), 0.05, 0.12, 0.035, g.steel, g.mat, g.core, -1, g.coreMat)
		for i = 0, 2 do
			local a = rad(185 + i * 22)
			ball(b, "Dust", v3(0.31 * math.cos(a), cy + 0.31 * math.sin(a), 0), 0.05 - i * 0.012, k.glow, NEON)
		end
	end

	-- ===== axe heads (cy: the middle of the head on the haft) =====
	-- g: steel, edge, metal, mat, em (the edge's material), r, cy

	-- a felling axe: a plain wedge, thick at the back
	function M.axe.wedge(b, _k, g)
		add(b, "Poll", v3(0.1, 0.13, 0.09), g.metal, METAL, at(-0.02, g.cy, 0))
		add(b, "Blade", v3(0.14, 0.15, 0.055), g.steel, g.mat, at(0.08, g.cy, 0))
		seg(b, "Blade", v3(0.12, g.cy + 0.02, 0), v3(0.21, g.cy + 0.06, 0), 0.14, 0.04, Z, g.steel, g.mat)
		seg(b, "Blade", v3(0.12, g.cy - 0.02, 0), v3(0.21, g.cy - 0.06, 0), 0.14, 0.04, Z, g.steel, g.mat)
		add(b, "Edge", v3(0.03, 0.26, 0.025), g.edge, g.em, at(0.225, g.cy, 0))
	end

	-- a butcher's square blade with a hole to hang it by
	function M.axe.cleaver(b, _k, g)
		add(b, "Blade", v3(0.24, 0.36, 0.028), g.steel, g.mat, at(0.15, g.cy, 0))
		add(b, "Edge", v3(0.03, 0.37, 0.018), g.edge, g.em, at(0.28, g.cy, 0))
		add(b, "Spine", v3(0.03, 0.4, 0.05), g.metal, METAL, at(0.03, g.cy, 0))
		add(b, "Hole", v3(0.032, 0.05, 0.05), DARK, METAL, at(0.21, g.cy + 0.13, 0) * CFrame.Angles(0, rad(90), 0), CYL)
		fang(b, at(0.03, g.cy - 0.18, 0) * rz(180), 0.24, 0.05, 0.028, -1, g.steel, g.mat)
	end

	-- an ice axe: narrow blade before, long pick behind
	function M.axe.pick(b, _k, g)
		add(b, "Cheek", v3(0.16, 0.1, 0.07), g.metal, METAL, at(0, g.cy, 0))
		strip(b, arc(-0.1, g.cy, 0.3, -24, 24, 2), 0.09, 0.09, 0.035, g.steel, g.mat, g.edge, -1, g.em)
		seg(b, "Arm", v3(0.06, g.cy, 0), v3(0.17, g.cy, 0), 0.07, 0.04, Z, g.steel, g.mat)
		seg(b, "Pick", v3(-0.06, g.cy, 0), v3(-0.2, g.cy - 0.02, 0), 0.07, 0.045, Z, g.steel, g.mat)
		spike(b, at(-0.19, g.cy - 0.018, 0) * rz(106), 0.066, 0.17, 0.04, g.edge, g.mat)
		spike(b, at(0, 0.46, 0), 0.05, 0.08, 0.04, g.edge, g.mat)
	end

	-- a block of kiln brick with fire in the joints
	function M.axe.kiln(b, _k, g)
		add(b, "Brick", v3(0.17, 0.13, 0.13), g.metal, MAT.Brick, at(0.03, g.cy + 0.08, 0))
		add(b, "Brick", v3(0.17, 0.13, 0.13), g.metal, MAT.Brick, at(0.05, g.cy - 0.07, 0))
		add(b, "Joint", v3(0.19, 0.025, 0.12), g.edge, NEON, at(0.04, g.cy + 0.005, 0))
		strip(b, arc(-0.04, g.cy, 0.24, -48, 48, 3), 0.11, 0.11, 0.05, g.steel, g.mat, g.edge, -1, g.em)
		add(b, "Flue", v3(0.06, 0.09, 0.06), g.steel, g.mat, at(-0.02, g.cy + 0.19, 0))
		ball(b, "Ember", v3(-0.02, g.cy + 0.24, 0), 0.05, g.edge, NEON)
	end

	-- a boar's jaw: two great tusks curling forward
	function M.axe.tusk(b, _k, g)
		add(b, "Jaw", v3(0.2, 0.16, 0.12), g.metal, g.mat, at(0.03, g.cy, 0))
		for _, side in { -1, 1 } do
			local pts = { v3(0.08, g.cy + side * 0.05, 0), v3(0.18, g.cy + side * 0.08, 0), v3(0.25, g.cy + side * 0.15, 0) }
			strip(b, pts, 0.085, 0.055, 0.05, g.steel, g.mat)
			spike(b, at(0.245, g.cy + side * 0.14, 0) * rz(side == 1 and -14 or -166), 0.055, 0.11, 0.045, g.edge, g.mat)
			diamond(b, v3(0.15, g.cy + side * 0.02, 0), 0.05, 0.04, g.edge, g.mat)
		end
		add(b, "Bristle", v3(0.05, 0.2, 0.05), LEATHER, CLOTH, at(-0.07, g.cy, 0))
	end

	-- a wing spread from the haft, its long feathers for an edge
	function M.axe.wing(b, _k, g)
		add(b, "Shoulder", v3(0.12, 0.12, 0.07), g.metal, METAL, at(0.02, g.cy + 0.06, 0))
		for i = 0, 4 do
			local a = rad(48 - i * 27)
			local d = v3(math.cos(a), math.sin(a), 0)
			local from = v3(0.02, g.cy + 0.06, 0)
			local len = 0.25 + 0.03 * math.sin(i / 4 * math.pi)
			seg(b, "Feather", from, from + d * len, 0.075, 0.03, Z, i % 2 == 0 and g.steel or g.metal, g.mat)
			spike(b, at(from + d * len) * rz(48 - i * 27 - 90), 0.075, 0.07, 0.025, g.edge, g.em)
		end
	end

	-- one broad crescent, hung low the way a headsman likes it
	function M.axe.crescent(b, _k, g)
		add(b, "Cheek", v3(0.18, 0.09, 0.055), g.metal, METAL, at(0.07, g.cy + 0.02, 0))
		strip(b, arc(-0.02, g.cy - 0.03, 0.24, -78, 66, 5), 0.13, 0.09, 0.03, g.steel, g.mat, g.edge, -1, g.em)
		add(b, "Peg", v3(0.09, 0.05, 0.05), g.metal, METAL, at(-0.06, g.cy + 0.02, 0))
	end

	-- two bits under a crown
	function M.axe.crowned(b, k, g)
		add(b, "Cheek", v3(g.r * 1.6, 0.1, 0.055), g.metal, METAL, at(0, g.cy - 0.03, 0))
		strip(b, arc(0, g.cy - 0.03, g.r, -44, 44, 2), 0.12, 0.12, 0.035, g.steel, g.mat, g.edge, -1, g.em)
		strip(b, arc(0, g.cy - 0.03, g.r, 136, 224, 2), 0.12, 0.12, 0.035, g.steel, g.mat, g.edge, -1, g.em)
		rod(b, "Crown", v3(0, 0.4, 0), v3(0, 0.45, 0), 0.15, g.metal)
		for i = 0, 2 do spike(b, at((i - 1) * 0.055, 0.44, 0), 0.05, 0.08, 0.03, g.metal, METAL) end
		ball(b, "Jewel", v3(0, 0.425, -0.07), 0.05, k.gem, NEON)
	end

	-- ===== mace heads =====
	-- g: steel, edge, metal, mat

	-- a post with nails through it
	function M.mace.club(b, _k, g)
		add(b, "Post", v3(0.14, 0.4, 0.13), g.steel, g.mat, at(0, 0.27, 0))
		add(b, "Post", v3(0.16, 0.1, 0.15), g.steel, g.mat, at(0, 0.42, 0) * CFrame.Angles(0, 0.3, 0))
		for i = 0, 5 do
			local side = i % 2 == 0 and 1 or -1
			local y = 0.16 + i * 0.05
			local d = i % 3 == 0 and Z or X
			rod(b, "Nail", v3(0, y, 0), v3(0, y + 0.02, 0) + d * side * 0.15, 0.022, g.edge)
		end
		rod(b, "Band", v3(0, 0.08, 0), v3(0, 0.11, 0), 0.19, g.metal)
	end

	-- a round of stone, on edge
	function M.mace.wheel(b, _k, g)
		add(b, "Stone", v3(0.13, 0.4, 0.4), g.steel, g.mat, at(0, 0.3, 0) * CFrame.Angles(0, rad(90), 0), CYL)
		add(b, "Hub", v3(0.16, 0.14, 0.14), g.metal, METAL, at(0, 0.3, 0) * CFrame.Angles(0, rad(90), 0), CYL)
		for i = 0, 2 do
			add(b, "Groove", v3(0.36, 0.022, 0.14), g.edge, g.mat, at(0, 0.3, 0) * rz(i * 60 + 15))
		end
		add(b, "Yoke", v3(0.075, 0.26, 0.17), g.metal, METAL, at(0, 0.12, 0))
	end

	-- a rod of office: a hoop, a small bell in it, a ball on top
	function M.mace.office(b, _k, g)
		strip(b, arc(0, 0.31, 0.12, -90, 270, 8), 0.035, 0.035, 0.05, g.steel, g.mat)
		rod(b, "Bell", v3(0, 0.27, 0), v3(0, 0.35, 0), 0.1, g.edge, g.mat)
		rod(b, "Lip", v3(0, 0.25, 0), v3(0, 0.275, 0), 0.14, g.edge, g.mat)
		rod(b, "Collar", v3(0, 0.14, 0), v3(0, 0.19, 0), 0.12, g.metal)
		ball(b, "Finial", v3(0, 0.46, 0), 0.08, g.metal)
	end

	-- field stones, stacked and roped
	function M.mace.cairn(b, _k, g)
		add(b, "Rock", v3(0.32, 0.12, 0.27), g.steel, g.mat, at(0, 0.21, 0) * CFrame.Angles(0.06, 0.4, 0.08))
		add(b, "Rock", v3(0.26, 0.1, 0.23), g.metal, g.mat, at(0.02, 0.32, 0) * CFrame.Angles(-0.07, 1, -0.1))
		add(b, "Rock", v3(0.18, 0.09, 0.17), g.steel, g.mat, at(-0.02, 0.41, 0) * CFrame.Angles(0.1, 0.2, 0.12))
		add(b, "Rock", v3(0.1, 0.07, 0.1), g.metal, g.mat, at(0.01, 0.48, 0) * CFrame.Angles(0.2, 0.7, 0))
		add(b, "Rope", v3(0.035, 0.36, 0.29), g.edge, CLOTH, at(0.07, 0.3, 0) * rz(6))
		add(b, "Rope", v3(0.035, 0.36, 0.29), g.edge, CLOTH, at(-0.07, 0.3, 0) * rz(-6))
	end

	-- a lump of ice with the haft frozen into it
	function M.mace.ice(b, _k, g)
		add(b, "Ice", v3(0.34, 0.22, 0.22), g.steel, g.mat, at(0, 0.33, 0) * CFrame.Angles(0.1, 0.25, 0.05))
		for _, side in { -1, 1 } do
			spike(b, at(side * 0.12, 0.35, 0) * rz(side * -68), 0.15, 0.16, 0.13, g.edge, g.mat)
			spike(b, at(side * 0.09, 0.24, 0) * rz(180 + side * 18), 0.06, 0.13, 0.05, g.edge, g.mat)
		end
		spike(b, at(0.03, 0.42, 0) * rz(-8), 0.12, 0.11, 0.1, g.edge, g.mat)
		add(b, "Heart", v3(0.12, 0.1, 0.24), g.metal, NEON, at(0, 0.33, 0) * rz(20))
	end

	-- a little church door, shut, with light under it
	function M.mace.door(b, k, g)
		add(b, "Door", v3(0.26, 0.26, 0.14), g.steel, g.mat, at(0, 0.3, 0))
		add(b, "Arch", v3(0.14, 0.26, 0.26), g.steel, g.mat, at(0, 0.42, 0) * CFrame.Angles(0, rad(90), 0), CYL)
		add(b, "Seam", v3(0.018, 0.32, 0.155), k.gem, NEON, at(0, 0.33, 0))
		for _, side in { -1, 1 } do
			add(b, "Post", v3(0.05, 0.34, 0.18), g.metal, METAL, at(side * 0.155, 0.31, 0))
			add(b, "Hinge", v3(0.1, 0.03, 0.155), g.metal, METAL, at(side * 0.07, 0.37, 0))
			ball(b, "Cap", v3(side * 0.155, 0.5, 0), 0.07, g.edge)
		end
		add(b, "Step", v3(0.38, 0.045, 0.2), g.metal, METAL, at(0, 0.155, 0))
	end

	-- the ground itself, heaving up in slabs
	function M.mace.swell(b, _k, g)
		add(b, "Earth", v3(0.4, 0.13, 0.22), g.metal, g.mat, at(0, 0.2, 0))
		add(b, "Glow", v3(0.36, 0.035, 0.19), g.edge, NEON, at(0, 0.275, 0))
		for i = 0, 3 do
			local h = 0.1 + i * 0.045
			add(b, "Slab", v3(0.1, h, 0.2 - i * 0.015), i % 2 == 0 and g.steel or g.metal, MAT.Slate, at(-0.16 + i * 0.1, 0.285 + h / 2, 0) * rz(12 - i * 11))
		end
		fang(b, at(0.15, 0.49, 0) * rz(-22), 0.1, 0.08, 0.15, 1, g.steel, MAT.Slate)
	end

	-- a great bell in its frame
	function M.mace.belfry(b, k, g)
		for _, side in { -1, 1 } do
			rod(b, "Post", v3(side * 0.2, 0.12, 0), v3(side * 0.2, 0.49, 0), 0.04, g.metal)
		end
		add(b, "Beam", v3(0.48, 0.045, 0.07), g.metal, METAL, at(0, 0.485, 0))
		add(b, "Sill", v3(0.44, 0.04, 0.07), g.metal, METAL, at(0, 0.12, 0))
		rod(b, "Bell", v3(0, 0.36, 0), v3(0, 0.46, 0), 0.17, g.steel, g.mat)
		rod(b, "Bell", v3(0, 0.25, 0), v3(0, 0.365, 0), 0.25, g.steel, g.mat)
		rod(b, "Lip", v3(0, 0.2, 0), v3(0, 0.255, 0), 0.33, g.edge, g.mat)
		rod(b, "Rune", v3(0, 0.3, 0), v3(0, 0.32, 0), 0.258, k.gem, NEON)
		ball(b, "Clapper", v3(0, 0.185, 0), 0.1, k.gem, NEON)
	end

	-- ===== spear heads =====
	-- g: steel, edge, metal, mat, em. Spears are long: a head is a tenth of one

	function M.spear.bargehook(b, _k, g)
		spike(b, at(0, 0.37, 0), 0.03, 0.12, 0.016, g.steel, g.mat)
		strip(b, arc(0.035, 0.39, 0.034, 180, -40, 4), 0.02, 0.012, 0.016, g.steel, g.mat)
		add(b, "Plate", v3(0.036, 0.06, 0.03), g.metal, METAL, at(0, 0.35, 0))
	end

	-- a bar with straight tines
	function M.spear.hayfork(b, _k, g)
		add(b, "Bar", v3(0.13, 0.018, 0.02), g.metal, METAL, at(0, 0.37, 0))
		for i = -1, 1 do
			rod(b, "Tine", v3(i * 0.056, 0.37, 0), v3(i * 0.05, 0.47, 0), 0.013, g.steel, g.mat)
			spike(b, at(i * 0.05, 0.465, 0), 0.014, 0.035, 0.012, g.edge, METAL)
		end
	end

	-- a watchman's spear: a lit lamp under a narrow blade
	function M.spear.watch(b, k, g)
		add(b, "Lamp", v3(0.036, 0.045, 0.036), k.gem, NEON, at(0, 0.385, 0))
		add(b, "Roof", v3(0.052, 0.01, 0.052), g.metal, METAL, at(0, 0.412, 0))
		add(b, "Foot", v3(0.052, 0.01, 0.052), g.metal, METAL, at(0, 0.358, 0))
		spike(b, at(0, 0.415, 0), 0.03, 0.085, 0.014, g.steel, g.mat)
		for _, side in { -1, 1 } do spike(b, at(side * 0.024, 0.412, 0) * rz(side * -28), 0.012, 0.035, 0.01, g.edge, METAL) end
	end

	-- long, thin and a little bent, like the bird's
	function M.spear.beak(b, _k, g)
		strip(b, { v3(0, 0.33, 0), v3(0.006, 0.4, 0), v3(0.001, 0.45, 0) }, 0.034, 0.02, 0.016, g.steel, g.mat, g.edge, -1, g.em)
		fang(b, at(-0.008, 0.445, 0) * rz(8), 0.019, 0.055, 0.014, 1, g.steel, g.mat)
		add(b, "Brow", v3(0.05, 0.03, 0.026), g.metal, METAL, at(0.006, 0.345, 0) * rz(12))
		seg(b, "Crest", v3(0, 0.35, 0), v3(-0.06, 0.31, 0), 0.016, 0.01, Z, g.edge, SMOOTH)
		seg(b, "Crest", v3(0, 0.36, 0), v3(-0.05, 0.335, 0), 0.012, 0.01, Z, g.edge, SMOOTH)
	end

	function M.spear.trident(b, _k, g)
		spike(b, at(0, 0.38, 0), 0.026, 0.12, 0.016, g.steel, g.mat)
		for _, side in { -1, 1 } do
			strip(b, { v3(side * 0.006, 0.35, 0), v3(side * 0.05, 0.365, 0), v3(side * 0.058, 0.42, 0) }, 0.02, 0.016, 0.016, g.steel, g.mat)
			spike(b, at(side * 0.058, 0.415, 0), 0.022, 0.065, 0.014, g.edge, g.mat)
			fang(b, at(side * 0.062, 0.43, 0) * rz(side * -150), 0.012, 0.03, 0.01, side, g.edge, g.mat)
		end
		add(b, "Weed", v3(0.03, 0.05, 0.006), g.metal, CLOTH, at(-0.02, 0.31, 0) * rz(-20))
	end

	-- a cage of iron with a fire in it, and the fire is the blade
	function M.spear.torch(b, _k, g)
		spike(b, at(0, 0.37, 0), 0.05, 0.13, 0.03, g.edge, NEON)
		spike(b, at(0.014, 0.37, 0) * rz(-18), 0.03, 0.08, 0.026, g.steel, NEON)
		spike(b, at(-0.014, 0.37, 0) * rz(18), 0.03, 0.09, 0.026, g.steel, NEON)
		for _, side in { -1, 1 } do
			seg(b, "Cage", v3(side * 0.008, 0.35, 0), v3(side * 0.04, 0.385, 0), 0.01, 0.012, Z, g.metal, METAL)
			seg(b, "Cage", v3(side * 0.04, 0.385, 0), v3(side * 0.03, 0.43, 0), 0.01, 0.012, Z, g.metal, METAL)
		end
		rod(b, "Cup", v3(0, 0.345, 0), v3(0, 0.365, 0), 0.05, g.metal)
	end

	-- a flower head with a ring of barbs and one long thorn
	function M.spear.thistle(b, _k, g)
		ball(b, "Bulb", v3(0, 0.365, 0), 0.055, g.metal, g.mat)
		spike(b, at(0, 0.38, 0), 0.034, 0.12, 0.018, g.steel, g.mat)
		for i = 0, 3 do
			local a = -66 + i * 44
			spike(b, at(0, 0.37, 0) * rz(a) * at(0, 0.018, 0), 0.018, 0.075, 0.014, i % 2 == 0 and g.edge or g.steel, g.em)
		end
		for _, side in { -1, 1 } do spike(b, at(side * 0.012, 0.35, 0) * rz(side * -120), 0.022, 0.05, 0.008, g.metal, CLOTH) end
	end

	-- a long blade through a small sun
	function M.spear.sun(b, _k, g)
		strip(b, arc(0, 0.37, 0.036, -90, 270, 6), 0.012, 0.012, 0.018, g.edge, NEON)
		add(b, "Blade", v3(0.026, 0.09, 0.014), g.steel, g.mat, at(0, 0.4, 0))
		spike(b, at(0, 0.44, 0), 0.026, 0.06, 0.014, g.steel, g.mat)
		for _, side in { -1, 1 } do
			spike(b, at(side * 0.04, 0.37, 0) * rz(side * -90), 0.018, 0.05, 0.01, g.steel, g.mat)
			spike(b, at(side * 0.03, 0.395, 0) * rz(side * -50), 0.012, 0.035, 0.01, g.edge, NEON)
		end
	end

	-- ===== staff and wand heads =====
	-- g: base (where the head starts), H (heads are bigger on wands), p(x, y) a
	-- point of the head, glow, metal, wood, woodMat, d (how thick the pole is)

	-- a plain shepherd's bend with a cattle bell on it
	function M.stave.drover(b, _k, g)
		strip(b, arc(0.06, g.base, 0.06, 180, -60, 5), g.d, g.d * 0.8, g.d, g.wood, g.woodMat)
		rod(b, "Bell", v3(0.03, g.base - 0.065, 0), v3(0.03, g.base - 0.025, 0), 0.036, g.metal)
		rod(b, "Lip", v3(0.03, g.base - 0.075, 0), v3(0.03, g.base - 0.06, 0), 0.048, g.metal)
		ball(b, "Clapper", v3(0.03, g.base - 0.08, 0), 0.02, g.glow, NEON)
	end

	-- a sheaf of reeds, bound twice
	function M.stave.reeds(b, k, g)
		for i = 0, 4 do
			local x = (i - 2) * 0.02
			local top = 0.13 - math.abs(i - 2) * 0.022
			rod(b, "Reed", g.p(x * 0.5, -0.02), g.p(x * 1.7, top), 0.014, g.wood, g.woodMat)
			if i % 2 == 0 then rod(b, "Head", g.p(x * 1.7, top - 0.005), g.p(x * 1.9, top + 0.04), 0.026, k.edge, CLOTH) end
		end
		rod(b, "Band", g.p(0, 0.005), g.p(0, 0.025), 0.06, g.metal, CLOTH)
		ball(b, "Dew", g.p(0, 0.075), 0.032, g.glow, NEON)
	end

	-- a street lamp's glass on a bracket
	function M.stave.lamp(b, _k, g)
		add(b, "Glass", v3(0.06, 0.075, 0.06), g.glow, NEON, at(g.p(0, 0.075)))
		add(b, "Foot", v3(0.075, 0.014, 0.075), g.metal, METAL, at(g.p(0, 0.032)))
		add(b, "Eave", v3(0.09, 0.014, 0.09), g.metal, METAL, at(g.p(0, 0.118)))
		spike(b, at(g.p(0, 0.122)), 0.07, 0.045, 0.07, g.metal, METAL)
		for _, x in { -0.032, 0.032 } do
			add(b, "Frame", v3(0.008, 0.08, 0.066), g.metal, METAL, at(g.p(x, 0.075)))
		end
		seg(b, "Hook", g.p(0, 0), g.p(-0.055, 0.03), 0.012, 0.012, Z, g.metal, METAL)
	end

	-- a spread of antlers with a light held between them
	function M.stave.antler(b, _k, g)
		ball(b, "Gem", g.p(0, 0.075), 0.05, g.glow, NEON)
		rod(b, "Collar", g.p(0, -0.01), g.p(0, 0.02), g.d * 1.7, g.metal)
		for _, side in { -1, 1 } do
			strip(b, { g.p(side * 0.006, 0.01), g.p(side * 0.055, 0.05), g.p(side * 0.07, 0.11), g.p(side * 0.05, 0.16) }, 0.02, 0.012, 0.02, g.wood, g.woodMat)
			seg(b, "Tine", g.p(side * 0.055, 0.05), g.p(side * 0.1, 0.07), 0.013, 0.014, Z, g.wood, g.woodMat)
			seg(b, "Tine", g.p(side * 0.07, 0.11), g.p(side * 0.11, 0.14), 0.012, 0.014, Z, g.wood, g.woodMat)
		end
	end

	-- a ship's masthead: yard, scrap of sail, lamp
	function M.stave.mast(b, k, g)
		rod(b, "Mast", g.p(0, -0.01), g.p(0, 0.14), g.d * 0.8, g.wood, g.woodMat)
		rod(b, "Yard", g.p(-0.09, 0.105), g.p(0.09, 0.115), 0.016, g.wood, g.woodMat)
		add(b, "Sail", v3(0.13, 0.075, 0.008), k.edge, CLOTH, at(g.p(0.005, 0.068)) * CFrame.Angles(rad(8), 0, rad(3)))
		add(b, "Sail", v3(0.06, 0.03, 0.008), k.edge, CLOTH, at(g.p(-0.025, 0.02)) * CFrame.Angles(rad(8), 0, rad(-14)))
		rod(b, "Nest", g.p(0, 0.135), g.p(0, 0.15), 0.05, g.metal)
		ball(b, "Lamp", g.p(0, 0.165), 0.036, g.glow, NEON)
	end

	-- a brass censer swinging from a bent arm
	function M.stave.censer(b, _k, g)
		strip(b, arc(0.05, g.base + 0.09, 0.05, 180, 20, 3), 0.018, 0.014, 0.018, g.metal)
		rod(b, "Arm", g.p(0, -0.01), g.p(0, 0.095), g.d * 0.7, g.metal)
		rod(b, "Chain", v3(0.097, g.base + 0.105, 0), v3(0.097, g.base + 0.05, 0), 0.007, g.metal)
		ball(b, "Bowl", v3(0.097, g.base + 0.02, 0), 0.075, g.metal)
		rod(b, "Coals", v3(0.097, g.base + 0.012, 0), v3(0.097, g.base + 0.03, 0), 0.08, g.glow, NEON)
		spike(b, at(0.097, g.base + 0.05, 0), 0.03, 0.03, 0.03, g.metal, METAL)
		rod(b, "Foot", v3(0.097, g.base - 0.03, 0), v3(0.097, g.base - 0.015, 0), 0.04, g.metal)
	end

	-- icicles, the wrong way up
	function M.stave.spire(b, k, g)
		spike(b, at(g.p(0, -0.01)), 0.045, 0.18, 0.045, g.glow, MAT.Glacier)
		for i, x in { -0.03, 0.03, -0.052, 0.05 } do
			spike(b, at(g.p(x, -0.01)) * rz(-x * 260), 0.03, i <= 2 and 0.12 or 0.075, 0.03, i <= 2 and k.edge or g.glow, i <= 2 and NEON or MAT.Glacier)
		end
		add(b, "Rime", v3(0.09, 0.03, 0.06), k.edge, MAT.Snow, at(g.p(0, -0.005)))
	end

	-- a root that has wound itself round something green
	function M.stave.root(b, _k, g)
		local n = 6
		local last = g.p(0, -0.02)
		for i = 1, n do
			local a = i * 1.15
			local wide = 0.05 * math.sin(i / n * math.pi) + 0.008
			local here = v3(math.cos(a) * wide, g.base - 0.02 + i * 0.031, math.sin(a) * wide)
			rod(b, "Twist", last, here, 0.026 - i * 0.002, g.wood, g.woodMat)
			last = here
		end
		ball(b, "Seed", g.p(0, 0.075), 0.056, g.glow, NEON)
		for i, x in { -1, 1, -1 } do
			add(b, "Leaf", v3(0.045, 0.026, 0.006), g.glow, CLOTH, at(g.p(x * 0.062, 0.03 + i * 0.035)) * rz(x * 32))
		end
	end

	-- a sun, a tilted hoop and the little worlds going round
	function M.stave.orrery(b, k, g)
		local c = g.p(0, 0.09)
		ball(b, "Sun", c, 0.05, g.glow, NEON)
		for i = 0, 7 do
			local a0, a1 = rad(i * 45), rad((i + 1) * 45)
			local function on(a: number): Vector3
				return c + v3(math.cos(a) * 0.088, math.sin(a) * 0.03, math.sin(a) * 0.082)
			end
			rod(b, "Hoop", on(a0), on(a1), 0.009, g.metal)
		end
		ball(b, "World", c + v3(0.088, 0, 0), 0.032, k.edge, SMOOTH)
		ball(b, "World", c + v3(-0.045, 0.026, 0.07), 0.024, k.gem, SMOOTH)
		ball(b, "World", c + v3(-0.03, -0.028, -0.077), 0.018, BRIGHT, SMOOTH)
		rod(b, "Axis", g.p(0, -0.01), c, 0.012, g.metal)
		rod(b, "Collar", g.p(0, -0.015), g.p(0, 0.01), g.d * 1.7, g.metal)
	end

	-- a stick of chalk in a holder
	function M.stave.chalk(b, _k, g)
		rod(b, "Holder", g.p(0, -0.04), g.p(0, 0.02), g.d * 1.5, g.metal)
		rod(b, "Chalk", g.p(0, 0.015), g.p(0, 0.13), g.d * 1.15, g.glow, SMOOTH)
		add(b, "Worn", v3(g.d * 1.1, 0.04, g.d * 1.1), g.glow, SMOOTH, at(g.p(0.002, 0.13)) * rz(35))
	end

	-- two long tines and the note between them
	function M.stave.fork(b, _k, g)
		rod(b, "Neck", g.p(0, -0.03), g.p(0, 0.02), g.d * 1.1, g.metal)
		strip(b, arc(0, g.base + 0.06 * g.H, 0.04 * g.H, 180, 360, 4), 0.045, 0.045, 0.045, g.metal)
		for _, side in { -1, 1 } do
			add(b, "Tine", v3(0.045, 0.12 * g.H, 0.045), g.metal, METAL, at(g.p(side * 0.04, 0.115)))
		end
		add(b, "Note", v3(0.09, 0.012, 0.02), g.glow, NEON, at(g.p(0, 0.12)))
		add(b, "Note", v3(0.09, 0.012, 0.02), g.glow, NEON, at(g.p(0, 0.145)))
	end

	-- the last inch of a candle, still burning
	function M.stave.candle(b, k, g)
		rod(b, "Dish", g.p(0, 0), g.p(0, 0.014), 0.2, g.metal)
		rod(b, "Wax", g.p(0, 0.01), g.p(0, 0.075), 0.12, k.edge, SMOOTH)
		ball(b, "Drip", g.p(0.028, 0.045), 0.045, k.edge, SMOOTH)
		ball(b, "Drip", g.p(-0.03, 0.03), 0.04, k.edge, SMOOTH)
		spike(b, at(g.p(0, 0.09)), 0.09, 0.13, 0.08, g.glow, NEON)
		spike(b, at(g.p(0, 0.09)) * rz(180), 0.09, 0.035, 0.08, g.glow, NEON)
	end

	-- a fish's spine and tail, with one eye left
	function M.stave.fishbone(b, k, g)
		rod(b, "Spine", g.p(0, -0.02), g.p(0, 0.12), 0.03, k.edge, SMOOTH)
		for i = 0, 3 do
			local w = 0.05 - i * 0.008
			add(b, "Rib", v3(w * 2 * g.H, 0.02, 0.02), k.edge, SMOOTH, at(g.p(0, 0.005 + i * 0.026)))
		end
		spike(b, at(g.p(0, 0.105)), 0.13, 0.11, 0.05, k.edge, SMOOTH)
		ball(b, "Eye", g.p(0.008, 0.122), 0.04, g.glow, NEON)
	end

	-- a magpie's tail feathers and the coin it took
	function M.stave.plume(b, k, g)
		for i = -1, 1 do
			seg(b, "Plume", g.p(i * 0.008, 0), g.p(i * 0.05, 0.15 - math.abs(i) * 0.03), 0.06, 0.02, Z, i == 0 and k.edge or g.wood, SMOOTH)
			ball(b, "Spot", g.p(i * 0.044, 0.13 - math.abs(i) * 0.025), 0.045, g.metal, SMOOTH)
		end
		add(b, "Coin", v3(0.03, 0.1, 0.1), g.glow, NEON, at(g.p(0, 0.03)) * at(0, 0, -0.03) * CFrame.Angles(0, rad(90), 0), CYL)
		rod(b, "Collar", g.p(0, -0.02), g.p(0, 0.01), g.d * 1.5, g.metal)
	end

	-- a snake's head, mouth open, tongue out
	function M.stave.serpent(b, k, g)
		add(b, "Skull", v3(0.13, 0.12, 0.1), g.wood, g.woodMat, at(g.p(0, 0.03)))
		for _, side in { -1, 1 } do
			seg(b, "Jaw", g.p(side * 0.02, 0.045), g.p(side * 0.05, 0.1), 0.05, 0.07, Z, g.wood, g.woodMat)
			spike(b, at(g.p(side * 0.034, 0.1)) * rz(side * 24), 0.022, 0.06, 0.02, k.edge, SMOOTH)
			ball(b, "Eye", g.p(side * 0.03, 0.035) + v3(0, 0, -0.04), 0.035, g.glow, NEON)
			seg(b, "Fork", g.p(0, 0.125), g.p(side * 0.025, 0.17), 0.014, 0.014, Z, g.glow, NEON)
		end
		seg(b, "Tongue", g.p(0, 0.05), g.p(0, 0.13), 0.02, 0.016, Z, g.glow, NEON)
	end

	-- a quill of mirror glass and its reflection
	function M.stave.quill(b, k, g)
		for _, side in { -1, 1 } do
			strip(b, { g.p(side * 0.006, -0.01), g.p(side * 0.034, 0.06), g.p(side * 0.03, 0.12), g.p(side * 0.012, 0.165) }, 0.055, 0.03, 0.022,
				side == 1 and k.edge or g.glow, side == 1 and MAT.Glass or NEON)
		end
		rod(b, "Collar", g.p(0, -0.02), g.p(0, 0.012), g.d * 1.6, g.metal)
		diamond(b, g.p(0, 0.075), 0.045, 0.03, g.glow, NEON)
	end

	-- water standing up out of a stone cup
	function M.stave.spring(b, k, g)
		rod(b, "Cup", g.p(0, 0), g.p(0, 0.03), 0.15, g.metal, MAT.Slate)
		rod(b, "Rim", g.p(0, 0.028), g.p(0, 0.04), 0.19, g.metal, MAT.Slate)
		rod(b, "Jet", g.p(0, 0.03), g.p(0, 0.12), 0.06, k.edge, NEON)
		ball(b, "Drop", g.p(0, 0.135), 0.1, g.glow, NEON)
		for _, side in { -1, 1 } do
			strip(b, { g.p(0, 0.12), g.p(side * 0.035, 0.125), g.p(side * 0.058, 0.09), g.p(side * 0.062, 0.05) }, 0.03, 0.016, 0.03, k.edge, MAT.Glass)
		end
		ball(b, "Drop", g.p(0.066, 0.075), 0.035, g.glow, NEON)
	end

	-- ===== bows: things on the limbs =====
	-- g: knees, bends and tips (points up the upper and the lower limb), yc, x

	-- a point on a limb (1 upper, 2 lower), 0 at the knee and 1 at the tip
	local function along(g: any, i: number, u: number): Vector3
		if u < 0.5 then return g.knees[i]:Lerp(g.bends[i], u * 2) end
		return g.bends[i]:Lerp(g.tips[i], u * 2 - 1)
	end

	-- strips of hide round the limbs
	function M.bow.hide(b, k, g)
		for i, side in { 1, -1 } do
			add(b, "Hide", v3(0.062, 0.05, 0.062), k.tip, CLOTH, at(g.knees[i]))
			add(b, "Tail", v3(0.012, 0.1, 0.03), k.tip, CLOTH, at(g.knees[i] + v3(0.03, -0.05, 0.01)) * CFrame.Angles(rad(side * 12), 0, 0))
		end
	end
	-- pipes along the front that whistle
	function M.bow.pipes(b, k, g)
		for i, side in { 1, -1 } do
			for j = 0, 2 do
				local p = along(g, i, 0.05 + j * 0.13) + v3(0, 0, -0.024)
				rod(b, "Pipe", p, p + v3(0, side * (0.11 - j * 0.02), -0.012), 0.02, j == 1 and k.riser or k.tip, WOODEN)
			end
		end
	end
	-- paper panels stretched from limb to cane, and a tail of bows
	function M.bow.kite(b, k, g)
		for i, side in { 1, -1 } do
			local mid = (g.knees[i] + g.tips[i]) / 2
			add(b, "Paper", v3(0.008, 0.17, 0.11), i == 1 and k.tip or k.riser, SMOOTH, at(mid + v3(0, 0, -0.045)) * CFrame.Angles(rad(side * 24), 0, 0))
			rod(b, "Cane", g.knees[i], g.tips[i] + v3(0, 0, -0.08), 0.012, k.limb, WOODEN)
		end
		rod(b, "Cord", g.tips[2], g.tips[2] + v3(0, -0.04, 0.1), 0.006, k.riser, CLOTH)
		for j = 1, 3 do diamond(b, g.tips[2] + v3(0, -0.012 * j, 0.03 * j), 0.028, 0.012, j % 2 == 0 and k.riser or k.tip, SMOOTH) end
	end
	-- a long braid wound down one limb, and a veil
	function M.bow.braid(b, k, g)
		for i = 1, 2 do
			for j = 0, 2 do ball(b, "Braid", along(g, i, j / 2.4) + v3(0, 0, -0.014), 0.04 - j * 0.005, k.tip, CLOTH) end
		end
		add(b, "Veil", v3(0.006, 0.2, 0.09), k.gem, CLOTH, at(g.tips[1] + v3(0, -0.1, 0.02)) * CFrame.Angles(rad(-8), 0, 0)).Transparency = 0.35
	end
	-- hailstones frozen to the limbs
	function M.bow.hail(b, k, g)
		for i = 1, 2 do
			for j = 0, 2 do
				ball(b, "Hail", along(g, i, j / 2.2) + v3(j % 2 == 0 and 0.012 or -0.012, 0, -0.02), 0.052 - j * 0.01, j == 1 and k.gem or k.tip, j == 1 and NEON or MAT.Ice)
			end
		end
	end
	-- a harp's frame: a post, and more strings than a bow needs
	function M.bow.harp(b, k, g)
		rod(b, "Post", g.tips[2] + v3(0, 0.02, 0), g.tips[1] - v3(0, 0.02, 0), 0.024, k.tip, METAL)
		for j = 1, 4 do
			local u = j / 5
			local a = g.knees[1]:Lerp(g.tips[1], 1 - u * 0.9)
			local c = g.tips[2]:Lerp(g.tips[1], 0.5 - u * 0.4)
			rod(b, "HarpString", a, c, 0.006, k.glow, NEON)
		end
		seg(b, "Scroll", g.tips[1], g.tips[1] + v3(0, 0.03, -0.07), 0.03, 0.03, g.x, k.tip, METAL)
		ball(b, "Scroll", g.tips[1] + v3(0, 0.03, -0.07), 0.045, k.tip, METAL)
	end
	-- ribs curving off the limbs
	function M.bow.ribs(b, k, g)
		for i, side in { 1, -1 } do
			for j = 0, 2 do
				local p = along(g, i, j / 2.6)
				seg(b, "Rib", p, p + v3(0, side * 0.03, -0.1 + j * 0.022), 0.02, 0.018, g.x, k.tip, SMOOTH)
			end
		end
		ball(b, "Marrow", v3(0, g.yc, -0.04), 0.05, k.gem, NEON)
	end
	-- a crescent before the grip and stars down the limbs
	function M.bow.night(b, k, g)
		local c = v3(0, g.yc, 0.02)
		local last: Vector3? = nil
		for i = 0, 5 do
			local a = rad(110 + i * 28)
			local here = c + v3(0, math.sin(a) * 0.1, math.cos(a) * 0.1 - 0.02)
			if last then seg(b, "Moon", last, here, 0.034 - math.abs(i - 3) * 0.006, 0.02, g.x, k.tip, NEON) end
			last = here
		end
		for i = 1, 2 do
			for j = 0, 1 do
				add(b, "Star", v3(0.018, 0.034 - j * 0.008, 0.034 - j * 0.008), k.gem, NEON, at(along(g, i, 0.15 + j * 0.45) + v3(0, 0, -0.03)) * CFrame.Angles(rad(45), 0, 0))
			end
		end
	end

	-- ===== crossbows: what is built onto the stock =====

	-- the jaws of a trap, open at the front
	function M.crossbow.jaws(b, k, _g)
		for _, side in { -1, 1 } do
			seg(b, "Jaw", v3(side * 0.02, 0, -0.42), v3(side * 0.13, 0, -0.5), 0.035, 0.03, Y, k.metal, METAL)
			for j = 1, 2 do spike(b, at(side * (0.02 + j * 0.045), 0, -0.42 - j * 0.03) * CFrame.Angles(rad(-90), rad(side * 36), 0), 0.03, 0.045, 0.02, k.tip, METAL) end
		end
		rod(b, "Spring", v3(0, -0.03, -0.3), v3(0, -0.03, -0.4), 0.05, k.metal)
	end
	-- a small barrel full of bolts
	function M.crossbow.cask(b, k, _g)
		add(b, "Cask", v3(0.22, 0.2, 0.2), k.riser, MAT.WoodPlanks, at(0, 0.2, -0.04) * CFrame.Angles(0, rad(90), 0), CYL)
		for _, z in { -0.12, 0.04 } do add(b, "Hoop", v3(0.03, 0.215, 0.215), k.metal, METAL, at(0, 0.2, z) * CFrame.Angles(0, rad(90), 0), CYL) end
		rod(b, "Crank", v3(0.04, 0.05, 0.14), v3(0.12, 0.05, 0.14), 0.024, k.metal)
		ball(b, "Knob", v3(0.13, 0.05, 0.14), 0.045, k.metal)
	end
	-- a rat cage slung under the stock
	function M.crossbow.cage(b, k, _g)
		add(b, "Floor", v3(0.1, 0.014, 0.2), k.metal, METAL, at(0, -0.17, -0.12))
		add(b, "Lid", v3(0.1, 0.014, 0.2), k.metal, METAL, at(0, -0.05, -0.12))
		for _, z in { -0.21, -0.12, -0.03 } do
			for _, x in { -0.045, 0.045 } do rod(b, "Bar", v3(x, -0.17, z), v3(x, -0.05, z), 0.01, k.metal) end
		end
		ball(b, "Eye", v3(0, -0.125, -0.13), 0.03, k.gem, NEON)
	end
	-- a door hinge bolted across the front
	function M.crossbow.hinge(b, k, _g)
		add(b, "Plate", v3(0.24, 0.05, 0.13), k.metal, METAL, at(0, 0.03, -0.42))
		rod(b, "Pin", v3(-0.13, 0.065, -0.48), v3(0.13, 0.065, -0.48), 0.05, k.metal)
		for _, side in { -1, 1 } do ball(b, "Rivet", v3(side * 0.085, 0.055, -0.4), 0.032, k.tip) end
		spike(b, at(0, 0.09, -0.44) * CFrame.Angles(rad(-90), 0, 0), 0.075, 0.1, 0.05, k.tip, METAL)
	end
	-- a spinning wheel on the side
	function M.crossbow.wheel(b, k, _g)
		for i = 0, 7 do
			local a0, a1 = rad(i * 45), rad((i + 1) * 45)
			seg(b, "Rim", v3(0.065, 0.06 + math.sin(a0) * 0.14, -0.02 + math.cos(a0) * 0.14), v3(0.065, 0.06 + math.sin(a1) * 0.14, -0.02 + math.cos(a1) * 0.14), 0.024, 0.024, X, k.riser, WOODEN)
		end
		add(b, "Spoke", v3(0.012, 0.27, 0.014), k.riser, WOODEN, at(0.065, 0.06, -0.02))
		add(b, "Spoke", v3(0.012, 0.014, 0.27), k.riser, WOODEN, at(0.065, 0.06, -0.02))
		ball(b, "Hub", v3(0.07, 0.06, -0.02), 0.045, k.gem, NEON)
	end
	-- the trapdoor's lever, and the rope
	function M.crossbow.noose(b, k, _g)
		rod(b, "Lever", v3(0.045, 0.05, 0.14), v3(0.045, 0.25, 0.24), 0.026, k.metal)
		ball(b, "Knob", v3(0.045, 0.25, 0.24), 0.055, k.tip)
		rod(b, "Rope", v3(0, 0, -0.34), v3(0, -0.09, -0.34), 0.02, k.riser, CLOTH)
		for i = 0, 4 do
			local a0, a1 = rad(90 + i * 72), rad(162 + i * 72)
			rod(b, "Rope", v3(0, -0.135 + math.sin(a0) * 0.05, -0.34 + math.cos(a0) * 0.045), v3(0, -0.135 + math.sin(a1) * 0.05, -0.34 + math.cos(a1) * 0.045), 0.02, k.riser, CLOTH)
		end
	end
	-- icicles hanging off the limbs and stock
	function M.crossbow.icicles(b, k, _g)
		for i, p in { v3(0.13, 0.01, -0.36), v3(-0.13, 0.01, -0.36), v3(0.22, 0.02, -0.3), v3(-0.22, 0.02, -0.3), v3(0, -0.02, -0.2) } do
			spike(b, at(p) * rz(180), 0.04, i <= 2 and 0.13 or 0.08, 0.035, i % 2 == 0 and k.gem or k.tip, MAT.Glacier)
		end
	end
	-- a portcullis dropped in front of the bow
	function M.crossbow.gate(b, k, _g)
		for i = -1, 1 do
			rod(b, "Bar", v3(i * 0.08, -0.1, -0.43), v3(i * 0.08, 0.17, -0.43), 0.028, k.metal)
			spike(b, at(i * 0.08, -0.09, -0.43) * rz(180), 0.045, 0.07, 0.035, k.tip, METAL)
		end
		add(b, "Cross", v3(0.24, 0.03, 0.035), k.metal, METAL, at(0, 0.13, -0.43))
		add(b, "Cross", v3(0.24, 0.03, 0.035), k.metal, METAL, at(0, 0, -0.43))
	end

	-- ===== gun barrels =====
	-- g: metal, trim, mat, em, wood

	-- made from a kettle: a round belly and a spout
	function M.gun.kettle(b, _k, g)
		add(b, "Belly", v3(0.2, 0.2, 0.2), g.metal, g.mat, at(0, 0.08, -0.06), ROUND)
		rod(b, "Spout", v3(0, 0.07, -0.12), v3(0, 0.06, -0.34), 0.085, g.metal, g.mat)
		rod(b, "Spout", v3(0, 0.06, -0.33), v3(0, 0.1, -0.48), 0.07, g.metal, g.mat)
		rod(b, "Muzzle", v3(0, 0.096, -0.46), v3(0, 0.105, -0.5), 0.09, g.trim, g.em)
		ball(b, "Lid", v3(0, 0.185, -0.06), 0.045, g.trim)
	end
	-- a long pistol with prayer beads
	function M.gun.beads(b, k, g)
		rod(b, "Barrel", v3(0, 0.07, 0.05), v3(0, 0.07, -0.48), 0.08, g.metal, g.mat)
		add(b, "Flat", v3(0.03, 0.03, 0.5), g.trim, METAL, at(0, 0.11, -0.22))
		rod(b, "Muzzle", v3(0, 0.07, -0.45), v3(0, 0.07, -0.5), 0.1, g.trim, g.em)
		for i = 0, 4 do ball(b, "Bead", v3(0, -0.235 - 0.05 * math.sin(i / 4 * math.pi), 0.29 + i * 0.034), 0.036, i == 2 and k.gem or g.trim, i == 2 and NEON or METAL) end
		add(b, "ForeStock", v3(0.07, 0.05, 0.3), g.wood, WOODEN, at(0, 0.01, -0.12))
	end
	-- a bundle of short barrels
	function M.gun.pepper(b, _k, g)
		for i = 0, 4 do
			local a = rad(i * 72 + 90)
			rod(b, "Barrel", v3(math.cos(a) * 0.055, 0.06 + math.sin(a) * 0.055, 0.06), v3(math.cos(a) * 0.055, 0.06 + math.sin(a) * 0.055, -0.46), 0.06, g.metal, g.mat)
		end
		rod(b, "Band", v3(0, 0.06, -0.06), v3(0, 0.06, -0.1), 0.185, g.trim)
		rod(b, "Band", v3(0, 0.06, -0.36), v3(0, 0.06, -0.4), 0.185, g.trim)
		rod(b, "Pin", v3(0, 0.06, -0.44), v3(0, 0.06, -0.5), 0.045, g.trim, g.em)
	end
	-- a horseshoe magnet for a muzzle
	function M.gun.magnet(b, k, g)
		rod(b, "Barrel", v3(0, 0.07, 0.05), v3(0, 0.07, -0.26), 0.09, g.metal, g.mat)
		add(b, "Bow", v3(0.24, 0.075, 0.07), k.shoe, METAL, at(0, 0.07, -0.28))
		for _, side in { -1, 1 } do
			add(b, "Arm", v3(0.065, 0.075, 0.16), k.shoe, METAL, at(side * 0.09, 0.07, -0.37))
			add(b, "Pole", v3(0.07, 0.08, 0.06), BRIGHT, METAL, at(side * 0.09, 0.07, -0.47))
		end
		ball(b, "Spark", v3(0, 0.07, -0.42), 0.06, k.glow, NEON)
	end
	-- a long barrel under a lens
	function M.gun.lens(b, k, g)
		rod(b, "Barrel", v3(0, 0.05, 0.05), v3(0, 0.05, -0.5), 0.06, g.metal, g.mat)
		rod(b, "Scope", v3(0, 0.17, 0.12), v3(0, 0.17, -0.12), 0.07, g.trim)
		rod(b, "Glass", v3(0, 0.17, -0.11), v3(0, 0.17, -0.15), 0.105, k.glow, NEON)
		rod(b, "Eyepiece", v3(0, 0.17, 0.11), v3(0, 0.17, 0.15), 0.09, g.metal)
		for _, z in { -0.06, 0.06 } do add(b, "Mount", v3(0.03, 0.07, 0.03), g.metal, METAL, at(0, 0.115, z)) end
		add(b, "ForeStock", v3(0.065, 0.05, 0.36), g.wood, WOODEN, at(0, 0.005, -0.14))
	end
	-- a wide horn of a barrel, tied with black
	function M.gun.horn(b, k, g)
		rod(b, "Barrel", v3(0, 0.07, 0.08), v3(0, 0.07, -0.2), 0.11, g.metal, g.mat)
		rod(b, "Flare", v3(0, 0.07, -0.19), v3(0, 0.07, -0.33), 0.15, g.metal, g.mat)
		rod(b, "Flare", v3(0, 0.07, -0.32), v3(0, 0.07, -0.44), 0.21, g.metal, g.mat)
		rod(b, "Muzzle", v3(0, 0.07, -0.43), v3(0, 0.07, -0.49), 0.28, g.trim, g.em)
		rod(b, "Bore", v3(0, 0.07, -0.45), v3(0, 0.07, -0.495), 0.21, DARK)
		add(b, "Crape", v3(0.14, 0.14, 0.05), k.ribbon, CLOTH, at(0, 0.07, -0.1))
		add(b, "Crape", v3(0.012, 0.16, 0.05), k.ribbon, CLOTH, at(0.07, -0.02, -0.1) * rz(12))
	end
	-- a caged light instead of a bore
	function M.gun.wisp(b, k, g)
		rod(b, "Barrel", v3(0, 0.07, 0.05), v3(0, 0.07, -0.22), 0.09, g.metal, g.mat)
		ball(b, "Wisp", v3(0, 0.07, -0.35), 0.13, k.glow, NEON)
		for _, d in { v3(0.075, 0, 0), v3(-0.075, 0, 0), v3(0, 0.075, 0), v3(0, -0.075, 0) } do
			seg(b, "Cage", v3(0, 0.07, -0.21) + d * 0.6, v3(0, 0.07, -0.35) + d * 1.15, 0.022, 0.022, math.abs(d.X) > 0 and Y or X, g.trim, METAL)
			seg(b, "Cage", v3(0, 0.07, -0.35) + d * 1.15, v3(0, 0.07, -0.49) + d * 0.6, 0.022, 0.022, math.abs(d.X) > 0 and Y or X, g.trim, METAL)
		end
		rod(b, "Muzzle", v3(0, 0.07, -0.47), v3(0, 0.07, -0.5), 0.12, g.trim)
	end
	-- a mortar with a fuse that is nearly gone
	function M.gun.fuse(b, k, g)
		rod(b, "Barrel", v3(0, 0.07, 0.1), v3(0, 0.07, -0.44), 0.14, g.metal, g.mat)
		for _, z in { -0.02, -0.18, -0.34 } do rod(b, "Band", v3(0, 0.07, z), v3(0, 0.07, z - 0.04), 0.165, g.trim) end
		rod(b, "Muzzle", v3(0, 0.07, -0.43), v3(0, 0.07, -0.5), 0.19, k.glow, NEON)
		rod(b, "Bore", v3(0, 0.07, -0.45), v3(0, 0.07, -0.505), 0.13, DARK)
		local pts = { v3(0, 0.14, 0.06), v3(0.04, 0.22, 0.1), v3(0.01, 0.27, 0.17), v3(-0.03, 0.25, 0.24) }
		for i = 1, 3 do rod(b, "Fuse", pts[i], pts[i + 1], 0.024, k.cord, CLOTH) end
		ball(b, "Spark", pts[4], 0.06, k.glow, NEON)
	end

	-- ===== signs on a book's cover =====
	-- g: c and cm, the sign's colour and material. The sign goes right through,
	-- so it shows on both covers

	function M.tome.sun(b, _k, g)
		add(b, "Sigil", v3(0.26, 0.26, 0.26), g.c, g.cm, at(0.02, 0, 0) * CFrame.Angles(0, rad(90), 0), CYL)
		for i = 0, 3 do add(b, "Ray", v3(0.46, 0.035, 0.255), g.c, g.cm, at(0.02, 0, 0) * rz(i * 45)) end
	end
	-- lines of accounts, one of them struck red
	function M.tome.lines(b, k, g)
		for i = 0, 3 do add(b, "Sigil", v3(i == 2 and 0.44 or 0.36, 0.035, 0.26), i == 2 and k.gem or g.c, i == 2 and NEON or METAL, at(0.03, 0.2 - i * 0.12, 0)) end
	end
	function M.tome.leaf(b, _k, g)
		spike(b, at(0.02, -0.02, 0), 0.26, 0.3, 0.26, g.c, g.cm)
		spike(b, at(0.02, -0.02, 0) * rz(180), 0.26, 0.2, 0.26, g.c, g.cm)
		add(b, "Stem", v3(0.025, 0.56, 0.27), g.trim, METAL, at(0.02, -0.02, 0))
	end
	-- it has teeth, and one eye open
	function M.tome.teeth(b, _k, g)
		for i = 0, 3 do
			local y = 0.33 - i * 0.22
			spike(b, at(0.37, y, 0.055) * rz(-90), 0.13, 0.1, 0.05, BONE, SMOOTH)
			spike(b, at(0.37, y - 0.1, -0.055) * rz(-90), 0.11, 0.09, 0.05, BONE, SMOOTH)
		end
		add(b, "Eye", v3(0.26, 0.17, 0.17), g.c, g.cm, at(0.02, 0.1, 0) * CFrame.Angles(0, rad(90), 0), CYL)
	end
	function M.tome.drop(b, _k, g)
		add(b, "Sigil", v3(0.26, 0.24, 0.24), g.c, g.cm, at(0.02, -0.08, 0) * CFrame.Angles(0, rad(90), 0), CYL)
		spike(b, at(0.02, -0.04, 0), 0.22, 0.28, 0.255, g.c, g.cm)
	end
	function M.tome.star(b, _k, g)
		for i = 0, 3 do spike(b, at(0.02, 0, 0) * rz(i * 90), 0.12, i % 2 == 0 and 0.32 or 0.22, 0.26, g.c, g.cm) end
		diamond(b, v3(0.02, 0, 0), 0.14, 0.27, g.c, g.cm)
	end
	-- a headstone
	function M.tome.stone(b, k, g)
		add(b, "Sigil", v3(0.26, 0.3, 0.26), k.stone, MAT.Slate, at(0.02, -0.06, 0))
		add(b, "Sigil", v3(0.26, 0.26, 0.26), k.stone, MAT.Slate, at(0.02, 0.09, 0) * CFrame.Angles(0, rad(90), 0), CYL)
		add(b, "Name", v3(0.16, 0.03, 0.275), g.c, g.cm, at(0.02, 0.07, 0))
		add(b, "Name", v3(0.1, 0.03, 0.275), g.c, g.cm, at(0.02, 0, 0))
	end
	-- a clock with no numbers
	function M.tome.clock(b, _k, g)
		add(b, "Face", v3(0.255, 0.42, 0.42), g.trim, METAL, at(0.02, 0, 0) * CFrame.Angles(0, rad(90), 0), CYL)
		add(b, "Face", v3(0.265, 0.34, 0.34), DARK, METAL, at(0.02, 0, 0) * CFrame.Angles(0, rad(90), 0), CYL)
		seg(b, "Hand", v3(0.02, 0, 0), v3(0.02, 0.14, 0), 0.03, 0.275, Z, g.c, g.cm)
		seg(b, "Hand", v3(0.02, 0, 0), v3(0.12, -0.05, 0), 0.035, 0.275, Z, g.c, g.cm)
	end

	-- ===== scythes: what hangs off or grows on one =====
	-- everything here is added to a finished ScytheModel, whose blade leaves the
	-- haft near the top and reaches out along +X

	function M.scythe.reeds(b, k)
		for i = 0, 2 do rod(b, "Reed", v3(-0.02, 0.36, 0), v3(-0.06 - i * 0.03, 0.5 - i * 0.04, 0), 0.012, k.extraColor, WOODEN) end
		rod(b, "Band", v3(0, 0.35, 0), v3(0, 0.375, 0), 0.06, k.wrap, CLOTH)
	end
	function M.scythe.bell(b, k)
		rod(b, "Cord", v3(-0.05, 0.43, 0), v3(-0.05, 0.37, 0), 0.008, k.wrap, CLOTH)
		rod(b, "Bell", v3(-0.05, 0.32, 0), v3(-0.05, 0.37, 0), 0.045, k.extraColor)
		rod(b, "Lip", v3(-0.05, 0.31, 0), v3(-0.05, 0.325, 0), 0.062, k.extraColor)
		ball(b, "Clapper", v3(-0.05, 0.305, 0), 0.022, k.iron)
	end
	function M.scythe.veil(b, k)
		for i = 0, 2 do
			add(b, "Fog", v3(0.09, 0.06 - i * 0.012, 0.05), k.extraColor, SMOOTH, at(0.1 + i * 0.11, 0.47 - i * 0.012, 0) * rz(-6 - i * 8), ROUND).Transparency = 0.55
		end
	end
	function M.scythe.briar(b, k)
		for i = 0, 5 do
			local side = i % 2 == 0 and 1 or -1
			fang(b, at(side * 0.018, -0.02 + i * 0.066, 0) * rz(side * -30), 0.02, 0.05, 0.014, side, k.extraColor, WOODEN)
		end
		diamond(b, v3(0.04, 0.39, 0), 0.03, 0.012, k.gem, NEON)
	end
	function M.scythe.ribs(b, k)
		for i = 0, 3 do strip(b, arc(-0.03, 0.27 - i * 0.075, 0.06, 60, 210, 2), 0.02, 0.012, 0.02, k.extraColor, SMOOTH) end
		ball(b, "Knuckle", v3(0, 0.5, 0), 0.07, k.extraColor, SMOOTH)
	end
	-- a light on a stalk, hung out before the blade
	function M.scythe.lure(b, k)
		strip(b, { v3(0, 0.48, 0), v3(0.09, 0.58, 0), v3(0.2, 0.6, 0), v3(0.27, 0.55, 0) }, 0.016, 0.01, 0.016, k.iron)
		ball(b, "Lure", v3(0.275, 0.53, 0), 0.055, k.extraColor, NEON)
		for i = 0, 2 do spike(b, at(0.12 + i * 0.075, 0.41 - i * 0.03, 0) * rz(182 - i * 12), 0.024, 0.05, 0.012, BRIGHT, SMOOTH) end
	end
	function M.scythe.stars(b, k)
		for i = 0, 3 do diamond(b, v3(-0.03 + (i % 2) * 0.06, 0.02 + i * 0.09, 0), 0.026 - i * 0.002, 0.03, k.extraColor, NEON) end
		spike(b, at(0, 0.5, 0), 0.05, 0.07, 0.03, k.iron, METAL)
	end
	-- a sun and a moon where haft and blade meet
	function M.scythe.sky(b, k)
		strip(b, arc(-0.06, 0.46, 0.05, 60, 300, 3), 0.022, 0.014, 0.024, k.night, NEON)
		ball(b, "Sun", v3(0, 0.46, 0), 0.075, k.extraColor, NEON)
		for i = 0, 2 do spike(b, at(0, 0.46, 0) * rz(-40 + i * 40) * at(0, 0.035, 0), 0.02, 0.045, 0.014, k.extraColor, NEON) end
	end
	-- a halo behind the haft, and a ribbon
	function M.scythe.halo(b, k)
		strip(b, arc(0, 0.42, 0.1, -90, 270, 8), 0.012, 0.012, 0.014, k.extraColor, NEON)
		add(b, "Ribbon", v3(0.03, 0.14, 0.006), k.wrap, CLOTH, at(-0.03, 0.24, 0) * rz(-10))
	end

	-- ===== the looks ===========================================================
	local LOOKS: { [string]: any } = {
		-- ---- swords ----
		GatewardenSword = { shape = "sword", blade = "straight", w = 0.09, tip = 0.1, guard = "horns", gw = 0.24, steel = rgb(140, 146, 136), edge = rgb(206, 212, 196), metal = rgb(84, 92, 78),
			grip = rgb(58, 66, 48) },
		TidewrackCutlass = { shape = "sword", blade = "curved", w = 0.105, bend = 0.09, taper = 1.05, guard = "basket", gw = 0.26, steel = rgb(98, 148, 146), edge = rgb(214, 240, 226), metal = rgb(122, 92, 60),
			mat = MAT.CorrodedMetal, grip = rgb(40, 74, 80), len = 0.98 },
		CandlewickSaber = { shape = "sword", blade = "candle", w = 0.05, t = 0.03, guard = "disc", gw = 0.26, steel = rgb(238, 224, 190), edge = rgb(255, 244, 214), mat = SMOOTH, metal = BRASS,
			glow = rgb(255, 176, 70), grip = rgb(112, 72, 44), len = 1.06 },
		AshlarSword = { shape = "sword", blade = "block", w = 0.115, t = 0.032, guard = "cross", gw = 0.3, steel = rgb(186, 180, 164), edge = rgb(224, 218, 200), mat = MAT.Limestone, metal = rgb(120, 112, 98),
			glow = rgb(255, 226, 150), grip = rgb(92, 74, 58), len = 1.04 },
		WeepingFalchion = { shape = "sword", blade = "falchion", w = 0.105, guard = "crescent", gw = 0.26, steel = rgb(110, 128, 104), edge = rgb(196, 226, 160), metal = rgb(66, 74, 52), drops = rgb(130, 224, 90),
			grip = rgb(54, 62, 40), gem = rgb(120, 210, 90) },
		Nightjar = { shape = "sword", blade = "feather", w = 0.12, t = 0.022, guard = "wing", gw = 0.3, steel = rgb(74, 66, 104), edge = rgb(120, 108, 164), metal = rgb(44, 38, 64), glow = rgb(170, 150, 255),
			grip = rgb(40, 34, 56), len = 1.08 },
		PerjurersEdge = { shape = "sword", blade = "broken", w = 0.085, guard = "horns", gw = 0.26, h = 0.21, steel = rgb(196, 188, 192), edge = rgb(255, 224, 220), metal = rgb(110, 40, 52), glow = rgb(232, 60, 88),
			grip = RED, len = 1.1 },
		Evenfall = { shape = "sword", blade = "eclipse", w = 0.12, guard = "crescent", gw = 0.34, h = 0.2, steel = rgb(96, 52, 74), edge = rgb(255, 170, 120), metal = rgb(70, 36, 56), glow = rgb(255, 104, 84),
			gem = rgb(255, 180, 110), grip = rgb(52, 28, 44), len = 1.18 },
		Morrowsong = { shape = "sword", blade = "twist", w = 0.085, t = 0.024, guard = "wing", gw = 0.32, steel = rgb(176, 214, 238), edge = rgb(240, 250, 255), metal = rgb(196, 206, 222), glow = rgb(90, 206, 255),
			gem = rgb(130, 220, 255), grip = NAVY, len = 1.12 },

		-- ---- spears ----
		Bargehook = { shape = "spear", head = "bargehook", steel = rgb(120, 112, 100), metal = rgb(92, 78, 64), wood = rgb(132, 112, 84), mat = MAT.CorrodedMetal, len = 1.04 },
		Hayfork = { shape = "spear", head = "hayfork", steel = rgb(150, 146, 134), metal = rgb(96, 84, 66), wood = rgb(178, 146, 92), grip = rgb(150, 120, 70) },
		VigilSpear = { shape = "spear", head = "watch", steel = rgb(176, 186, 210), edge = rgb(224, 232, 250), metal = rgb(66, 76, 104), wood = rgb(62, 58, 70), gem = rgb(190, 214, 255), ribbon = rgb(84, 104, 160), len = 1.04 },
		Heronbeak = { shape = "spear", head = "beak", steel = rgb(222, 200, 130), edge = rgb(236, 244, 248), metal = rgb(86, 118, 136), wood = rgb(120, 140, 150), woodMat = SMOOTH, len = 1.08 },
		SaltmarshTrident = { shape = "spear", head = "trident", steel = rgb(112, 146, 126), edge = rgb(214, 232, 206), metal = rgb(74, 112, 70), mat = MAT.CorrodedMetal, wood = rgb(88, 84, 66), grip = rgb(64, 92, 74), len = 1.04 },
		Pyrelance = { shape = "spear", head = "torch", steel = rgb(255, 170, 70), glow = rgb(255, 106, 40), metal = rgb(52, 42, 42), wood = rgb(70, 40, 34), ribbon = rgb(196, 70, 40), len = 1.1 },
		Thistlecrown = { shape = "spear", head = "thistle", steel = rgb(222, 206, 236), edge = rgb(206, 120, 222), glow = rgb(206, 110, 226), metal = rgb(96, 134, 88), mat = SMOOTH, wood = rgb(104, 124, 84), grip = rgb(120, 70, 132), len = 1.08 },
		Farewell = { shape = "spear", head = "sun", steel = rgb(250, 244, 226), glow = rgb(255, 224, 140), metal = GOLD, wood = rgb(232, 222, 200), woodMat = SMOOTH, grip = rgb(150, 116, 70), ribbon = rgb(250, 240, 214), len = 1.2 },

		-- ---- maces ----
		FencepostClub = { shape = "mace", head = "club", steel = rgb(130, 108, 84), mat = MAT.WoodPlanks, edge = rgb(176, 170, 164), metal = rgb(104, 84, 72), wood = rgb(110, 90, 68) },
		MillstoneMaul = { shape = "mace", head = "wheel", steel = rgb(176, 168, 152), mat = MAT.Concrete, edge = rgb(120, 112, 100), metal = rgb(84, 74, 66), wood = ASH, len = 1.12 },
		BeadlesMace = { shape = "mace", head = "office", steel = rgb(198, 158, 82), edge = rgb(240, 212, 140), metal = rgb(120, 84, 46), wood = rgb(72, 44, 40), grip = rgb(60, 60, 96), len = 1.06 },
		Cairnbreaker = { shape = "mace", head = "cairn", steel = rgb(126, 134, 144), mat = MAT.Slate, metal = rgb(152, 154, 152), edge = rgb(190, 166, 120), wood = rgb(84, 72, 62), len = 1.12 },
		FrostheadMaul = { shape = "mace", head = "ice", steel = rgb(150, 204, 230), mat = MAT.Glacier, edge = rgb(224, 246, 255), metal = rgb(110, 190, 240), wood = rgb(82, 92, 112), grip = NAVY, len = 1.14 },
		SanctuaryMaul = { shape = "mace", head = "door", steel = rgb(136, 90, 56), mat = MAT.WoodPlanks, metal = rgb(206, 178, 110), edge = rgb(255, 238, 180), gem = rgb(255, 236, 160), wood = rgb(110, 96, 80), len = 1.16 },
		Groundswell = { shape = "mace", head = "swell", steel = rgb(134, 98, 66), mat = MAT.Ground, metal = rgb(96, 72, 52), edge = rgb(240, 180, 96), wood = rgb(70, 54, 44), len = 1.2 },
		NinthBell = { shape = "mace", head = "belfry", steel = rgb(232, 182, 80), edge = rgb(255, 226, 140), metal = rgb(74, 52, 44), gem = rgb(255, 240, 170), wood = rgb(58, 40, 40), grip = rgb(130, 40, 36), len = 1.3 },

		-- ---- tomes ----
		FarmersAlmanac = { shape = "tome", cover = rgb(142, 126, 82), trim = rgb(206, 178, 104), sigil = "sun", corners = false, straps = rgb(104, 84, 54) },
		LedgerOfDebts = { shape = "tome", cover = rgb(86, 62, 50), trim = rgb(196, 170, 130), sigil = "lines", gem = rgb(214, 60, 56), clasp = IRON },
		NettleHerbal = { shape = "tome", cover = rgb(72, 100, 58), trim = rgb(178, 206, 120), sigil = "leaf", loose = rgb(140, 180, 90) },
		ToothedBestiary = { shape = "tome", cover = rgb(120, 66, 50), trim = rgb(90, 58, 44), glow = rgb(255, 190, 80), sigil = "teeth", corners = false, pages = rgb(150, 50, 54), len = 1.06 },
		RainwaterHymnal = { shape = "tome", cover = rgb(64, 96, 146), trim = rgb(176, 200, 226), glow = rgb(140, 200, 255), sigil = "drop", pages = rgb(206, 222, 236), clasp = rgb(176, 200, 226) },
		SunkenAtlas = { shape = "tome", cover = rgb(34, 44, 98), trim = rgb(120, 190, 200), glow = rgb(160, 226, 255), sigil = "star", straps = rgb(64, 130, 130), len = 1.1 },
		Necrology = { shape = "tome", cover = rgb(38, 46, 42), trim = rgb(112, 124, 112), glow = rgb(120, 240, 170), sigil = "stone", stone = rgb(130, 138, 134), pages = rgb(196, 204, 184), len = 1.08 },
		UnwrittenHour = { shape = "tome", cover = rgb(64, 44, 112), trim = GOLD, glow = rgb(206, 180, 255), sigil = "clock", loose = rgb(216, 200, 255), pages = rgb(236, 230, 250), len = 1.18 },

		-- ---- wands ----
		ChalkWand = { shape = "wand", head = "chalk", glow = rgb(240, 240, 232), metal = rgb(120, 108, 96), wood = rgb(140, 116, 88), len = 0.94 },
		TuningFork = { shape = "wand", head = "fork", glow = rgb(150, 236, 236), metal = rgb(178, 190, 200), wood = rgb(74, 84, 96) },
		CandlestubWand = { shape = "wand", head = "candle", glow = rgb(255, 180, 80), edge = rgb(246, 232, 200), metal = BRASS, wood = rgb(112, 80, 54) },
		FishboneWand = { shape = "wand", head = "fishbone", kink = true, glow = rgb(70, 220, 210), edge = rgb(228, 230, 210), wood = rgb(196, 198, 176), woodMat = SMOOTH, grip = rgb(40, 84, 88), len = 1.08 },
		MagpieWand = { shape = "wand", head = "plume", glow = rgb(255, 214, 90), edge = rgb(50, 74, 130), metal = rgb(236, 238, 244), wood = rgb(30, 32, 46), len = 1.08 },
		SerpentsTongue = { shape = "wand", head = "serpent", kink = true, glow = rgb(214, 240, 60), edge = rgb(244, 240, 220), metal = rgb(70, 90, 40), wood = rgb(86, 130, 50), woodMat = SMOOTH, len = 1.12 },
		Mirrorquill = { shape = "wand", head = "quill", glow = rgb(206, 216, 255), edge = rgb(236, 240, 255), metal = rgb(176, 184, 214), wood = rgb(116, 122, 160), woodMat = METAL, len = 1.14 },
		Wellspring = { shape = "wand", head = "spring", glow = rgb(120, 240, 255), edge = rgb(60, 200, 236), metal = rgb(130, 146, 156), wood = rgb(60, 116, 130), woodMat = MAT.Slate, len = 1.22 },

		-- ---- staves ----
		DroversCrook = { shape = "staff", head = "drover", glow = rgb(226, 206, 150), metal = rgb(150, 124, 78), wood = rgb(132, 102, 68), grip = rgb(96, 78, 54) },
		ReedwaterStaff = { shape = "staff", head = "reeds", glow = rgb(140, 226, 206), edge = rgb(112, 78, 50), metal = rgb(196, 176, 120), wood = rgb(128, 156, 92), grip = rgb(74, 104, 84), len = 1.02 },
		LamplightersPole = { shape = "staff", head = "lamp", glow = rgb(255, 210, 110), metal = rgb(48, 50, 58), wood = rgb(70, 60, 56), d = 0.026, len = 1.1 },
		AntlerStaff = { shape = "staff", head = "antler", glow = rgb(255, 190, 110), metal = rgb(110, 74, 48), wood = rgb(214, 190, 150), woodMat = SMOOTH, grip = rgb(110, 70, 46), len = 1.06 },
		TidecallersMast = { shape = "staff", head = "mast", glow = rgb(120, 214, 255), edge = rgb(206, 204, 184), metal = rgb(64, 92, 116), wood = rgb(96, 82, 68), grip = rgb(40, 84, 120), len = 1.1 },
		CenserStaff = { shape = "staff", head = "censer", glow = rgb(255, 120, 60), metal = rgb(206, 156, 78), wood = rgb(78, 40, 42), grip = rgb(150, 70, 50), len = 1.08 },
		HoarfrostSpire = { shape = "staff", head = "spire", glow = rgb(196, 232, 250), edge = rgb(240, 252, 255), metal = rgb(150, 178, 200), wood = rgb(120, 144, 170), woodMat = MAT.Glacier, grip = rgb(226, 238, 248), len = 1.14 },
		Worldroot = { shape = "staff", head = "root", kink = true, glow = rgb(120, 240, 110), wood = rgb(96, 72, 48), grip = rgb(70, 116, 54), d = 0.036, len = 1.18 },
		OrreryStaff = { shape = "staff", head = "orrery", glow = rgb(255, 206, 110), edge = rgb(220, 110, 70), gem = rgb(110, 150, 230), metal = GOLD, wood = rgb(40, 44, 78), woodMat = METAL, len = 1.2 },

		-- ---- bows ----
		PoachersBow = { shape = "bow", limb = rgb(84, 74, 50), riser = rgb(58, 52, 38), tips = "hide", tip = rgb(128, 104, 72), thick = 0.046, grip = rgb(48, 46, 34), len = 0.96 },
		Reedsinger = { shape = "bow", limb = rgb(172, 178, 108), riser = rgb(126, 138, 74), tips = "pipes", tip = rgb(208, 206, 146), grip = rgb(84, 104, 58), len = 1.02 },
		KiteBow = { shape = "bow", limb = rgb(206, 176, 124), riser = rgb(246, 236, 214), tips = "kite", tip = rgb(216, 90, 66), thick = 0.032, grip = rgb(170, 70, 54) },
		Widowstring = { shape = "bow", style = "recurve", limb = rgb(64, 42, 56), riser = rgb(40, 28, 38), tips = "braid", tip = rgb(110, 70, 48), gem = rgb(226, 190, 214), string = rgb(120, 78, 54), grip = rgb(96, 40, 66), len = 1.06 },
		Hailcaller = { shape = "bow", style = "recurve", limb = rgb(120, 140, 164), mat = METAL, riser = rgb(80, 96, 122), tips = "hail", tip = rgb(226, 240, 250), gem = rgb(170, 214, 255), glow = rgb(196, 226, 255), len = 1.05 },
		DrownedHarp = { shape = "bow", limb = rgb(40, 112, 110), mat = SMOOTH, riser = rgb(28, 78, 82), tips = "harp", tip = rgb(206, 178, 104), glow = rgb(130, 255, 226), thick = 0.05, len = 1.12 },
		Marrowbow = { shape = "bow", limb = rgb(224, 210, 182), mat = SMOOTH, riser = rgb(190, 172, 142), tips = "ribs", tip = rgb(240, 230, 208), gem = rgb(230, 50, 56), string = rgb(170, 60, 56), thick = 0.046, grip = RED, len = 1.12 },
		LongGoodnight = { shape = "bow", style = "recurve", limb = rgb(38, 40, 92), mat = METAL, riser = rgb(26, 26, 62), tips = "night", tip = rgb(206, 206, 255), gem = rgb(150, 160, 255), glow = rgb(130, 140, 255), thick = 0.052, len = 1.24 },

		-- ---- crossbows ----
		TrappersCrossbow = { shape = "crossbow", wood = rgb(112, 86, 62), metal = rgb(92, 84, 78), limb = rgb(120, 96, 70), limbMat = WOODEN, tip = rgb(170, 164, 156), extra = "jaws", spread = 0.28 },
		CoopersRepeater = { shape = "crossbow", wood = rgb(150, 112, 70), metal = rgb(84, 82, 88), limb = rgb(140, 142, 150), riser = rgb(168, 126, 76), extra = "cask", spread = 0.24, len = 0.94 },
		Ratcatcher = { shape = "crossbow", wood = rgb(82, 76, 68), metal = rgb(120, 116, 108), limb = rgb(134, 130, 122), gem = rgb(255, 90, 70), extra = "cage", spread = 0.3 },
		Gatecrasher = { shape = "crossbow", wood = rgb(104, 64, 44), metal = rgb(62, 58, 60), limb = rgb(90, 88, 94), tip = rgb(176, 130, 90), bolt = rgb(62, 58, 60), extra = "hinge", spread = 0.36, len = 1.12 },
		SpindleRepeater = { shape = "crossbow", wood = rgb(150, 118, 140), metal = rgb(180, 170, 190), limb = rgb(206, 192, 214), riser = rgb(196, 156, 110), gem = rgb(220, 180, 255), extra = "wheel", spread = 0.25, len = 0.98 },
		HangmansLatch = { shape = "crossbow", wood = rgb(74, 58, 46), metal = rgb(70, 66, 66), limb = rgb(110, 90, 68), tip = rgb(150, 40, 40), riser = rgb(196, 172, 126), extra = "noose", spread = 0.33, len = 1.12 },
		Winterbolt = { shape = "crossbow", wood = rgb(92, 120, 150), mat = METAL, metal = rgb(150, 190, 216), limb = rgb(170, 214, 238), limbMat = MAT.Glacier, tip = rgb(230, 248, 255), gem = rgb(120, 206, 255), glow = rgb(170, 230, 255), extra = "icicles", spread = 0.34, len = 1.14 },
		Blackgate = { shape = "crossbow", wood = rgb(40, 28, 34), mat = METAL, metal = rgb(56, 50, 60), limb = rgb(80, 70, 82), tip = rgb(200, 40, 56), glow = rgb(255, 70, 70), extra = "gate", spread = 0.4, len = 1.26 },

		-- ---- daggers ----
		TannersKnife = { shape = "dagger", blade = "falchion", w = 0.15, guard = "none", steel = rgb(156, 150, 142), edge = rgb(214, 208, 198), metal = rgb(120, 92, 64), grip = rgb(134, 98, 66), gripMat = WOODEN },
		StolenMinutes = { shape = "dagger", blade = "clockhand", w = 0.17, guard = "disc", gw = 0.3, steel = rgb(60, 56, 62), edge = rgb(214, 184, 112), metal = BRASS, glow = rgb(255, 236, 170), grip = DARK, len = 1.12 },
		AddersTooth = { shape = "dagger", blade = "curved", w = 0.09, bend = 0.17, taper = 0.5, guard = "crescent", steel = rgb(222, 218, 190), edge = rgb(250, 248, 226), mat = SMOOTH, metal = rgb(120, 124, 54), gem = rgb(196, 206, 60),
			grip = rgb(96, 100, 52), len = 1.08 },
		Lullaby = { shape = "dagger", blade = "leaf", w = 0.11, guard = "wing", gw = 0.26, steel = rgb(176, 168, 220), edge = rgb(236, 230, 255), metal = rgb(110, 100, 160), glow = rgb(190, 170, 255), gem = rgb(206, 190, 255), grip = rgb(72, 62, 110), len = 1.12 },
		CrowFeathers = { shape = "dagger", blade = "feather", w = 0.19, t = 0.03, guard = "none", steel = rgb(38, 40, 56), edge = rgb(84, 92, 130), core = rgb(190, 186, 170), metal = DARK, grip = rgb(56, 48, 48), mat = SMOOTH, len = 1.14 },
		Sleepwalker = { shape = "dagger", blade = "split", w = 0.17, guard = "crescent", steel = rgb(130, 164, 200), edge = rgb(226, 240, 255), metal = rgb(70, 84, 124), glow = rgb(170, 214, 255), gem = rgb(226, 214, 255), grip = NAVY, len = 1.16 },
		TwinRegrets = { shape = "dagger", blade = "pair", w = 0.19, guard = "cross", gw = 0.3, steel = rgb(222, 190, 200), edge = rgb(250, 222, 230), metal = rgb(140, 56, 88), glow = rgb(255, 120, 170), gem = rgb(255, 150, 190), grip = rgb(92, 36, 58), len = 1.16 },
		HalfmoonRing = { shape = "dagger", blade = "halfmoon", h = 0.28, guard = "none", steel = rgb(206, 204, 230), edge = rgb(246, 246, 255), metal = rgb(150, 140, 200), glow = rgb(206, 186, 255), gem = rgb(206, 186, 255), grip = rgb(70, 60, 104), len = 1.14 },
		QuietWord = { shape = "dagger", blade = "needle", w = 0.055, guard = "wing", gw = 0.36, steel = rgb(226, 246, 234), edge = Color3.new(1, 1, 1), metal = rgb(170, 220, 196), glow = rgb(120, 255, 180), guardGem = rgb(150, 255, 200), gem = rgb(190, 255, 220),
			grip = rgb(48, 84, 70), len = 1.3 },

		-- ---- axes ----
		WoodcuttersAxe = { shape = "axe", head = "wedge", steel = rgb(140, 138, 134), edge = rgb(206, 204, 196), metal = rgb(100, 94, 88), wood = rgb(168, 130, 84) },
		ButchersCleaver = { shape = "axe", head = "cleaver", steel = rgb(178, 172, 172), edge = rgb(230, 224, 222), metal = rgb(96, 78, 74), wood = rgb(124, 64, 52), grip = rgb(150, 82, 72), d = 0.055, len = 0.96 },
		Icebreaker = { shape = "axe", head = "pick", steel = rgb(126, 146, 160), edge = rgb(222, 236, 242), metal = rgb(78, 88, 100), wood = rgb(118, 96, 74), ribbon = rgb(200, 90, 60), len = 1.1 },
		Kilnsplitter = { shape = "axe", head = "kiln", steel = rgb(84, 60, 54), mat = MAT.Basalt, metal = rgb(176, 88, 62), glow = rgb(255, 140, 50), wood = rgb(66, 48, 42), len = 1.12 },
		Tuskbiter = { shape = "axe", head = "tusk", steel = rgb(232, 220, 192), edge = rgb(250, 244, 226), metal = rgb(170, 140, 106), mat = SMOOTH, wood = rgb(92, 64, 46), len = 1.08 },
		RookeryAxe = { shape = "axe", head = "wing", steel = rgb(58, 64, 92), metal = rgb(38, 42, 62), glow = rgb(150, 176, 240), mat = SMOOTH, wood = rgb(70, 58, 52), gem = rgb(170, 190, 255), len = 1.14 },
		HeadsmansMercy = { shape = "axe", head = "crescent", steel = rgb(168, 164, 172), edge = rgb(240, 90, 96), glow = rgb(240, 60, 70), metal = rgb(60, 48, 52), wood = rgb(42, 30, 32), grip = RED, ribbon = rgb(150, 26, 40), len = 1.22 },
		Kingfeller = { shape = "axe", head = "crowned", r = 0.29, steel = rgb(236, 206, 130), glow = rgb(255, 176, 60), metal = GOLD, gem = rgb(230, 60, 80), wood = rgb(84, 34, 38), grip = rgb(140, 40, 44), len = 1.28 },

		-- ---- guns ----
		TinkersPistol = { shape = "gun", barrel = "kettle", metal = rgb(190, 128, 82), trim = rgb(220, 190, 120), wood = rgb(110, 78, 50) },
		PowderAndPrayer = { shape = "gun", barrel = "beads", metal = rgb(120, 116, 118), trim = rgb(206, 190, 150), gem = rgb(170, 190, 255), wood = rgb(150, 112, 78), len = 1.06 },
		Pepperbox = { shape = "gun", barrel = "pepper", metal = rgb(110, 96, 92), trim = rgb(206, 120, 80), frame = rgb(140, 100, 82), wood = rgb(86, 50, 40), len = 1.02 },
		LodestonePistol = { shape = "gun", barrel = "magnet", metal = rgb(74, 74, 92), trim = rgb(150, 146, 170), shoe = rgb(196, 56, 60), glow = rgb(180, 150, 255), wood = rgb(58, 52, 76), len = 1.08 },
		Longsight = { shape = "gun", barrel = "lens", metal = rgb(84, 104, 108), trim = BRASS, glow = rgb(176, 250, 236), wood = rgb(98, 70, 50), len = 1.3 },
		MournersBlunderbuss = { shape = "gun", barrel = "horn", metal = rgb(96, 90, 108), trim = rgb(160, 150, 176), ribbon = rgb(26, 22, 32), wood = rgb(54, 40, 46), len = 1.2 },
		Foxfire = { shape = "gun", barrel = "wisp", metal = rgb(56, 82, 74), trim = rgb(120, 160, 130), glow = rgb(90, 255, 190), frame = rgb(44, 66, 60), wood = rgb(70, 60, 46), len = 1.14 },
		LongFuse = { shape = "gun", barrel = "fuse", metal = rgb(74, 40, 42), trim = rgb(226, 170, 80), frame = rgb(110, 34, 36), glow = rgb(255, 96, 60), cord = rgb(214, 196, 160), wood = rgb(48, 26, 28), len = 1.3 },

		-- ---- scythes ----
		ReedCutter = { shape = "scythe", wood = rgb(150, 138, 92), iron = rgb(110, 110, 92), steel = rgb(146, 150, 132), edge = rgb(214, 220, 190), wrap = rgb(96, 110, 60), radius = 4.8, from = 98, to = 58, width = 0.42,
			back = "none", extra = "reeds", extraColor = rgb(176, 184, 112), len = 0.98 },
		Gleaner = { shape = "scythe", wood = rgb(168, 130, 82), iron = rgb(110, 86, 60), steel = rgb(170, 162, 146), edge = rgb(230, 220, 190), wrap = rgb(140, 70, 44), radius = 2.2, from = 116, to = 14, width = 0.48,
			back = "none", extra = "bell", extraColor = rgb(222, 178, 96), len = 0.98 },
		Fogcutter = { shape = "scythe", wood = rgb(120, 130, 138), woodMat = SMOOTH, iron = rgb(84, 94, 104), steel = rgb(176, 190, 200), edge = rgb(236, 244, 248), wrap = rgb(96, 110, 122), radius = 3.8, from = 102, to = 40, width = 0.66,
			back = "tang", extra = "veil", extraColor = rgb(214, 226, 234), len = 1.04 },
		Briarsweep = { shape = "scythe", wood = rgb(88, 62, 48), iron = rgb(70, 54, 46), steel = rgb(128, 92, 88), edge = rgb(230, 160, 150), wrap = rgb(74, 96, 52), radius = 2.7, from = 110, to = 6, width = 0.58,
			back = "none", extra = "briar", extraColor = rgb(112, 146, 72), gem = rgb(230, 70, 96), len = 1.04 },
		Bonemeal = { shape = "scythe", wood = rgb(220, 206, 172), woodMat = SMOOTH, iron = rgb(184, 166, 130), steel = rgb(236, 226, 200), steelMat = SMOOTH, edge = rgb(255, 250, 234), wrap = rgb(120, 92, 66), radius = 3.1, from = 106, to = 30,
			width = 0.78, segments = 4, back = "none", extra = "ribs", extraColor = rgb(240, 230, 206), len = 1.06 },
		Lanternjaw = { shape = "scythe", wood = rgb(34, 58, 74), iron = rgb(28, 44, 58), steel = rgb(54, 92, 110), edge = rgb(100, 220, 236), edgeMat = NEON, wrap = rgb(20, 36, 48), radius = 2.9, from = 104, to = 26, width = 0.8, segments = 4,
			back = "none", extra = "lure", extraColor = rgb(236, 255, 160), len = 1.1 },
		Nightmower = { shape = "scythe", wood = rgb(40, 30, 62), iron = rgb(56, 44, 84), steel = rgb(66, 48, 110), edge = rgb(170, 120, 255), edgeMat = NEON, wrap = rgb(26, 20, 40), radius = 4.2, from = 98, to = 48, width = 0.7,
			back = "hook", extra = "stars", extraColor = rgb(214, 200, 255), len = 1.12 },
		Equinox = { shape = "scythe", wood = rgb(236, 224, 196), woodMat = SMOOTH, iron = GOLD, steel = rgb(48, 50, 104), edge = rgb(255, 214, 110), edgeMat = NEON, wrap = rgb(60, 64, 130), radius = 2.6, from = 114, to = 2, width = 0.72, segments = 4,
			back = "none", extra = "sky", extraColor = rgb(255, 216, 100), night = rgb(160, 170, 255), len = 1.18 },
		KindlyReaper = { shape = "scythe", wood = rgb(228, 236, 230), woodMat = SMOOTH, iron = rgb(170, 200, 188), steel = rgb(196, 226, 214), edge = rgb(190, 255, 226), edgeMat = NEON, wrap = rgb(96, 140, 124), radius = 3.4, from = 104, to = 32,
			width = 0.9, segments = 4, back = "none", extra = "halo", extraColor = rgb(200, 255, 232), len = 1.16 },
	}

	return { MORE = M, LOOKS = LOOKS }
end
