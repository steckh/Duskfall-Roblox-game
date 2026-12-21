--!strict
-- IconFactory
-- Draws the game's icons from plain UI shapes, so every boon, set, gear piece
-- and potion has a crisp, consistent picture without uploaded images.
--
--   IconFactory.make(glyph, { size, color, rarity, parent, zIndex }) -> Frame
--     a square badge: dark gradient in the item's colour, a soft glow, the
--     glyph outlined in black, and a frame that grows fancier with rarity
--     (corner gems from Rare, an inner ring from Epic, a moving shine on
--     Legendary).
--   IconFactory.glyph(glyph, parent, color, zIndex)   just the drawing
--   IconFactory.pips(level, max, color, size)         level diamonds
--
-- Glyphs are lists of shapes in a 0..1 square: rect / circle / diamond /
-- ring, each with a centre, size, rotation, roundness and a tone ("main",
-- "light", "dark", "accent"). A glyph can be turned as a whole with `rot`.

local RunService = game:GetService("RunService")

local IconFactory = {}

local RARITY_COLOR = {
	Common = Color3.fromRGB(176, 176, 186),
	Uncommon = Color3.fromRGB(96, 210, 110),
	Rare = Color3.fromRGB(80, 160, 255),
	Epic = Color3.fromRGB(186, 104, 255),
	Legendary = Color3.fromRGB(255, 190, 60),
}
local RARITY_RANK = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 }
IconFactory.RARITY_COLOR = RARITY_COLOR

local DARK = Color3.fromRGB(14, 11, 18)
local ACCENT = Color3.fromRGB(255, 246, 224)

-- r = rect, c = circle, d = diamond, o = ring
-- { kind, x, y, w, h, rot, round, tone }  (circle/diamond/ring: w = diameter)
type Shape = { any }
local G: { [string]: { shapes: { Shape }, rot: number? } } = {}

