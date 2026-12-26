// Duskfall: paints the pictures the ability effects use (see Client/FxKit.lua).
// node tools/fx/textures.js <out folder> [name,name]   needs nothing but Node.
//   fireball, flame, smoke   8 x 8 flipbooks, from a small fluid simulation
//   scorch, magma, cracks, frost, rune, shock, swirl   flat pictures for the ground
//   bolt, streak, slash, ember, wisp, glow   sprites and beams
//   lava   the meteor's skin (see lava_ball.lua)
const fs = require("fs"), path = require("path"), zlib = require("zlib")
const out = process.argv[2], only = process.argv[3] && process.argv[3].split(",")

// ---------- PNG ----------
const crcT = new Int32Array(256)
for (let n = 0; n < 256; n++) { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; crcT[n] = c }
function crc(b) { let c = -1; for (let i = 0; i < b.length; i++) c = crcT[(c ^ b[i]) & 255] ^ (c >>> 8); return (c ^ -1) >>> 0 }
function chunk(t, d) { const b = Buffer.alloc(12 + d.length); b.writeUInt32BE(d.length, 0); b.write(t, 4, "ascii"); d.copy(b, 8); b.writeUInt32BE(crc(b.subarray(4, 8 + d.length)), 8 + d.length); return b }
function save(name, w, h, px) { // px(x, y) -> [r, g, b, a], 0..1
	const raw = Buffer.alloc((w * 4 + 1) * h)
	for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
		const c = px(x, y), o = y * (w * 4 + 1) + 1 + x * 4
		for (let i = 0; i < 4; i++) raw[o + i] = Math.max(0, Math.min(255, Math.round(c[i] * 255)))
	}
	const hd = Buffer.alloc(13); hd.writeUInt32BE(w, 0); hd.writeUInt32BE(h, 4); hd[8] = 8; hd[9] = 6
	fs.writeFileSync(path.join(out, name + ".png"), Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", hd), chunk("IDAT", zlib.deflateSync(raw, { level: 9 })), chunk("IEND", Buffer.alloc(0))]))
	console.log(name)
}

// ---------- helpers ----------
let seed = 7
const rnd = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 4294967296 }
const clamp = (x, a = 0, b = 1) => Math.max(a, Math.min(b, x))
const smooth = (a, b, x) => { const t = clamp((x - a) / (b - a)); return t * t * (3 - 2 * t) }
const mix = (a, b, t) => a + (b - a) * t
const hash = (x, y, s) => { let h = Math.imul(x, 374761393) + Math.imul(y, 668265263) + Math.imul(s, 1274126177); h = Math.imul(h ^ (h >>> 13), 1274126177); return ((h ^ (h >>> 16)) >>> 0) / 4294967296 }
function noise(x, y, s = 0) {
	const xi = Math.floor(x), yi = Math.floor(y), u = x - xi, v = y - yi, a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v)
	return mix(mix(hash(xi, yi, s), hash(xi + 1, yi, s), a), mix(hash(xi, yi + 1, s), hash(xi + 1, yi + 1, s), a), b)
}
function fbm(x, y, s = 0, o = 5) { let v = 0, k = 0.5, t = 0; for (let i = 0; i < o; i++) { v += noise(x, y, s + i) * k; t += k; x *= 2.03; y *= 2.03; k *= 0.5 } return v / t }
// how far to the nearest wall between cells, and which cell
function cells(x, y, s) {
	const xi = Math.floor(x), yi = Math.floor(y); let bx = 0, by = 0, best = 9, id = 0
	for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) {
		const px = xi + i + hash(xi + i, yi + j, s) - x, py = yi + j + hash(xi + i, yi + j, s + 9) - y, d = px * px + py * py
		if (d < best) { best = d; bx = px; by = py; id = hash(xi + i, yi + j, s + 5) }
	}
	let edge = 9
	for (let j = -2; j <= 2; j++) for (let i = -2; i <= 2; i++) {
		const px = xi + i + hash(xi + i, yi + j, s) - x, py = yi + j + hash(xi + i, yi + j, s + 9) - y, dx = px - bx, dy = py - by, l = Math.hypot(dx, dy)
		if (l > 1e-4) edge = Math.min(edge, ((px + bx) / 2) * (dx / l) + ((py + by) / 2) * (dy / l))
	}
	return [edge, id]
}
// the colours of heat: 0 dark red, 1 white-hot
function heat(t) {
	t = clamp(t)
	return [clamp(0.25 + t * 1.6), clamp(Math.pow(t, 1.5) * 1.15), clamp(Math.pow(t, 3.6) * 1.05)]
}
// a picture from the middle out: fn(dx, dy, r, angle, x, y), r = 1 at the edge
function disc(name, size, fn) {
	save(name, size, size, (x, y) => { const dx = (x + 0.5) / size * 2 - 1, dy = (y + 0.5) / size * 2 - 1; return fn(dx, dy, Math.hypot(dx, dy), Math.atan2(dy, dx)) })
}

