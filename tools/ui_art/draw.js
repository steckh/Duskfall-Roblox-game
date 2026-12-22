// Duskfall: draws the menus' stone, iron and parchment. Everything is shaded
// from a height map lit from the top left, so the pieces look cut from one place.
//   node tools/ui_art/draw.js <out folder>
const fs = require("fs"), path = require("path"), zlib = require("zlib");
const OUT = process.argv[2] || "."; fs.mkdirSync(OUT, { recursive: true });

// ===== maths =====
const clamp = (v, a = 0, b = 1) => v < a ? a : v > b ? b : v;
const mix = (a, b, t) => a + (b - a) * t;
const smooth = (a, b, v) => { const t = clamp((v - a) / (b - a)); return t * t * (3 - 2 * t); };
const mixc = (a, b, t) => [mix(a[0], b[0], t), mix(a[1], b[1], t), mix(a[2], b[2], t)];
const hash = (x, y, s) => { let n = Math.imul(x, 374761393) ^ Math.imul(y, 668265263) ^ Math.imul(s, 1274126177); n = Math.imul(n ^ (n >>> 13), 1103515245); return ((n ^ (n >>> 16)) >>> 0) / 4294967296; };
// value noise that repeats every `p` cells
function noise(x, y, s, p) {
	const xi = Math.floor(x), yi = Math.floor(y), fx = x - xi, fy = y - yi;
	const m = (v) => p ? ((v % p) + p) % p : v;
	const u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy);
	return mix(mix(hash(m(xi), m(yi), s), hash(m(xi + 1), m(yi), s), u), mix(hash(m(xi), m(yi + 1), s), hash(m(xi + 1), m(yi + 1), s), u), v);
}
function fbm(x, y, s, oct, p) { let a = 0.5, t = 0, n = 0; for (let i = 0; i < oct; i++) { t += a * noise(x, y, s + i, p); n += a; a /= 2; x *= 2; y *= 2; if (p) p *= 2; } return t / n; }
// distance to a box with cut corners; negative inside
function chamfer(x, y, x0, y0, x1, y1, c) {
	const dx = Math.max(x0 - x, x - x1), dy = Math.max(y0 - y, y - y1);
	const cx = Math.min(x - x0, x1 - x), cy = Math.min(y - y0, y1 - y);
	return Math.max(dx, dy, (c - cx - cy) * 0.7071);
}
function round(x, y, x0, y0, x1, y1, r) {
	const qx = Math.abs(x - (x0 + x1) / 2) - (x1 - x0) / 2 + r, qy = Math.abs(y - (y0 + y1) / 2) - (y1 - y0) / 2 + r;
	return Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - r;
}