G.sword = { rot = 45, shapes = {
	{ "r", .5, .4, .12, .58, 0, .1, "light" }, { "d", .5, .11, .085, 0, 0, 0, "light" },
	{ "r", .5, .71, .44, .085, 0, .4, "main" }, { "r", .5, .83, .085, .16, 0, .2, "dark2" },
	{ "c", .5, .93, .11, 0, 0, 0, "main" },
} }
G.dagger = { rot = -35, shapes = {
	{ "r", .5, .42, .11, .42, 0, .3, "light" }, { "d", .5, .21, .078, 0, 0, 0, "light" },
	{ "r", .5, .66, .34, .075, 0, .4, "main" }, { "r", .5, .78, .075, .16, 0, .2, "dark2" },
	{ "c", .5, .88, .1, 0, 0, 0, "main" },
} }
G.axe = { rot = 25, shapes = {
	{ "r", .5, .52, .075, .82, 0, .3, "dark2" },
	{ "r", .66, .3, .3, .36, 0, .45, "light" }, { "r", .56, .3, .14, .2, 0, .1, "main" },
	{ "d", .34, .3, .14, 0, 0, 0, "main" },
} }
G.hammer = { rot = 30, shapes = {
	{ "r", .5, .6, .085, .72, 0, .3, "dark2" },
	{ "r", .5, .25, .54, .24, 0, .15, "light" }, { "r", .5, .25, .14, .3, 0, .1, "main" },
} }
G.fist = { shapes = {
	{ "r", .52, .6, .5, .4, 0, .3, "light" },
	{ "c", .35, .38, .15, 0, 0, 0, "light" }, { "c", .47, .35, .15, 0, 0, 0, "light" },
	{ "c", .59, .36, .15, 0, 0, 0, "light" }, { "c", .7, .41, .14, 0, 0, 0, "light" },
	{ "r", .3, .62, .14, .26, -25, .5, "main" }, { "r", .52, .84, .4, .1, 0, .3, "main" },
} }
G.burst = { shapes = {
	{ "r", .5, .5, .1, .86, 0, .5, "main" }, { "r", .5, .5, .1, .86, 90, .5, "main" },
	{ "r", .5, .5, .08, .66, 45, .5, "light" }, { "r", .5, .5, .08, .66, -45, .5, "light" },
	{ "c", .5, .5, .38, 0, 0, 0, "accent" },
} }
G.cannon = { shapes = {
	{ "r", .5, .42, .62, .24, -25, .35, "light" }, { "o", .76, .3, .2, .05, 0, 0, "main" },
	{ "o", .42, .68, .32, .07, 0, 0, "main" }, { "c", .42, .68, .1, 0, 0, 0, "dark2" },
} }
G.skull = { shapes = {
	{ "c", .5, .42, .58, 0, 0, 0, "light" }, { "r", .5, .68, .36, .2, 0, .25, "light" },
	{ "c", .38, .44, .16, 0, 0, 0, "dark" }, { "c", .62, .44, .16, 0, 0, 0, "dark" },
	{ "d", .5, .58, .08, 0, 0, 0, "dark" },
	{ "r", .43, .74, .04, .1, 0, 0, "dark" }, { "r", .57, .74, .04, .1, 0, 0, "dark" },
} }
G.crown = { shapes = {
	{ "d", .26, .4, .18, 0, 0, 0, "light" }, { "d", .5, .32, .22, 0, 0, 0, "light" }, { "d", .74, .4, .18, 0, 0, 0, "light" },
	{ "r", .5, .6, .62, .24, 0, .1, "light" }, { "r", .5, .76, .66, .1, 0, .3, "main" },
	{ "c", .5, .6, .1, 0, 0, 0, "dark2" }, { "c", .32, .6, .07, 0, 0, 0, "main" }, { "c", .68, .6, .07, 0, 0, 0, "main" },
} }
G.heart = { shapes = {
	{ "c", .37, .4, .34, 0, 0, 0, "light" }, { "c", .63, .4, .34, 0, 0, 0, "light" },
	{ "d", .5, .55, .38, 0, 0, 0, "light" }, { "c", .36, .36, .1, 0, 0, 0, "accent" },
} }
G.heartplus = { shapes = {
	{ "c", .33, .38, .3, 0, 0, 0, "light" }, { "c", .56, .38, .3, 0, 0, 0, "light" },
	{ "d", .445, .52, .33, 0, 0, 0, "light" },
	{ "r", .76, .74, .1, .34, 0, .3, "accent" }, { "r", .76, .74, .34, .1, 0, .3, "accent" },
} }
G.plate = { shapes = {
	{ "c", .26, .36, .24, 0, 0, 0, "main" }, { "c", .74, .36, .24, 0, 0, 0, "main" },
	{ "r", .5, .56, .5, .54, 0, .25, "light" }, { "c", .5, .3, .2, 0, 0, 0, "dark" },
	{ "r", .5, .6, .06, .36, 0, .5, "main" },
} }
G.shield = { shapes = {
	{ "r", .5, .38, .58, .42, 0, .15, "light" }, { "d", .5, .58, .41, 0, 0, 0, "light" },
	{ "r", .5, .5, .08, .56, 0, .3, "main" }, { "r", .5, .42, .44, .08, 0, .3, "main" },
	{ "c", .5, .42, .14, 0, 0, 0, "accent" },
} }
G.spikes = { shapes = {
	{ "d", .28, .56, .2, 0, 0, 0, "light" }, { "d", .5, .46, .26, 0, 0, 0, "light" }, { "d", .72, .56, .2, 0, 0, 0, "light" },
	{ "r", .5, .72, .7, .16, 0, .3, "main" },
} }
G.thorns = { rot = 35, shapes = {
	{ "r", .5, .5, .08, .86, 0, .5, "main" },
	{ "d", .4, .3, .13, 0, 0, 0, "light" }, { "d", .6, .45, .13, 0, 0, 0, "light" },
	{ "d", .4, .6, .13, 0, 0, 0, "light" }, { "d", .6, .75, .13, 0, 0, 0, "light" },
	{ "c", .5, .12, .14, 0, 0, 0, "accent" },
} }
G.helm = { shapes = {
	{ "c", .5, .44, .6, 0, 0, 0, "light" }, { "r", .5, .62, .6, .3, 0, .12, "light" },
	{ "r", .5, .52, .44, .09, 0, .4, "dark" }, { "r", .5, .65, .07, .2, 0, .3, "dark" },
	{ "r", .5, .14, .1, .2, 0, .5, "main" },
} }
G.ward = { shapes = {
	{ "o", .5, .5, .74, .07, 0, 0, "main" }, { "d", .5, .5, .32, 0, 0, 0, "light" },
	{ "c", .5, .13, .1, 0, 0, 0, "accent" }, { "c", .5, .87, .1, 0, 0, 0, "accent" },
	{ "c", .13, .5, .1, 0, 0, 0, "accent" }, { "c", .87, .5, .1, 0, 0, 0, "accent" },
} }
G.tower = { shapes = {
	{ "r", .5, .6, .46, .6, 0, .05, "light" },
	{ "r", .33, .26, .12, .14, 0, .1, "light" }, { "r", .5, .26, .12, .14, 0, .1, "light" }, { "r", .67, .26, .12, .14, 0, .1, "light" },
	{ "r", .5, .76, .16, .28, 0, .5, "dark" }, { "r", .5, .5, .08, .1, 0, .2, "dark" },
} }
G.boot = { shapes = {
	{ "r", .42, .4, .26, .48, 0, .12, "light" }, { "r", .52, .68, .5, .2, 0, .45, "light" },
	{ "r", .42, .26, .3, .07, 0, .3, "main" },
	{ "r", .2, .4, .2, .08, -25, .5, "accent" }, { "r", .22, .52, .16, .07, -10, .5, "accent" },
} }
G.twin = { shapes = {
	{ "r", .5, .48, .1, .76, 45, .2, "light" }, { "r", .5, .48, .1, .76, -45, .2, "light" },
	{ "r", .26, .74, .2, .07, 45, .4, "main" }, { "r", .74, .74, .2, .07, -45, .4, "main" },
} }
G.bolt = { shapes = {
	{ "r", .58, .3, .14, .42, 25, .1, "light" }, { "r", .5, .5, .34, .12, -10, .1, "light" },
	{ "r", .42, .7, .14, .42, 25, .1, "light" }, { "c", .62, .14, .08, 0, 0, 0, "accent" },
} }
G.wing = { shapes = {
	{ "r", .42, .42, .2, .66, -45, .5, "light" }, { "r", .52, .5, .18, .54, -25, .5, "light" },
	{ "r", .62, .58, .16, .42, -5, .5, "main" }, { "c", .66, .3, .1, 0, 0, 0, "accent" },
} }
G.dash = { shapes = {
	{ "r", .3, .34, .38, .07, 0, .5, "main" }, { "r", .24, .5, .44, .07, 0, .5, "main" }, { "r", .3, .66, .38, .07, 0, .5, "main" },
	{ "c", .68, .5, .36, 0, 0, 0, "light" }, { "c", .62, .44, .1, 0, 0, 0, "accent" },
} }
G.ghost = { shapes = {
	{ "c", .5, .4, .52, 0, 0, 0, "light" }, { "r", .5, .6, .52, .38, 0, .05, "light" },
	{ "c", .32, .8, .18, 0, 0, 0, "light" }, { "c", .5, .8, .18, 0, 0, 0, "light" }, { "c", .68, .8, .18, 0, 0, 0, "light" },
	{ "c", .41, .42, .12, 0, 0, 0, "dark" }, { "c", .59, .42, .12, 0, 0, 0, "dark" },
} }
G.eye = { shapes = {
	{ "r", .5, .5, .78, .4, 0, .5, "accent" }, { "c", .5, .5, .3, 0, 0, 0, "main" },
	{ "c", .5, .5, .13, 0, 0, 0, "dark" }, { "c", .45, .45, .06, 0, 0, 0, "accent" },
} }
G.target = { shapes = {
	{ "o", .5, .5, .76, .06, 0, 0, "light" }, { "o", .5, .5, .44, .06, 0, 0, "main" },
	{ "c", .5, .5, .14, 0, 0, 0, "accent" },
	{ "r", .5, .1, .05, .18, 0, .5, "light" }, { "r", .5, .9, .05, .18, 0, .5, "light" },
	{ "r", .1, .5, .18, .05, 0, .5, "light" }, { "r", .9, .5, .18, .05, 0, .5, "light" },
} }
G.claw = { shapes = {
	{ "r", .32, .5, .09, .74, 25, .5, "light" }, { "r", .5, .48, .09, .8, 25, .5, "light" },
	{ "r", .68, .5, .09, .74, 25, .5, "light" },
} }
G.drop = { shapes = {
	{ "d", .5, .4, .36, 0, 0, 0, "light" }, { "c", .5, .6, .5, 0, 0, 0, "light" },
	{ "c", .41, .6, .12, 0, 0, 0, "accent" },
} }
G.fang = { shapes = {
	{ "r", .5, .28, .66, .16, 0, .4, "main" },
	{ "r", .36, .5, .14, .42, 10, .5, "light" }, { "r", .64, .5, .14, .42, -10, .5, "light" },
	{ "d", .38, .7, .08, 0, 0, 0, "light" }, { "d", .62, .7, .08, 0, 0, 0, "light" },
} }
G.bat = { shapes = {
	{ "r", .26, .46, .38, .18, 20, .5, "light" }, { "r", .74, .46, .38, .18, -20, .5, "light" },
	{ "c", .5, .5, .26, 0, 0, 0, "light" }, { "d", .42, .34, .1, 0, 0, 0, "light" }, { "d", .58, .34, .1, 0, 0, 0, "light" },
	{ "c", .45, .5, .05, 0, 0, 0, "dark" }, { "c", .55, .5, .05, 0, 0, 0, "dark" },
} }
G.chalice = { shapes = {
	{ "r", .5, .34, .52, .3, 0, .45, "light" }, { "r", .5, .3, .44, .08, 0, .5, "main" },
	{ "r", .5, .6, .09, .26, 0, .3, "light" }, { "r", .5, .78, .4, .09, 0, .4, "light" },
	{ "c", .5, .4, .12, 0, 0, 0, "accent" },
} }
G.heartdrop = { shapes = {
	{ "c", .37, .42, .32, 0, 0, 0, "light" }, { "c", .63, .42, .32, 0, 0, 0, "light" },
	{ "d", .5, .56, .36, 0, 0, 0, "light" },
	{ "d", .78, .16, .12, 0, 0, 0, "accent" }, { "c", .78, .24, .16, 0, 0, 0, "accent" },
} }
G.rune = { shapes = {
	{ "d", .5, .5, .62, 0, 0, 0, "dark2" }, { "d", .5, .5, .5, 0, 0, 0, "main" },
	{ "r", .5, .5, .07, .5, 0, .4, "accent" }, { "r", .42, .4, .07, .22, -40, .4, "accent" },
	{ "r", .58, .6, .07, .22, -40, .4, "accent" },
} }
G.orb = { shapes = {
	{ "c", .5, .48, .62, 0, 0, 0, "light" }, { "c", .5, .48, .4, 0, 0, 0, "main" },
	{ "c", .4, .38, .14, 0, 0, 0, "accent" }, { "r", .5, .86, .42, .09, 0, .4, "dark2" },
} }
G.star = { shapes = {
	{ "r", .5, .5, .1, .9, 0, .5, "light" }, { "r", .5, .5, .9, .1, 0, .5, "light" },
	{ "d", .5, .5, .4, 0, 0, 0, "light" }, { "c", .5, .5, .16, 0, 0, 0, "accent" },
	{ "c", .8, .2, .08, 0, 0, 0, "accent" },
} }
G.hourglass = { shapes = {
	{ "r", .5, .16, .54, .09, 0, .4, "main" }, { "r", .5, .84, .54, .09, 0, .4, "main" },
	{ "d", .5, .34, .34, 0, 0, 0, "light" }, { "d", .5, .66, .34, 0, 0, 0, "light" },
	{ "c", .5, .72, .12, 0, 0, 0, "accent" },
} }
G.staff = { rot = 20, shapes = {
	{ "r", .5, .6, .08, .74, 0, .4, "dark2" }, { "o", .5, .2, .3, .05, 0, 0, "main" },
	{ "c", .5, .2, .2, 0, 0, 0, "accent" },
} }
G.book = { shapes = {
	{ "r", .5, .5, .62, .7, 0, .08, "main" }, { "r", .54, .5, .48, .6, 0, .05, "accent" },
	{ "r", .24, .5, .08, .7, 0, .2, "dark2" }, { "d", .55, .5, .2, 0, 0, 0, "main" },
} }
G.coin = { shapes = {
	{ "c", .5, .5, .7, 0, 0, 0, "light" }, { "o", .5, .5, .5, .05, 0, 0, "main" },
	{ "r", .5, .5, .1, .3, 0, .3, "main" }, { "c", .38, .36, .1, 0, 0, 0, "accent" },
} }
G.clover = { shapes = {
	{ "c", .38, .36, .3, 0, 0, 0, "light" }, { "c", .62, .36, .3, 0, 0, 0, "light" },
	{ "c", .38, .6, .3, 0, 0, 0, "light" }, { "c", .62, .6, .3, 0, 0, 0, "light" },
	{ "r", .58, .82, .07, .26, -30, .5, "main" }, { "c", .5, .48, .1, 0, 0, 0, "accent" },
} }
G.scroll = { shapes = {
	{ "r", .5, .5, .52, .58, 0, .05, "accent" },
	{ "r", .5, .2, .68, .11, 0, .5, "main" }, { "r", .5, .8, .68, .11, 0, .5, "main" },
	{ "r", .48, .4, .32, .04, 0, .5, "dark" }, { "r", .5, .5, .36, .04, 0, .5, "dark" }, { "r", .46, .6, .28, .04, 0, .5, "dark" },
} }
G.dice = { shapes = {
	{ "r", .5, .5, .62, .62, 12, .2, "accent" },
	{ "c", .5, .5, .11, 0, 0, 0, "dark" }, { "c", .33, .35, .1, 0, 0, 0, "dark" }, { "c", .67, .65, .1, 0, 0, 0, "dark" },
	{ "c", .35, .67, .1, 0, 0, 0, "dark" }, { "c", .65, .33, .1, 0, 0, 0, "dark" },
} }
G.chest = { shapes = {
	{ "r", .5, .62, .68, .38, 0, .08, "main" }, { "r", .5, .38, .68, .2, 0, .35, "light" },
	{ "r", .5, .5, .68, .06, 0, 0, "dark2" }, { "r", .5, .54, .13, .16, 0, .2, "accent" },
	{ "c", .3, .22, .08, 0, 0, 0, "accent" }, { "c", .72, .18, .06, 0, 0, 0, "accent" },
} }
G.arrow = { rot = 45, shapes = {
	{ "r", .5, .55, .06, .7, 0, .4, "light" }, { "d", .5, .16, .2, 0, 0, 0, "accent" },
	{ "r", .42, .86, .07, .18, 20, .4, "main" }, { "r", .58, .86, .07, .18, -20, .4, "main" },
} }
G.arrows = { shapes = {
	{ "r", .38, .55, .055, .66, 30, .4, "light" }, { "d", .55, .25, .16, 30, 0, 0, "accent" },
	{ "r", .58, .6, .055, .66, 30, .4, "light" }, { "d", .75, .3, .16, 30, 0, 0, "accent" },
} }
G.quiver = { shapes = {
	{ "r", .5, .6, .36, .62, 15, .25, "main" },
	{ "d", .42, .2, .14, 0, 0, 0, "accent" }, { "d", .58, .17, .14, 0, 0, 0, "accent" },
	{ "r", .5, .5, .4, .07, 15, .3, "light" },
} }
G.bomb = { shapes = {
	{ "c", .46, .6, .58, 0, 0, 0, "dark2" }, { "c", .36, .5, .14, 0, 0, 0, "main" },
	{ "r", .68, .28, .07, .22, 40, .3, "light" }, { "c", .76, .17, .16, 0, 0, 0, "accent" },
} }
G.gem = { shapes = {
	{ "d", .5, .52, .56, 0, 0, 0, "light" }, { "d", .5, .52, .3, 0, 0, 0, "main" },
	{ "c", .42, .42, .08, 0, 0, 0, "accent" },
} }
G.flask = { shapes = {
	{ "c", .5, .62, .54, 0, 0, 0, "light" }, { "r", .5, .3, .18, .26, 0, .2, "accent" },
	{ "r", .5, .16, .24, .08, 0, .4, "dark2" }, { "c", .42, .58, .12, 0, 0, 0, "accent" },
} }
G.bow = { shapes = {
	{ "r", .34, .3, .09, .44, -25, .5, "light" }, { "r", .34, .7, .09, .44, 25, .5, "light" },
	{ "r", .44, .5, .02, .82, 0, 0, "accent" }, { "r", .55, .5, .5, .05, 0, .5, "main" },
	{ "d", .8, .5, .12, 0, 0, 0, "accent" },
} }
G.cog = { shapes = {
	{ "r", .5, .5, .16, .86, 0, .25, "light" }, { "r", .5, .5, .16, .86, 45, .25, "light" },
	{ "r", .5, .5, .16, .86, 90, .25, "light" }, { "r", .5, .5, .16, .86, 135, .25, "light" },
	{ "c", .5, .5, .62, 0, 0, 0, "light" }, { "c", .5, .5, .26, 0, 0, 0, "dark" },
} }
G.question = { shapes = {
	{ "o", .5, .36, .36, .08, 0, 0, "light" }, { "r", .5, .6, .08, .16, 0, .3, "light" },
	{ "c", .5, .8, .1, 0, 0, 0, "light" },
} }