// ---------- fluid ----------
class Fluid {
	constructor(n) { this.n = n; for (const k of ["u", "v", "u2", "v2", "d", "t", "s", "p", "div", "w"]) this[k] = new Float32Array(n * n) }
	at(f, x, y) {
		const n = this.n; x = clamp(x, 0.5, n - 1.5); y = clamp(y, 0.5, n - 1.5)
		const i = x | 0, j = y | 0, a = x - i, b = y - j, o = j * n + i
		return (f[o] * (1 - a) + f[o + 1] * a) * (1 - b) + (f[o + n] * (1 - a) + f[o + n + 1] * a) * b
	}
	move(f, dt, keep) { const n = this.n, r = this.s; for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) { const o = y * n + x; r[o] = this.at(f, x - dt * this.u[o], y - dt * this.v[o]) * keep } f.set(r) }
	step(dt, { lift, swirl, keepD, keepT, puff, iters = 24 }) {
		const n = this.n, { u, v, d, t, p, div, w } = this
		for (let y = 1; y < n - 1; y++) for (let x = 1; x < n - 1; x++) { const o = y * n + x; w[o] = (v[o + 1] - v[o - 1] - u[o + n] + u[o - n]) * 0.5 }
		for (let y = 2; y < n - 2; y++) for (let x = 2; x < n - 2; x++) {
			const o = y * n + x, gx = (Math.abs(w[o + 1]) - Math.abs(w[o - 1])) * 0.5, gy = (Math.abs(w[o + n]) - Math.abs(w[o - n])) * 0.5, l = Math.hypot(gx, gy) + 1e-5
			u[o] += dt * swirl * (gy / l) * w[o]; v[o] -= dt * swirl * (gx / l) * w[o]
			v[o] -= dt * lift * t[o]
		}
		for (let y = 1; y < n - 1; y++) for (let x = 1; x < n - 1; x++) { const o = y * n + x; div[o] = (u[o + 1] - u[o - 1] + v[o + n] - v[o - n]) * 0.5 - (puff ? puff * t[o] : 0) }
		p.fill(0)
		for (let k = 0; k < iters; k++) for (let y = 1; y < n - 1; y++) for (let x = 1; x < n - 1; x++) { const o = y * n + x; p[o] = mix(p[o], (p[o - 1] + p[o + 1] + p[o - n] + p[o + n] - div[o]) * 0.25, 1.6) }
		for (let y = 1; y < n - 1; y++) for (let x = 1; x < n - 1; x++) { const o = y * n + x; u[o] -= (p[o + 1] - p[o - 1]) * 0.5; v[o] -= (p[o + n] - p[o - n]) * 0.5 }
		this.u2.set(u); this.v2.set(v)
		for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) { const o = y * n + x, bx = x - dt * this.u2[o], by = y - dt * this.v2[o]; u[o] = this.at(this.u2, bx, by) * 0.995; v[o] = this.at(this.v2, bx, by) * 0.995 }
		this.move(d, dt, keepD); this.move(t, dt, keepT)
	}
}
const CELL = 128, GRID = 8
function flipbook(name, frames, px) { // px(frame, x, y): frame {d, t}
	save(name, CELL * GRID, CELL * GRID, (x, y) => {
		const f = frames[Math.floor(y / CELL) * GRID + Math.floor(x / CELL)], cx = x % CELL, cy = y % CELL
		const e = smooth(0, 9, Math.min(cx, cy, CELL - 1 - cx, CELL - 1 - cy)) // nothing touches its cell's edge
		const c = px(f, cx, cy); c[3] *= e; return c
	})
}
const shot = f => ({ d: Float32Array.from(f.d), t: Float32Array.from(f.t) })