// ===== png =====
const TABLE = Array.from({ length: 256 }, (_, n) => { for (let k = 0; k < 8; k++) n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1; return n >>> 0; });
const crc = (b) => { let c = 0xffffffff; for (const v of b) c = TABLE[(c ^ v) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
const chunk = (t, d) => { const b = Buffer.concat([Buffer.from(t), d]), o = Buffer.alloc(8 + b.length); o.writeUInt32BE(d.length, 0); b.copy(o, 4); o.writeUInt32BE(crc(b), 4 + b.length); return o; };
function save(name, w, h, px) {
	const raw = Buffer.alloc((w * 4 + 1) * h);
	for (let y = 0; y < h; y++) for (let x = 0; x < w * 4; x++) raw[y * (w * 4 + 1) + 1 + x] = Math.round(clamp(px[y * w * 4 + x], 0, 255));
	const head = Buffer.alloc(13); head.writeUInt32BE(w, 0); head.writeUInt32BE(h, 4); head[8] = 8; head[9] = 6;
	fs.writeFileSync(path.join(OUT, name + ".png"), Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", head), chunk("IDAT", zlib.deflateSync(raw, { level: 9 })), chunk("IEND", Buffer.alloc(0))]));
	console.log(name, w, h);
}
// at(x, y) gives { z: height, c: [r,g,b] 0-255, a: 0-1, s: shine }
function draw(name, w, h, at, wrap) {
	const Z = new Float32Array(w * h), cells = new Array(w * h), px = new Float32Array(w * h * 4);
	for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) { const o = at(x + 0.5, y + 0.5); cells[y * w + x] = o; Z[y * w + x] = o.z || 0; }
	const g = (x, y) => wrap ? Z[((y + h) % h) * w + (x + w) % w] : Z[clamp(y, 0, h - 1) * w + clamp(x, 0, w - 1)];
	for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
		const o = cells[y * w + x], i = (y * w + x) * 4;
		const nx = (g(x - 1, y) - g(x + 1, y)) / 2, ny = (g(x, y - 1) - g(x, y + 1)) / 2;
		const l = 1 / Math.hypot(nx, ny, 1);
		const lit = (-nx * 0.45 - ny * 0.75 + 0.62) * l / 0.62;
		const spec = Math.pow(clamp((-nx * 0.35 - ny * 0.6 + 0.8) * l), 14) * (o.s || 0);
		const k = clamp(lit, 0.25, 1.9);
		for (let c = 0; c < 3; c++) px[i + c] = o.c[c] * k + spec * 90 * [1, 0.86, 0.66][c];
		px[i + 3] = (o.a === undefined ? 1 : o.a) * 255;
	}
	save(name, w, h, px);
}

// ===== stuff =====
const IRON = [66, 62, 61], RUST = [104, 62, 38], STONE = [58, 53, 51], WARM = [74, 63, 54];
function iron(x, y, s) {
	const dents = fbm(x / 16, y / 16, s, 3), rust = smooth(0.58, 0.8, fbm(x / 26, y / 26, s + 9, 4));
	return { z: dents * 5 + noise(x / 2, y / 2, s + 5) * 0.5, c: mixc(IRON, RUST, rust * 0.55).map((v) => v * (0.82 + 0.36 * fbm(x / 7, y / 7, s + 3, 3))), s: 0.5 - rust * 0.4 };
}
const rivet = (x, y, cx, cy, r) => { const d = Math.hypot(x - cx, y - cy); return d < r ? Math.sqrt(r * r - d * d) * 0.95 : d < r + 3 ? -(r + 3 - d) * 0.6 : 0; };

// masonry: long worn blocks, for the back of every window. Repeats.
{
	const N = 512, ROW = 128;
	draw("stone", N, N, (x, y) => {
		const wx = x + (fbm(x / 32, y / 32, 3, 3, 16) - 0.5) * 10, wy = y + (fbm(x / 32, y / 32, 8, 3, 16) - 0.5) * 10;
		const r = ((Math.floor(wy / ROW) % 4) + 4) % 4, off = [0, 110, 40, 170][r], cuts = [[0, 236], [0, 290], [0, 200], [0, 262]][r];
		const bx = (((wx - off) % N) + N) % N, second = bx >= cuts[1], x0 = second ? cuts[1] : 0, x1 = second ? N : cuts[1];
		const fy = ((wy % ROW) + ROW) % ROW;
		const edge = Math.min(bx - x0, x1 - bx, fy, ROW - fy);
		const tone = 0.86 + hash(r, second ? 1 : 0, 41) * 0.24;
		const grain = fbm(x / 8, y / 8, 21, 4, 64), broad = fbm(x / 64, y / 64, 33, 4, 8);
		const face = smooth(2, 9, edge), pits = smooth(0.7, 0.82, noise(x / 6.4, y / 6.4, 52, 80));
		const c = mixc(STONE, WARM, broad).map((v) => v * tone * (0.78 + grain * 0.4) * mix(0.42, 1, face) * 0.72);
		return { z: face * 3.4 + broad * 5 + grain * 1.5 - pits, c };
	}, true);
}

// the iron band round a window: corner plates, rivets, a lip on both sides
{
	const N = 320, B = 26, P = 84;
	draw("frame", N, N, (x, y) => {
		const wob = (fbm(x / 20, y / 20, 71, 2) - 0.5) * 2;
		const out = chamfer(x, y, 4, 4, N - 4, N - 4, 26) + wob;
		const inn = chamfer(x, y, 4 + B, 4 + B, N - 4 - B, N - 4 - B, 18) + wob;
		const mx = Math.min(x, N - x), my = Math.min(y, N - y);
		// a plate folded over each corner, its inner edge cut on the slant
		const plate = Math.max(chamfer(x, y, 0, 0, N, N, 22), Math.min(Math.max(mx - P, my - 44), Math.max(my - P, mx - 44), (mx + my - 106) * 0.7071)) + wob;
		const m = iron(x, y, 11);
		const band = clamp(Math.min(-out, inn) / 5), on = -out > 0 && inn > 0, corner = plate < 0;
		if (corner) {
			const z = clamp(-plate / 5) * 9 + 5 + rivet(mx, my, 27, 27, 9) + rivet(mx, my, 66, 25, 7) + rivet(mx, my, 25, 66, 7);
			return { z: m.z + z, c: m.c.map((v) => v * 1.18), a: clamp(-plate + 0.5), s: 0.9 };
		}
		if (on) return { z: m.z + band * 7, c: m.c.map((v) => v * 0.86), a: 1, s: 0.55 };
		// the shade the band throws on the stone
		if (inn <= 0) return { z: 0, c: [0, 0, 0], a: 0.62 * Math.pow(clamp(1 + inn / 34), 2) };
		return { z: 0, c: [0, 0, 0], a: 0 };
	});
}

// the plate a window's title is cut into
{
	const W = 384, H = 112;
	draw("plaque", W, H, (x, y) => {
		const wob = (fbm(x / 16, y / 16, 91, 2) - 0.5) * 2.4;
		const d = chamfer(x, y, 6, 6, W - 6, H - 8, 24) + wob, m = iron(x, y, 31);
		const mx = Math.min(x, W - x), groove = Math.abs(d + 14);
		const z = clamp(-d / 6) * 10 - smooth(4, 0, groove) * 4 + rivet(mx, y, 34, H / 2 - 1, 8);
		if (d < 0) return { z: m.z * (d > -14 ? 0.8 : 0.35) + z, c: m.c.map((v) => v * (d > -14 ? 1.12 : 0.62)), a: 1, s: 0.6 };
		return { z: 0, c: [0, 0, 0], a: 0.5 * Math.pow(clamp(1 - d / 8), 2) };
	});
}

// a niche cut into the wall: cards and list rows. Grey, to be tinted. The lit
// one, for the card that is picked, keeps its floor dark under a bright lip
for (const lit of [false, true]) {
	const N = 192;
	draw(lit ? "nichelit" : "niche", N, N, (x, y) => {
		const e = chamfer(x, y, 5, 5, N - 5, N - 5, 12);
		const d = e + (fbm(x / 9, y / 9, 101, 3) - 0.5) * 5 * smooth(-22, -2, e);
		const g = fbm(x / 7, y / 7, 111, 4), b = fbm(x / 48, y / 48, 121, 3);
		// a raised chiselled lip, then the floor below it
		const lip = smooth(0, -5, d) - smooth(-7, -15, d) * 1.55, floor = smooth(-7, -15, d);
		let v = mix(lit ? 250 : 214, lit ? 52 : 140, floor) * (0.86 + g * 0.24) * (0.9 + b * 0.2) * mix(1, 0.8 + 0.2 * smooth(-14, -50, d), floor);
		if (lit) v += 90 * floor * Math.pow(clamp(1 + (d + 12) / 26), 2);
		return { z: lip * 6 + g * mix(2, 0.8, floor), c: [v, v * 0.985, v * 0.965], a: clamp(0.5 - d), s: lit ? 0.5 : 0.1 };
	});
}

// a small dark slab with an iron edge: whatever floats over the world
{
	const N = 192;
	draw("slab", N, N, (x, y) => {
		const wob = (fbm(x / 14, y / 14, 221, 2) - 0.5) * 2, d = chamfer(x, y, 3, 3, N - 3, N - 3, 16) + wob;
		const m = iron(x, y, 231), mx = Math.min(x, N - x), my = Math.min(y, N - y), g = fbm(x / 7, y / 7, 241, 4);
		if (d > -15) return { z: m.z * 0.7 + smooth(0, 5, Math.min(-d, d + 15)) * 7 + rivet(mx, my, 20, 20, 6), c: m.c.map((v) => v * 1.12), a: clamp(0.5 - d), s: 0.7 };
		const shade = 0.72 + 0.28 * smooth(-15, -34, d);
		return { z: g * 0.8, c: [44, 39, 36].map((v) => v * (0.8 + g * 0.4) * shade), a: 0.94 };
	});
}

// a round iron medallion: tree nodes, the level. Grey, to be tinted
{
	const N = 192;
	draw("medal", N, N, (x, y) => {
		const r = Math.hypot(x - N / 2, y - N / 2) + (fbm(x / 14, y / 14, 251, 2) - 0.5) * 2, o = r - (N / 2 - 3), i = r - (N / 2 - 25);
		const g = fbm(x / 8, y / 8, 261, 3), at = Math.atan2(y - N / 2, x - N / 2), k = Math.PI / 4, na = Math.round(at / k) * k;
		const v = 205 * (0.82 + g * 0.3);
		if (o < 0 && i > 0) return { z: smooth(0, 6, Math.min(-o, i)) * 9 + g * 3 + rivet(x, y, N / 2 + Math.cos(na) * (N / 2 - 14), N / 2 + Math.sin(na) * (N / 2 - 14), 4.5), c: [v, v, v], a: clamp(0.5 - o), s: 0.55 };
		if (i <= 0) return { z: 0, c: [0, 0, 0], a: 0.7 * Math.pow(clamp(1 + i / 24), 2) };
		return { z: 0, c: [0, 0, 0], a: 0 };
	});
}

// a forged plate: buttons. Grey, to be tinted
{
	const W = 256, H = 128;
	draw("plate", W, H, (x, y) => {
		const wob = (fbm(x / 14, y / 14, 131, 2) - 0.5) * 2.4;
		const d = chamfer(x, y, 5, 4, W - 5, H - 9, 16) + wob;
		const g = fbm(x / 12, y / 12, 141, 3), f = fbm(x / 3, y / 3, 151, 2);
		const mx = Math.min(x, W - x), my = Math.min(y, H - 5 - y);
		const v = 200 * (0.92 + g * 0.14) * (0.97 + f * 0.06) * mix(1.14, 0.84, y / H);
		if (d < 0) return { z: smooth(0, -9, d) * 11 + g * 1.6 + rivet(mx, my, 21, 20, 4.5), c: [v, v, v], a: 1, s: 0.45 };
		const under = chamfer(x, y, 5, 8, W - 5, H - 2, 16);
		return { z: 0, c: [0, 0, 0], a: 0.75 * clamp(0.5 - under / 3) };
	});
}

// the iron rim round an icon. Grey, to be tinted with its rarity
{
	const N = 160;
	draw("socket", N, N, (x, y) => {
		const wob = (fbm(x / 12, y / 12, 161, 2) - 0.5) * 2;
		const o = chamfer(x, y, 3, 3, N - 3, N - 3, 26) + wob, i = chamfer(x, y, 21, 21, N - 21, N - 21, 18) + wob;
		const g = fbm(x / 8, y / 8, 171, 3), mx = Math.min(x, N - x), my = Math.min(y, N - y);
		const v = 200 * (0.8 + g * 0.32);
		if (o < 0 && i > 0) return { z: smooth(0, 5, Math.min(-o, i)) * 8 + g * 3 + rivet(mx, my, 22, 22, 6), c: [v, v, v], a: clamp(-o + 0.5), s: 0.5 };
		if (i <= 0) return { z: 0, c: [0, 0, 0], a: 0.7 * Math.pow(clamp(1 + i / 26), 2) };
		return { z: 0, c: [0, 0, 0], a: 0 };
	});
}

// old parchment, torn and burnt at the edges
{
	const N = 512;
	draw("parchment", N, N, (x, y) => {
		const e = Math.min(x, y, N - x, N - y), tear = fbm(x / 22, y / 22, 181, 4) * 15 + noise(x / 4, y / 4, 185) * 2;
		const d = e - 3 - tear;
		const blot = fbm(x / 70, y / 70, 191, 4), fib = mix(0.5, fbm(x / 3, y / 14, 201, 3), 0.6), fine = mix(0.5, fbm(x / 5, y / 5, 205, 3), 0.7);
		const age = smooth(50, 0, d + (blot - 0.5) * 44);
		let c = mixc([194, 165, 117], [160, 126, 80], smooth(0.3, 0.75, blot));
		c = mixc(c, [104, 68, 36], age * 0.62); c = mixc(c, [38, 22, 14], smooth(7, 0, d) * 0.85);
		return { z: fine * 0.5 + fib * 0.35 + smooth(0, 6, d) * 1.5 + blot * 2, c: c.map((v) => v * (0.92 + fib * 0.1 + fine * 0.06)), a: d > 0 ? clamp(d) : 0.45 * Math.pow(clamp(1 + d / 5), 2) };
	});
}

// the frame round health, mana and progress bars
{
	const W = 192, H = 64;
	draw("trough", W, H, (x, y) => {
		const o = chamfer(x, y, 2, 2, W - 2, H - 2, 14), i = chamfer(x, y, 11, 11, W - 11, H - 11, 8), m = iron(x, y, 211);
		if (o < 0 && i > 0) return { z: m.z + smooth(0, 4, Math.min(-o, i)) * 6, c: m.c.map((v) => v * 1.2), a: clamp(-o + 0.5), s: 0.8 };
		if (i <= 0) return { z: 0, c: [0, 0, 0], a: 0.55 * Math.pow(clamp(1 + i / 12), 2) };
		return { z: 0, c: [0, 0, 0], a: 0 };
	});
}

// torchlight: a soft pool, strongest in the middle
{
	const N = 256;
	draw("glow", N, N, (x, y) => ({ z: 0, c: [255, 255, 255], a: Math.pow(clamp(1 - Math.hypot(x - N / 2, y - N / 2) / (N / 2)), 2.2) }));
}