IconFactory.GLYPHS = G

-- the glyph of each build tag, gear slot, weapon type and potion
IconFactory.TAG = {
	Might = "sword", Guard = "shield", Swift = "wing", Precision = "target",
	Blood = "drop", Arcane = "star", Fortune = "coin", Volley = "arrows", Thorns = "thorns",
	Elements = "flask",
}
IconFactory.SLOT = { Helm = "helm", Chest = "plate", Gloves = "fist", Boots = "boot", Charm = "gem" }
IconFactory.WEAPON_FAMILY = {
	Sword = "sword", Axe = "axe", Dagger = "dagger", Mace = "hammer", Hammer = "hammer", Spear = "dagger",
	Scythe = "claw", Bow = "bow", Crossbow = "bow", Pistol = "cannon", Gun = "cannon", Staff = "staff",
	Wand = "staff", Tome = "book", Orb = "orb",
}

local function tone(name: string, color: Color3): Color3
	if name == "light" then return color:Lerp(Color3.new(1, 1, 1), 0.35)
	elseif name == "main" then return color
	elseif name == "dark" then return DARK
	elseif name == "dark2" then return color:Lerp(DARK, 0.6)
	else return ACCENT end
end

local function rotate(x: number, y: number, deg: number): (number, number)
	if deg == 0 then return x, y end
	local a = math.rad(deg)
	local dx, dy = x - .5, y - .5
	return .5 + dx * math.cos(a) - dy * math.sin(a), .5 + dx * math.sin(a) + dy * math.cos(a)