function noise3(x, y, z, s) { const k = Math.floor(z), f = z - k, a = f * f * (3 - 2 * f); return mix(noise(x, y, s + k * 13), noise(x, y, s + (k + 1) * 13), a) }
function fbm3(x, y, z, s, o = 4) { let v = 0, k = 0.5, t = 0; for (let i = 0; i < o; i++) { v += noise3(x, y, z, s + i * 131) * k; t += k; x *= 2.07; y *= 2.07; z *= 1.6; k *= 0.52 } return v / t }
// a cloud of lumps that swells and wears away; tint(depth, light, age, noise)
function billow(name, tint, s, soft) {
	const field = (x, y, t) => {
		const X = x / 64 - 1, Y = y / 64 - 1, grow = 0.42 + 0.5 * Math.pow(t, 0.45), r = Math.hypot(X, Y) / grow
		const wx = X / grow * 1.5 + 20, wy = Y / grow * 1.5 + 20 + t * 0.7, w = (fbm3(wx, wy, t * 2, s + 700, 2) - 0.5) * 0.9
		const n = fbm3(wx * 1.5 + w, wy * 1.5 - w, t * 3.2, s), lump = 1 - Math.abs(fbm3(wx * 1.1 - w, wy * 1.1 + w, t * 2.4, s + 900, 3) * 2 - 1)
		return [1 - r + (n - 0.5) * 0.95 + (lump - 0.6) * 0.5, n]
	}
	const W = CELL * GRID, V = new Float32Array(W * W), N = new Float32Array(W * W)
	for (let y = 0; y < W; y++) for (let x = 0; x < W; x++) { const [v, n] = field(x % CELL, y % CELL, (Math.floor(y / CELL) * GRID + Math.floor(x / CELL)) / 63); V[y * W + x] = v; N[y * W + x] = n }
	save(name, W, W, (x, y) => {
		const cx = x % CELL, cy = y % CELL, t = (Math.floor(y / CELL) * GRID + Math.floor(x / CELL)) / 63, v = V[y * W + x], g = (a, b) => V[(y - cy + clamp(cy + b, 0, 127)) * W + x - cx + clamp(cx + a, 0, 127)]
		const lit = clamp(0.62 + (g(1, 4) - g(-1, -4)) * 0.75 + (g(0, 9) - g(0, -9)) * 0.3 + (N[y * W + x] - 0.5) * 0.5, 0.12, 1)
		const worn = 0.04 + t * t * 0.62, c = tint(v, lit, t, N[y * W + x])
		return [c[0], c[1], c[2], smooth(worn, worn + 0.42 * soft, v) * smooth(1, 0.55, t) * smooth(0, 8, Math.min(cx, cy, 127 - cx, 127 - cy))]
	})
}
// a crust of rock over molten lava, on a ball: [height 0..1, heat, shade] at a direction
function crust(X, Y, Z) {
	const w = (fbm3(X * 3 + 9, Y * 3 + 9, Z * 3 + 9, 301, 3) - 0.5) * 0.5; X += w; Y += w * 0.7; Z -= w
	const wall = (q, s) => { // to the nearest wall between cells, in three dimensions
		const x = X * q + 50, y = Y * q + 50, z = Z * q + 50, a = Math.floor(x), b = Math.floor(y), c = Math.floor(z); let d1 = 9, d2 = 9
		for (let k = -1; k <= 1; k++) for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) { const u = a + i, v = b + j, m = c + k, d = Math.hypot(u + hash(u, v, m * 7 + s) - x, v + hash(u, v, m * 7 + s + 1) - y, m + hash(u, v, m * 7 + s + 2) - z); if (d < d1) { d2 = d1; d1 = d } else if (d < d2) d2 = d }
		return d2 - d1
	}
	const big = wall(2.1, 11), small = wall(5.2, 29), n = fbm3(X * 7 + 9, Y * 7 + 9, Z * 7 + 9, 311, 4), patch = smooth(0.42, 0.62, fbm3(X * 1.5 + 9, Y * 1.5 + 9, Z * 1.5 + 9, 331, 2))
	const seam = Math.max(smooth(0.15, 0.015, big + (n - 0.5) * 0.14), smooth(0.1, 0.01, small + (n - 0.5) * 0.1) * patch * 0.8)
	return [clamp((1 - seam) * (0.62 + 0.5 * n)), seam, n]
}
const make = {
	// the ball's own pictures: colour, bumps, roughness, and what glows
	lava() {
		const W = 1024, H = 512, T = [new Float32Array(W * H), new Float32Array(W * H), new Float32Array(W * H)]
		for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) { const a = (x + 0.5) / W * 6.283185, b = (y + 0.5) / H * 3.141593, c = crust(Math.sin(b) * Math.cos(a), Math.cos(b), Math.sin(b) * Math.sin(a)); for (let i = 0; i < 3; i++) T[i][y * W + x] = c[i] }
		const at = (f, x, y) => f[clamp(y, 0, H - 1) * W + (x + W) % W]
		save("lava_color", W, H, (x, y) => { const h = at(T[0], x, y), s = at(T[1], x, y), n = at(T[2], x, y), g = heat(0.16 + s * s * 0.62 * (0.5 + 0.9 * n)), r = 0.05 + 0.2 * n * h, k = smooth(0.12, 0.6, s); return [mix(r * 1.12, g[0], k), mix(r * 0.98, g[1], k), mix(r * 0.92, g[2], k), 1] })
		save("lava_normal", W, H, (x, y) => { const dx = (at(T[0], x - 1, y) - at(T[0], x + 1, y)) * 2.6, dy = (at(T[0], x, y - 1) - at(T[0], x, y + 1)) * 2.6, l = Math.hypot(dx, dy, 1); return [dx / l * 0.5 + 0.5, -dy / l * 0.5 + 0.5, 1 / l * 0.5 + 0.5, 1] })
		save("lava_rough", W, H, (x, y) => { const v = 0.95 - 0.3 * at(T[1], x, y); return [v, v, v, 1] })
		save("lava_glow", W, H, (x, y) => { const s = at(T[1], x, y), v = smooth(0.1, 0.8, s) * (0.55 + 0.6 * at(T[2], x, y)); return [v, v, v, 1] })
	},
	// a blast: a hot ball that boils, cools from the outside in and goes to smoke
	fireball() {
		billow("fireball", (v, l, t, k) => {
			const hot = clamp(v * 0.95 + 0.3 - t * 1.15 + (k - 0.5) * 1.5), h = heat(hot), f = smooth(0.08, 0.42, hot), s = 0.05 + 0.2 * l
			return [mix(s, h[0], f), mix(s * 0.94, h[1], f), mix(s * 0.9, h[2], f)]
		}, 11, 0.72)
	},
	// a flame that burns on: the end melts into the start
	flame() {
		const f = new Fluid(CELL), n = CELL, all = []
		for (let i = 0; i < 64 + 100; i++) {
			for (let k = 0; k < 2; k++) {
				for (let y = 94; y < 118; y++) for (let x = 14; x < 114; x++) {
					const r = Math.hypot((x - 64) / 42, (y - 107) / 9), o = y * n + x, b = smooth(1, 0.35, r) * smooth(0.25, 0.8, noise(x / 11 + 3, i * 0.16, 5)) * 1.25
					f.t[o] = Math.max(f.t[o], b); f.d[o] = Math.max(f.d[o], b)
				}
				f.step(0.6, { lift: 0.62, swirl: 0.62, keepD: 0.97, keepT: 0.955, puff: 0.035 })
			}
			if (i >= 80) all.push(shot(f))
		}
		const frames = []
		for (let i = 0; i < 64; i++) {
			const a = all[i], k = i < 20 ? 1 - i / 20 : 0, b = all[Math.min(all.length - 1, i + 64)] || a
			frames.push({ t: a.t.map((v, o) => mix(v, b.t[o], k)), d: a.d.map((v, o) => mix(v, b.d[o], k)) })
		}
		flipbook("flame", frames, (g, x, y) => { const o = y * CELL + x, t = g.t[o], h = heat(0.12 + t * 1.15); return [h[0], h[1], h[2], smooth(0.04, 0.5, t)] })
	},
	// a puff that rolls out and thins, lit from above. White: it takes any colour
	smoke() { billow("smoke", (v, l) => [l, l, l], 57, 1) },
	// what a blast leaves: burnt ground, blackest in the middle, flung outward
	scorch() {
		disc("scorch", 512, (dx, dy, r, a) => {
			const rays = fbm(Math.cos(a) * 5 + 9, Math.sin(a) * 5 + 9, 31, 4), k = fbm(dx * 9 + 20, dy * 9 + 20, 33), edge = 0.5 + rays * 0.62
			const m = smooth(edge, edge * 0.45, r + (k - 0.5) * 0.24) * smooth(1, 0.86, r), c = 0.03 + 0.1 * k * smooth(0.1, 0.8, r)
			return [c * 1.15, c * 0.98, c * 0.88, clamp(m * (0.72 + 0.5 * k))]
		})
	},
	// molten rock showing through broken ground
	magma() {
		disc("magma", 512, (dx, dy, r, a) => {
			const wx = dx + (fbm(dx * 6 + 5, dy * 6 + 5, 41) - 0.5) * 0.22, wy = dy + (fbm(dx * 6 + 40, dy * 6 + 5, 42) - 0.5) * 0.22
			const e = Math.min(cells(wx * 4.2 + 30, wy * 4.2 + 30, 43)[0], cells(wx * 9 + 30, wy * 9 + 30, 47)[0] * 0.62 + 0.035)
			const reach = 0.55 + 0.4 * fbm(Math.cos(a) * 3 + 9, Math.sin(a) * 3 + 9, 45), near = smooth(reach, reach * 0.25, r)
			const wide = mix(0.012, 0.085, near), core = smooth(wide, wide * 0.2, e) * near, glow = Math.exp(-e * 15) * near * 0.5
			const pool = smooth(0.2, 0.06, r + (fbm(dx * 8 + 3, dy * 8 + 3, 49) - 0.5) * 0.2), t = clamp(core * 0.62 + near * core * 0.35 + pool * (0.45 + 0.6 * fbm(dx * 14 + 7, dy * 14 + 7, 50)))
			const h = heat(Math.max(t, glow * 0.5)); return [h[0], h[1], h[2], clamp(Math.max(core, glow, pool)) * smooth(1, 0.85, r)]
		})
	},
	// broken stone: dark cracks with a pale chipped lip
	cracks() {
		const lines = [], grow = (x, y, a, w, len) => { const a0 = a; // a crack that wanders and forks
			for (let i = 0; i < len; i++) {
				const nx = x + Math.cos(a) * 0.06, ny = y + Math.sin(a) * 0.06; lines.push([x, y, nx, ny, w]); x = nx; y = ny
				a = a0 + (rnd() - 0.5) * 1.5; w *= 0.94; if (rnd() < 0.24 && w > 0.005) grow(x, y, a0 + (rnd() < 0.5 ? 0.95 : -0.95), w * 0.65, len * 0.45 | 0)
				if (Math.hypot(x, y) > 0.95) return
			}
		}
		seed = 77; for (let i = 0; i < 11; i++) { const a = i / 11 * 6.283 + rnd() * 0.4; grow(Math.cos(a) * 0.05, Math.sin(a) * 0.05, a, 0.024, 17) }
		disc("cracks", 512, (dx, dy, r) => {
			let d = 9, lip = 9; const wob = (fbm(dx * 30 + 9, dy * 30 + 9, 51) - 0.5) * 0.012
			for (const [x0, y0, x1, y1, w] of lines) {
				if (Math.abs(x0 - dx) > 0.12 || Math.abs(y0 - dy) > 0.12) continue
				const lx = x1 - x0, ly = y1 - y0, t = clamp(((dx - x0) * lx + (dy - y0) * ly) / (lx * lx + ly * ly)), px = dx - x0 - lx * t, py = dy - y0 - ly * t
				d = Math.min(d, Math.hypot(px, py) - w); lip = Math.min(lip, Math.hypot(px - 0.007, py - 0.007) - w)
			}
			d += wob; lip += wob
			const pit = smooth(0.16, 0.02, r + (fbm(dx * 12 + 3, dy * 12 + 3, 52) - 0.5) * 0.14), dark = Math.max(smooth(0.006, -0.004, d), pit * 0.85), pale = smooth(0.01, 0, lip) * (1 - dark)
			const c = mix(0.62, 0.05, clamp(dark * 1.2)); return [c, c * 0.93, c * 0.86, clamp(dark + pale * 0.45) * smooth(1, 0.85, r)]
		})
	},
	// ice over stone: a cracked skin of it, rimed white, with needles at the edge
	frost() {
		disc("frost", 1024, (dx, dy, r, a) => {
			const needles = (n, s) => { const u = (a / 6.2832 + 0.5) * n, i = Math.floor(u), t = 1 - Math.abs(u - i - 0.5) * 2; return Math.pow(t, 0.8) * Math.pow(hash(i, 3, s), 1.6) }
			const lobe = fbm(Math.cos(a) * 2.2 + 9, Math.sin(a) * 2.2 + 9, 65, 4), edge = 0.5 + 0.3 * lobe + Math.max(needles(150, 5) * 0.2, needles(61, 9) * 0.3, needles(330, 13) * 0.1)
			const m = smooth(edge, edge - 0.03, r), depth = smooth(0, 0.42, edge - r), k = fbm(dx * 7 + 9, dy * 7 + 9, 63), fine = fbm(dx * 40 + 9, dy * 40 + 9, 66, 3)
			const wx = dx + (k - 0.5) * 0.16, wy = dy + (k - 0.5) * 0.16, big = cells(wx * 4 + 20, wy * 4 + 20, 64), small = cells(wx * 13 + 20, wy * 13 + 20, 68)
			const crack = smooth(0.022, 0.002, big[0]) * 0.9 + smooth(0.03, 0.004, small[0]) * 0.28, rime = smooth(0.55, 0.05, depth) * (0.35 + 0.8 * fine) + smooth(0.52, 0.72, k) * 0.35 * fine * 1.6
			const w = clamp(0.12 + crack + rime + big[1] * 0.14), body = 0.42 + 0.22 * big[1] + 0.2 * k
			return [mix(0.3, 1, w), mix(0.58, 1, w), mix(0.82, 1, w), clamp(m * (body + w * 0.5))]
		})
	},
	// a summoner's circle, chalked and glowing. White: it takes the caster's colour
	rune() {
		const N = 1024, ink = new Float32Array(N * N)
		const dab = (x, y, w) => { const X = (x + 1) / 2 * N, Y = (y + 1) / 2 * N, R = w / 2 * N; for (let j = Math.max(0, Y - R - 1 | 0); j <= Math.min(N - 1, Y + R + 1); j++) for (let i = Math.max(0, X - R - 1 | 0); i <= Math.min(N - 1, X + R + 1); i++) { const o = j * N + i; ink[o] = Math.max(ink[o], smooth(R + 0.8, R - 0.8, Math.hypot(i - X, j - Y))) } }
		const line = (x0, y0, x1, y1, w) => { const n = Math.ceil(Math.hypot(x1 - x0, y1 - y0) * N / 3); for (let i = 0; i <= n; i++) dab(mix(x0, x1, i / n), mix(y0, y1, i / n), w) }
		const ring = (r, w) => { for (let i = 0; i < 2400; i++) dab(Math.cos(i / 2400 * 6.2832) * r, Math.sin(i / 2400 * 6.2832) * r, w) }
		const P = (r, a) => [Math.cos(a) * r, Math.sin(a) * r]
		ring(0.93, 0.013); ring(0.89, 0.005); ring(0.72, 0.008); ring(0.32, 0.008); ring(0.28, 0.004)
		for (let k = 0; k < 2; k++) for (let i = 0; i < 4; i++) { const a = i * 1.5708 + k * 0.7854; line(...P(0.72, a), ...P(0.72, a + 1.5708), 0.007) }
		for (let i = 0; i < 8; i++) { const [x, y] = P(0.72, i * 0.7854); for (let j = 0; j < 200; j++) dab(x + Math.cos(j / 200 * 6.2832) * 0.055, y + Math.sin(j / 200 * 6.2832) * 0.055, 0.007) }
		seed = 4242
		for (let i = 0; i < 24; i++) { // letters nobody reads, between the rings: a stem and two or three strokes
			const a = i / 24 * 6.2832, at = (u, v) => P(0.805 + v * 0.05, a + u * 0.045); line(...at(0, -1), ...at(0, 1), 0.008)
			for (let s = 0; s < 2 + (rnd() * 2 | 0); s++) { const y = rnd() * 2 - 1, side = rnd() < 0.5 ? -1 : 1; line(...at(0, y), ...at(side, clamp(y + (rnd() - 0.5) * 1.6, -1, 1)), 0.007) }
		}
		for (let i = 0; i < 12; i++) line(...P(0.34, i * 0.5236), ...P(i % 2 ? 0.39 : 0.45, i * 0.5236), 0.006)
		let b = Float32Array.from(ink); const R = 12 // the glow about the lines
		for (let pass = 0; pass < 2; pass++) for (const s of [1, N]) { const c = new Float32Array(N * N); for (let j = 0; j < N; j++) { let sum = 0; const o = s === 1 ? j * N : j; for (let i = -R; i < N; i++) { if (i + R < N) sum += b[o + (i + R) * s]; if (i - R - 1 >= 0) sum -= b[o + (i - R - 1) * s]; if (i >= 0) c[o + i * s] = sum / (2 * R + 1) } } b = c }
		save("rune", N, N, (x, y) => { const o = y * N + x, worn = 0.45 + 0.75 * fbm(x / 26, y / 26, 71); return [1, 1, 1, clamp(ink[o] * worn + b[o] * 0.75)] })
	},
	// a ring of dust and pushed air
	shock() {
		disc("shock", 512, (dx, dy, r, a) => {
			const k = fbm(Math.cos(a) * 6 + 9, Math.sin(a) * 6 + r * 4 + 9, 81), n = fbm(Math.cos(a) * 16 + 40, Math.sin(a) * 16 + r * 7 + 9, 82), R = r + (k - 0.5) * 0.12
			const v = smooth(0.5, 0.86, R) * smooth(0.97, 0.88, R) * (0.25 + 1.1 * n) + smooth(0.05, 0.02, Math.abs(R - 0.88)) * 0.55 * n
			return [1, 1, 1, clamp(v) * smooth(1, 0.94, r)]
		})
	},
	// wind going round: long torn streaks along a spiral
	swirl() {
		disc("swirl", 512, (dx, dy, r, a) => {
			const s = a + Math.log(r + 0.05) * 1.7, k = fbm(Math.cos(s) * 1.6 + 9, Math.sin(s) * 1.6 + r * 15, 91, 5), f = fbm(Math.cos(s) * 2.6 + 30, Math.sin(s) * 2.6 + r * 38, 95, 4)
			return [1, 1, 1, clamp(smooth(0.5, 0.78, k) * 0.9 + smooth(0.56, 0.75, f) * 0.6) * smooth(0.98, 0.72, r) * smooth(0.12, 0.42, r)]
		})
	},
	// lightning along a beam, three forks to a strip
	bolt() {
		const W = 1024, H = 256, light = new Float32Array(W * H); seed = 99
		const arc = (x0, y0, x1, y1, w, depth) => {
			let s0 = 0, pts = [[x0, y0], [x1, y1]], j = Math.hypot(x1 - x0, y1 - y0) * 0.17
			for (let k = 0; k < 7; k++) { const q = [pts[0]]; for (let i = 1; i < pts.length; i++) { const a = pts[i - 1], b = pts[i]; q.push([(a[0] + b[0]) / 2 + (rnd() - 0.5) * j * 0.5, clamp((a[1] + b[1]) / 2 + (rnd() - 0.5) * j, 26, H - 26)], b) } pts = q; j *= 0.55 }
			for (let i = 1; i < pts.length; i++) {
				const [ax, ay] = pts[i - 1], [bx, by] = pts[i], n = Math.max(1, Math.ceil(Math.hypot(bx - ax, by - ay) / 1.5) + 0 * s0++)
				for (let s = 0; s < n; s++) { const x = mix(ax, bx, s / n), y = mix(ay, by, s / n), R = 26; for (let v = Math.max(0, y - R | 0); v < Math.min(H, y + R); v++) for (let u = Math.max(0, x - R | 0); u < Math.min(W, x + R); u++) { const d = Math.hypot(u - x, v - y), l = Math.max(smooth(w, w * 0.35, d), Math.exp(-d / (w * 2.1)) * 0.5), o = v * W + u; if (l > light[o]) light[o] = l } }
				if (depth && s0 > 14 && rnd() < 0.05 && (s0 = 0, true)) arc(ax, ay, Math.min(W, ax + 70 + rnd() * 120), clamp(ay + (rnd() < 0.5 ? -1 : 1) * (40 + rnd() * 60), 20, H - 20), w * 0.5, depth - 1)
			}
		}
		arc(0, H / 2, W, H / 2, 4.6, 2)
		save("bolt", W, H, (x, y) => { const l = light[y * W + x] * smooth(0, 20, Math.min(y, H - 1 - y)); return [1, 1, 1, clamp(l)] })
	},
	// a cut through the air: thick in the middle, torn along its back
	slash() {
		disc("slash", 512, (dx, dy) => {
			const y = dy + 0.55, r = Math.hypot(dx, y), a = Math.atan2(dx, y), along = clamp(1 - Math.abs(a) / 1.05), outer = 0.98, thick = 0.34 * Math.pow(along, 0.7), t = (outer - r) / (thick + 1e-4)
			if (t < 0 || t > 1 || along <= 0) return [1, 1, 1, 0]
			const hair = fbm(a * 3 + 9, r * 40, 101, 4); return [1, 1, 1, clamp((Math.pow(1 - t, 2.2) + smooth(0.45, 0.75, hair) * (1 - t) * 0.8) * smooth(0, 0.3, along)) * smooth(0, 0.014, outer - r)]
		})
	},
	// torn strands along a beam: a lunge, a thrust, a shaft of light
	streak() {
		save("streak", 512, 128, (x, y) => {
			const v = (y + 0.5) / 64 - 1, u = x / 512, w = (x0) => fbm(x0 * 5 + 3, y / 9, 121, 4), k = mix(w(u), w(u - 1), smooth(0.7, 1, u)), f = mix(fbm(u * 3 + 40, y / 3.2, 125, 3), fbm((u - 1) * 3 + 40, y / 3.2, 125, 3), smooth(0.7, 1, u))
			const body = Math.exp(-v * v * 14), hair = smooth(0.5, 0.78, k) * 0.6 + smooth(0.52, 0.78, f) * 0.5
			return [1, 1, 1, clamp(Math.exp(-v * v * 160) * (0.45 + 0.6 * k) + body * hair) * smooth(0.85, 0.4, Math.abs(v))]
		})
	},
	// ground about to be struck: a burning rim, scratches running in from it, and
	// a dull heat over the rest, so its edge is plain to see. White: any colour
	danger() {
		disc("danger", 512, (dx, dy, r, a) => {
			const ray = (n, s) => { const u = (a / 6.2832 + 0.5) * n, i = Math.floor(u), t = 1 - Math.abs(u - i - 0.5) * 2; return [t, hash(i, 5, s)] }
			const [t1, h1] = ray(90, 3), [t2, h2] = ray(210, 7), n = fbm(dx * 11 + 9, dy * 11 + 9, 141), f = fbm(dx * 34 + 9, dy * 34 + 9, 143, 3)
			const rim = smooth(0.02, 0.006, Math.abs(r - 0.965)) * (0.7 + 0.4 * n) + Math.exp(-Math.abs(r - 0.955) * 26) * 0.5
			const hair = Math.max(smooth(0.45, 0.9, t1) * smooth(0.95 - 0.4 * h1, 0.97, r), smooth(0.4, 0.9, t2) * smooth(0.95 - 0.2 * h2, 0.97, r) * 0.7) * (0.4 + 0.7 * f)
			const heat = (0.15 + 0.4 * smooth(0.38, 0.75, n)) * (0.5 + 0.7 * f)
			return [1, 1, 1, clamp(rim + hair * 0.75 + heat) * smooth(1, 0.985, r)]
		})
	},
	// the same for a lane: hot rails and the ground between them
	lane() {
		save("lane", 256, 512, (x, y) => {
			const u = Math.abs((x + 0.5) / 128 - 1), n = fbm(x / 26, y / 46 + 9, 151), f = fbm(x / 7, y / 9 + 9, 153, 3), cut = hash(Math.floor(y / 7), x < 128 ? 1 : 2, 155)
			const rail = smooth(0.04, 0.012, Math.abs(u - 0.945)) * (0.7 + 0.4 * n) + Math.exp(-Math.abs(u - 0.93) * 18) * 0.45, hair = smooth(0.94 - 0.4 * cut, 0.96, u) * smooth(3.5, 1.5, Math.abs(y % 7 - 3)) * 0.5 * (0.4 + f)
			return [1, 1, 1, clamp(rail + hair + (0.15 + 0.4 * smooth(0.38, 0.75, n)) * (0.5 + 0.7 * f)) * smooth(1, 0.98, u)]
		})
	},
	// and for a breath: a slice of the circle, 30 degrees each side, its point at the top
	wedge() {
		save("wedge", 512, 512, (x, y) => {
			const X = (x + 0.5) / 512 - 0.5, Y = (y + 0.5) / 512, r = Math.hypot(X, Y), side = Y * 0.5 - Math.abs(X) * 0.866 // how far inside its straight edge
			const inn = Math.min(side, 0.985 - r), n = fbm(X * 9 + 9, Y * 9 + 9, 211), f = fbm(X * 30 + 9, Y * 30 + 9, 213, 3)
			if (inn < 0) return [1, 1, 1, 0]
			const rim = smooth(0.014, 0.005, Math.abs(inn - 0.012)) * (0.7 + 0.4 * n) + Math.exp(-inn * 30) * 0.4
			return [1, 1, 1, clamp(rim + (0.15 + 0.4 * smooth(0.38, 0.75, n)) * (0.5 + 0.7 * f)) * smooth(0, 0.006, inn)]
		})
	},
	// something foul on the floor: a skin of liquid, thick at its rim, bubbles
	// rising and burst ones. Grey: it takes any colour
	puddle() {
		disc("puddle", 512, (dx, dy, r, a) => {
			const lobe = fbm(Math.cos(a) * 2.6 + 9, Math.sin(a) * 2.6 + 9, 161, 4), edge = 0.86 + 0.12 * lobe, inn = edge - r
			if (inn < -0.02) return [1, 1, 1, 0]
			const h = (x, y) => { // height of the skin
				let v = fbm(x * 5 + 9, y * 5 + 9, 163, 4) * 0.35
				for (const [q, s, big] of [[4.2, 1, 0.5], [9, 2, 0.45], [17, 3, 0.4]]) {
					const X = x * q + 40, Y = y * q + 40, i = Math.floor(X), j = Math.floor(Y)
					for (let m = -1; m <= 1; m++) for (let k = -1; k <= 1; k++) { const u = i + k, w = j + m; if (hash(u, w, 170 + s) > 0.42) continue; const R = big * (0.4 + 0.6 * hash(u, w, 180 + s)), d = Math.hypot(u + 0.2 + 0.6 * hash(u, w, 190 + s) - X, w + 0.2 + 0.6 * hash(u, w, 200 + s) - Y) / R; if (d < 1) v = Math.max(v, 0.3 + Math.sqrt(1 - d * d) * R / q * 7) }
				}
				return v
			}
			const e = 0.006, H = h(dx, dy), gx = (h(dx + e, dy) - H) / e, gy = (h(dx, dy + e) - H) / e, l = Math.hypot(gx * 0.35, gy * 0.35, 1), nx = -gx * 0.35 / l, ny = -gy * 0.35 / l
			const lit = clamp(0.5 - nx * 0.35 - ny * 0.45), shine = Math.pow(clamp(-nx * 0.55 - ny * 0.65 + 0.52 / l), 14) * 1.4, lip = smooth(0.09, 0.015, inn) * smooth(-0.01, 0.02, inn)
			const v = clamp(0.2 + lit * 0.5 + lip * 0.35); return [clamp(v + shine), clamp(v + shine), clamp(v + shine), smooth(-0.012, 0.012, inn) * clamp(0.74 + lip * 0.3 + shine)]
		})
	},
	// light on the floor of a pool: a net of bright lines that repeats at its edges
	caustics() {
		const N = 512
		const net = (x, y, q, s) => { // distance to the nearest border between cells, q cells across, wrapping round
			const X = x * q, Y = y * q, i = Math.floor(X), j = Math.floor(Y); let a = 9, b = 9
			for (let m = -2; m <= 2; m++) for (let k = -2; k <= 2; k++) {
				const u = ((i + k) % q + q) % q, w = ((j + m) % q + q) % q, d = Math.hypot(i + k + hash(u, w, s) - X, j + m + hash(u, w, s + 9) - Y)
				if (d < a) { b = a; a = d } else if (d < b) b = d
			}
			return b - a
		}
		save("caustics", N, N, (x, y) => {
			const u = x / N, v = y / N, P = 2 * Math.PI
			const wx = u + 0.018 * Math.sin(P * (v * 2 + 0.1)) + 0.01 * Math.sin(P * (v * 5 + u)), wy = v + 0.018 * Math.sin(P * (u * 2 + 0.4)) + 0.01 * Math.sin(P * (u * 4 - v))
			const a = net(wx, wy, 6, 301), b = net(wx + 0.3, wy + 0.2, 9, 321)
			const line = Math.pow(1 - smooth(0, 0.3, a), 2.2) * 0.85 + Math.pow(1 - smooth(0, 0.34, b), 2.4) * 0.4
			return [1, 1, 1, clamp(line)]
		})
	},
	// a web fallen flat: threads from an uneven middle, sagging rungs between them,
	// some torn, dew on the crossings
	web() {
		const n = 13, at = i => (i + 0.5 * hash(i % n, 3, 211)) / n * 6.2832, long = i => 0.8 + 0.18 * hash(i % n, 5, 211)
		disc("web", 512, (dx, dy, r, a) => {
			let t = a; while (t < at(0)) t += 6.2832
			let i = 0; while (i < n - 1 && at(i + 1) <= t) i++
			const a0 = at(i), a1 = i === n - 1 ? at(0) + 6.2832 : at(i + 1), u = clamp((t - a0) / (a1 - a0))
			const wob = (fbm(dx * 5 + 9, dy * 5 + 9, 212, 3) - 0.5) * 0.035
			let v = 0
			for (const [ang, k] of [[a0, i], [a1, (i + 1) % n]]) { const d = Math.abs(Math.sin(t - ang)) * r + wob * 0.4; if (r < long(k)) v = Math.max(v, smooth(0.013, 0.004, Math.abs(d)) * 0.95) }
			for (let k = 1; k <= 10; k++) { // rungs hang inward between two threads
				const R = Math.pow(k / 10, 0.85) * 0.86, sag = 1 - 0.17 * Math.sin(u * Math.PI), d = Math.abs(r - R * sag + wob), torn = hash(k, i, 213) < 0.13 && Math.abs(u - 0.5) < 0.32
				if (!torn && R < Math.min(long(i), long((i + 1) % n))) { v = Math.max(v, smooth(0.0095, 0.003, d) * 0.85); if (Math.min(u, 1 - u) * r < 0.02) v = Math.max(v, smooth(0.016, 0.005, d)) }
			}
			const silk = smooth(0.95, 0.1, r) * (0.1 + 0.16 * fbm(dx * 9 + 9, dy * 9 + 9, 214, 4)) // the fine stuff between
			return [1, 1, 1, clamp(Math.max(v, silk, smooth(0.09, 0.02, r) * 0.8)) * smooth(1, 0.94, r)]
		})
	},
	// light with no edge
	glow() { disc("glow", 128, (dx, dy, r) => [1, 1, 1, clamp(Math.exp(-r * r * 5.5) * 0.75 + Math.exp(-r * r * 40) * 0.6) * smooth(1, 0.7, r)]) },
	// a flying ember: drawn along its path
	ember() { save("ember", 64, 128, (x, y) => { const dx = (x - 31.5) / 32, t = y / 127, w = 0.1 + 0.32 * Math.sin(Math.pow(t, 0.6) * Math.PI), v = Math.exp(-Math.pow(dx / w, 2) * 2.2) * smooth(0, 0.12, t) * smooth(1, 0.55, t), h = heat(0.35 + v * 0.75); return [h[0], h[1], h[2], v] }) },
	// a soul: a hollow face in a trail of mist
	wisp() {
		disc("wisp", 256, (dx, dy) => {
			const k = fbm(dx * 4 + 9, dy * 3 + 9, 111), sway = (fbm(dy * 2 + 3, 1, 112) - 0.5) * 0.5 * smooth(-0.1, 1, dy), x = dx + sway
			const head = smooth(0.42, 0.2, Math.hypot(x * 1.12, (dy + 0.35) * 0.95) + (k - 0.5) * 0.12), tail = smooth(-0.3, 0.1, dy) * smooth(0.95, 0.1, dy) * smooth(0.36 * (1 - dy * 0.75), 0.05, Math.abs(x)) * (0.35 + k)
			const eye = Math.max(smooth(0.105, 0.05, Math.hypot(x - 0.135, (dy + 0.39) * 0.8)), smooth(0.105, 0.05, Math.hypot(x + 0.135, (dy + 0.39) * 0.8))), mouth = smooth(0.1, 0.045, Math.hypot(x * 1.25, (dy + 0.13) * 0.62))
			return [1, 1, 1, clamp(Math.max(head, tail * 0.85) * (0.7 + 0.5 * k) * (1 - 0.88 * Math.max(eye, mouth))) * smooth(1, 0.85, Math.hypot(dx, dy))]
		})
	},
}
for (const k in make) if (!only || only.includes(k)) make[k]()
