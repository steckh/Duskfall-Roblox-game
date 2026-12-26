--!strict
-- Shades
-- When a hero falls, the Dusk keeps a copy of them: their class, looks, weapon
-- and the floor they fell on. A later run meets that copy as a foe (see
-- Server/ShadeService and Client/ShadeBody). This module says what a record may
-- hold and how strong the shade made from it is; it touches no saves itself.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared

local Classes = require(Shared.Classes)
local GameConfig = require(Shared.GameConfig)
local HeroLooks = require(Shared.HeroLooks)
local ProjectileStyles = require(Shared.ProjectileStyles)
local Weapons = require(Shared.Weapons)

local Shades = {}

Shades.FIRST_FLOOR = 4          -- nobody leaves or meets a shade above this
Shades.LATE = 2                 -- an own shade with no room on its floor waits this many floors on
Shades.FRIEND_REACH = 2         -- a friend's shade turns up this near to where they fell
Shades.FRIEND_CHANCE = 0.5      -- per floor in reach of one
Shades.GOLD_BACK = 0.5          -- of what the hero was carrying
Shades.GOLD_PER_FLOOR = 12      -- the least a shade is worth, and what a friend's pays
Shades.GOLD_CAP_PER_FLOOR = 60  -- the most
Shades.MADE_PAY = 0.5           -- of a friend's, for one the Haunted pact made up (and no gear)
Shades.COLOR = Color3.fromRGB(176, 142, 255)

-- floor: where they fell; gold: what they carried; at: when (tells two deaths apart)
export type Record = { class: string, look: string, gear: string, weapon: string, floor: number, gold: number, at: number }

-- the move each class ability becomes, and the body move the client plays for it
Shades.POWERS = {
	Whirlwind = "Whirlwind", Meteor = "Meteor", Dash = "Dash", Shadowstep = "Shadowstep",
	FrostNova = "FrostNova", Leap = "Leap", FanTheHammer = "Fan", SoulHarvest = "SoulHarvest", Thunderstorm = "Storm",
	Waylight = "PlantLamp", LetItOut = "Leap",
} :: { [string]: string }

local function number(v: any, low: number, high: number): number
	if type(v) ~= "number" or v ~= v then return low end
	return math.clamp(math.floor(v), low, high)
end

-- anything (a save, a friend's record) into a record that can be fought, or nil
function Shades.clean(raw: any): Record?
	if type(raw) ~= "table" then return nil end
	local class = type(raw.class) == "string" and Classes[raw.class]
	local floor = number(raw.floor, 0, 9999)
	if type(class) ~= "table" or floor < Shades.FIRST_FLOOR then return nil end
	local weapon = raw.weapon
	if type(weapon) ~= "string" or type(Weapons[weapon]) ~= "table" then weapon = class.StartingWeapon end
	local gear = raw.gear
	if type(gear) ~= "string" or #gear > 300 then gear = "" end
	return {
		class = class.Id, look = HeroLooks.encode(HeroLooks.decode(raw.look)), gear = gear, weapon = weapon,
		floor = floor, gold = number(raw.gold, 0, 1e7), at = number(raw.at, 0, 1e11),
	}
end

-- gold for beating one on `floor`; `own` when it is the hero's own
function Shades.purse(rec: Record, floor: number, own: boolean): number
	local least = Shades.GOLD_PER_FLOOR * floor
	if not own then return least end
	return math.clamp(math.floor(rec.gold * Shades.GOLD_BACK), least, math.max(least, Shades.GOLD_CAP_PER_FLOOR * rec.floor))
end

-- The foe a record makes, before the floor's own scaling (EnemyService:Spawn).
-- About as strong as an elite: common foes on deep floors are stronger ones, so
-- the shade's own numbers rise with the floor too.
function Shades.foe(rec: Record, name: string, floor: number): any
	local class = Classes[rec.class]
	local stats = class.BaseStats
	local weapon = Weapons[rec.weapon] :: any
	local ranged = weapon.Type ~= "Melee"
	local deep = math.clamp(floor, Shades.FIRST_FLOOR, GameConfig.FinalFloor) - Shades.FIRST_FLOOR
	return {
		Id = "Shade", Name = name,
		MaxHealth = (150 + 18 * deep) * math.clamp(stats.MaxHealth / 130, 0.8, 1.25),
		Damage = (15 + 2.2 * deep) * (ranged and 0.8 or 1),
		MoveSpeed = stats.MoveSpeed * 0.7,
		AttackRange = ranged and 40 or 6,
		AttackCooldown = (ranged and 1.7 or 1.15) / stats.AttackSpeed,
		XP = 45 + 5 * deep, Gold = 20 + 3 * deep,
		Color = class.Color:Lerp(Shades.COLOR, 0.6),
		Size = Vector3.new(3.4, 5.6, 3.4), Tier = 5, Ranged = ranged,
		Behavior = "shade", Power = class.Ability,
		Shot = ranged and ProjectileStyles.forWeapon(weapon) or nil,
		Shade = rec,
	}
end

return Shades