end

-- draw a glyph into `parent` (filled to its size); outline in px scales with it
function IconFactory.glyph(name: string, parent: GuiObject, color: Color3, zIndex: number?, outlinePx: number?, pxSize: number?)
	local g = G[name] or G.question
	local z = zIndex or (parent.ZIndex + 1)
	local px = pxSize or (parent.AbsoluteSize.X > 0 and parent.AbsoluteSize.X or 40)
	local outline = outlinePx or math.max(1, math.floor(px * 0.04))
	for i, s in g.shapes do
		local kind, x, y, w, h, r, round, t = s[1], s[2], s[3], s[4], s[5], s[6], s[7], s[8]
		x, y = rotate(x, y, g.rot or 0)
		local rot = (r or 0) + (g.rot or 0)
		local f = Instance.new("Frame")
		f.Name = "S" .. i
		f.AnchorPoint = Vector2.new(.5, .5)
		f.Position = UDim2.fromScale(x, y)
		f.BorderSizePixel = 0
		f.ZIndex = z
		f.BackgroundColor3 = tone(t, color)
		local corner = Instance.new("UICorner")
		if kind == "r" then
			f.Size = UDim2.fromScale(w, h)
			f.Rotation = rot
			corner.CornerRadius = UDim.new(round or 0, 0)
		elseif kind == "d" then
			f.Size = UDim2.fromScale(w, w)
			f.Rotation = 45 + rot
			corner.CornerRadius = UDim.new(0.08, 0)
		else -- circle / ring
			f.Size = UDim2.fromScale(w, w)
			corner.CornerRadius = UDim.new(.5, 0)
		end
		corner.Parent = f
		local st = Instance.new("UIStroke")
		st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		st.LineJoinMode = Enum.LineJoinMode.Round
		if kind == "o" then
			f.BackgroundTransparency = 1
			st.Color = tone(t, color)
			st.Thickness = math.max(1.5, (h or .06) * px)
		else
			st.Color = DARK
			st.Thickness = outline
			st.Transparency = 0.15
		end
		st.Parent = f
		f.Parent = parent
	end
end

-- one moving shine for every Legendary frame on screen
local shines: { UIGradient } = {}
local shineConn: RBXScriptConnection? = nil
local function addShine(g: UIGradient)
	table.insert(shines, g)
	if shineConn then return end
	shineConn = RunService.RenderStepped:Connect(function()
		local t = os.clock()
		for i = #shines, 1, -1 do
			local s = shines[i]
			if not s.Parent or not s:IsDescendantOf(game) then
				table.remove(shines, i)
			else
				s.Rotation = (t * 90) % 360
			end
		end
		if #shines == 0 and shineConn then shineConn:Disconnect(); shineConn = nil end
	end)
end

export type MakeOpts = {
	size: number?, color: Color3?, rarity: string?, parent: Instance?, zIndex: number?,
	position: UDim2?, anchor: Vector2?, dim: boolean?,
}

-- a framed icon badge
function IconFactory.make(name: string, o: MakeOpts?): Frame
	local opts: MakeOpts = o or {}
	local size = opts.size or 56
	local color = opts.color or Color3.fromRGB(200, 170, 120)
	local rarity = opts.rarity or "Common"
	local rank = RARITY_RANK[rarity] or 1
	local rc = RARITY_COLOR[rarity] or RARITY_COLOR.Common
	local z = opts.zIndex or 5

	local frame = Instance.new("Frame")
	frame.Name = "Icon_" .. name
	frame.Size = UDim2.fromOffset(size, size)
	frame.Position = opts.position or UDim2.new()
	frame.AnchorPoint = opts.anchor or Vector2.zero
	frame.BackgroundColor3 = Color3.new(1, 1, 1)
	frame.BorderSizePixel = 0
	frame.ZIndex = z
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.22, 0)
	corner.Parent = frame
	local bg = Instance.new("UIGradient")
	bg.Rotation = 90
	bg.Color = ColorSequence.new(color:Lerp(DARK, 0.45), color:Lerp(DARK, 0.88))
	bg.Parent = frame

	-- soft glow behind the glyph
	local glow = Instance.new("Frame")
	glow.Name = "Glow"
	glow.AnchorPoint = Vector2.new(.5, .5)
	glow.Position = UDim2.fromScale(.5, .5)
	glow.Size = UDim2.fromScale(.82, .82)
	glow.BackgroundColor3 = color
	glow.BackgroundTransparency = 0.72
	glow.BorderSizePixel = 0
	glow.ZIndex = z
	local gc = Instance.new("UICorner")
	gc.CornerRadius = UDim.new(.5, 0)
	gc.Parent = glow
	local gg = Instance.new("UIGradient")
	gg.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1),
	})
	gg.Parent = glow
	glow.Parent = frame

	-- the rarity frame
	local st = Instance.new("UIStroke")
	st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	st.Color = rc
	st.Thickness = math.max(1.5, size * (0.025 + rank * 0.006))
	st.Parent = frame
	if rank >= 5 then
		st.Color = Color3.new(1, 1, 1)
		local sg = Instance.new("UIGradient")
		sg.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, rc), ColorSequenceKeypoint.new(0.45, rc),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 252, 230)),
			ColorSequenceKeypoint.new(0.55, rc), ColorSequenceKeypoint.new(1, rc),
		})
		sg.Parent = st
		addShine(sg)
	end
	if rank >= 4 then
		local inner = Instance.new("Frame")
		inner.Name = "Inner"
		inner.AnchorPoint = Vector2.new(.5, .5)
		inner.Position = UDim2.fromScale(.5, .5)
		inner.Size = UDim2.new(1, -size * 0.14, 1, -size * 0.14)
		inner.BackgroundTransparency = 1
		inner.ZIndex = z
		local ic = Instance.new("UICorner")
		ic.CornerRadius = UDim.new(0.2, 0)
		ic.Parent = inner
		local is = Instance.new("UIStroke")
		is.Color = rc
		is.Thickness = 1
		is.Transparency = 0.45
		is.Parent = inner
		inner.Parent = frame
	end
	if rank >= 3 then
		for _, p in { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } } do
			local gem = Instance.new("Frame")
			gem.AnchorPoint = Vector2.new(.5, .5)
			gem.Position = UDim2.new(p[1], p[1] == 0 and size * 0.1 or -size * 0.1, p[2], p[2] == 0 and size * 0.1 or -size * 0.1)
			gem.Size = UDim2.fromOffset(math.max(4, size * 0.1), math.max(4, size * 0.1))
			gem.Rotation = 45
			gem.BackgroundColor3 = rc
			gem.BorderSizePixel = 0
			gem.ZIndex = z + 2
			gem.Parent = frame
		end
	end

	-- the drawing
	local art = Instance.new("Frame")
	art.Name = "Art"
	art.AnchorPoint = Vector2.new(.5, .5)
	art.Position = UDim2.fromScale(.5, .5)
	art.Size = UDim2.fromScale(.76, .76)
	art.BackgroundTransparency = 1
	art.ZIndex = z + 1
	art.Parent = frame
	IconFactory.glyph(name, art, color, z + 1, math.max(1, math.floor(size * 0.035)), size * 0.76)

	-- top sheen
	local sheen = Instance.new("Frame")
	sheen.Name = "Sheen"
	sheen.Size = UDim2.fromScale(1, .5)
	sheen.BackgroundColor3 = Color3.new(1, 1, 1)
	sheen.BackgroundTransparency = 0.9
	sheen.BorderSizePixel = 0
	sheen.ZIndex = z + 3
	local sc = Instance.new("UICorner")
	sc.CornerRadius = UDim.new(0.44, 0)
	sc.Parent = sheen
	local sgr = Instance.new("UIGradient")
	sgr.Rotation = 90
	sgr.Transparency = NumberSequence.new(0, 1)
	sgr.Parent = sheen
	sheen.Parent = frame

	if opts.dim then
		for _, d in frame:GetDescendants() do
			if d:IsA("Frame") then d.BackgroundTransparency = 1 - (1 - d.BackgroundTransparency) * 0.35 end
		end
	end
	if opts.parent then frame.Parent = opts.parent end
	return frame
end

-- level diamonds: filled up to `level`, the next one glowing if `preview`
function IconFactory.pips(level: number, max: number, color: Color3, size: number?, preview: boolean?): Frame
	local s = size or 10
	local row = Instance.new("Frame")
	row.Name = "Pips"
	row.BackgroundTransparency = 1
	row.Size = UDim2.fromOffset(max * (s + 4), s + 4)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.Padding = UDim.new(0, 4)
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Parent = row
	for i = 1, max do
		local holder = Instance.new("Frame")
		holder.BackgroundTransparency = 1
		holder.Size = UDim2.fromOffset(s, s + 4)
		holder.LayoutOrder = i
		local d = Instance.new("Frame")
		d.AnchorPoint = Vector2.new(.5, .5)
		d.Position = UDim2.fromScale(.5, .5)
		d.Size = UDim2.fromOffset(s * 0.74, s * 0.74)
		d.Rotation = 45
		d.BorderSizePixel = 0
		local st = Instance.new("UIStroke")
		st.Thickness = 1
		st.Color = color
		st.Parent = d
		if i <= level then
			d.BackgroundColor3 = color
		elseif preview and i == level + 1 then
			d.BackgroundColor3 = Color3.new(1, 1, 1)
			st.Color = Color3.new(1, 1, 1)
			st.Thickness = 1.5
			holder.Name = "Next"
		else
			d.BackgroundColor3 = DARK
			d.BackgroundTransparency = 0.3
			st.Transparency = 0.5
		end
		d.Parent = holder
		holder.Parent = row
	end
	return row
end

-- the glyph to draw for a shop / gear item
function IconFactory.forItem(item: any): string
	if not item then return "question" end
	if item.icon and G[item.icon] then return item.icon end
	if item.kind == "potion" then return "flask" end
	if item.kind == "heal" then return "heartplus" end
	if item.slot and IconFactory.SLOT[item.slot] then return IconFactory.SLOT[item.slot] end
	if item.family and IconFactory.WEAPON_FAMILY[item.family] then return IconFactory.WEAPON_FAMILY[item.family] end
	if item.weaponType == "Ranged" then return "bow" elseif item.weaponType == "AoE" then return "orb" end
	if item.kind == "weapon" then return "sword" end
	return "question"
end

return IconFactory
