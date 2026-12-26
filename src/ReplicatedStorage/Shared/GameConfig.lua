--!strict
-- GameConfig
-- Central place for all tunable numbers. Designers can balance the whole game
-- from this one file without touching gameplay code.

local GameConfig = {}

-- ===== Meta / economy =====
GameConfig.MetaCurrencyName = "Echoes"        -- earned per run, persists forever
GameConfig.RunCurrencyName = "Gold"           -- earned within a run, resets on death
GameConfig.StartingClass = "Warrior"

-- ===== Run pacing =====
GameConfig.FloorsPerBoss = 5                   -- a boss spawns on every Nth floor
GameConfig.FinalFloor = 30                      -- The Nightmare waits here; beating it wins the run
GameConfig.BaseEnemiesPerFloor = 6
GameConfig.EnemiesPerFloorGrowth = 1.35        -- multiplier of count scaling per floor
GameConfig.FloorDifficultyGrowth = 1.18        -- old compounding HP growth (unused; see GetFloorDifficulty)
GameConfig.UpgradeChoicesPerLevel = 3          -- how many boons each offer holds
GameConfig.LevelsPerBoon = 2                   -- an offer every this many levels

-- ===== Leveling =====
-- XP to the next level: 80 + 90 * (level-1)^1.45. Tuned against the floors'
-- real XP so a run reaches about level 2 after floor 1, 5-6 at the first boss,
-- 10 by floor 10, 16 by floor 20 and 21 at the Nightmare.
GameConfig.BaseXPToLevel = 80
GameConfig.XPCurveScale = 90
GameConfig.XPCurvePower = 1.45
GameConfig.MaxRunLevel = 50

-- ===== Combat feel =====
GameConfig.GlobalDamageMultiplier = 1.0
GameConfig.ExtraShotDamage = 0.5                 -- boon projectiles past the first hit for this much
GameConfig.RespawnHubAfterDeathDelay = 4        -- seconds before sending player back to hub
GameConfig.ProjectileLifetime = 4               -- seconds before a projectile despawns
GameConfig.DamageNumberLifetime = 1.0

-- ===== Camping and sniping (EnemyService) =====
-- A hero who keeps fighting from one spot draws the foes in: they speed up and
-- use their specials sooner until the hero moves on.
GameConfig.CampRadius = 10                      -- studs that count as the same spot
GameConfig.CampTime = 5                         -- seconds there before the pressure starts
GameConfig.CampForget = 2.5                     -- seconds with no foe hunting that clear it
GameConfig.CampReach = 70                       -- foes this near count, and feel it
GameConfig.CampSpeedMult = 1.25
GameConfig.CampSpecialHeadstart = 2             -- seconds sooner for special moves (bosses 1.5)
-- a foe shot from farther than this comes running for the shooter
GameConfig.SnipeRange = 35
GameConfig.SnipeSpeedMult = 1.35
GameConfig.SnipeMemory = 4                      -- seconds it stays angry after the last hit
GameConfig.FoeRushCap = 27                      -- a rush never lifts a foe above this speed

-- ===== Difficulty / scaling helpers =====
-- Enemy HP multiplier. It used to compound 18% a floor (4.4x at floor 10,
-- 23x at 20, 121x at 30), which outran any build: deep foes became sponges.
-- This curve matches the old one through floor 10, then grows gently
-- (about 10x at floor 20, 18x at 30, 29x at 40).
-- Balance pass 2: gentler again (x3.6 at floor 10, x8 at 20, x13 at 30), so
-- normal foes take about 3 hits at floor 5 and 5-6 deep down.
-- Balance pass 3: a run now holds half the boons, and weaker ones, so foes
-- give back about a fifth deep down. Gear, the Soul Tree and prestige are
-- meant to make up the rest.
GameConfig.FloorHealthLinear = 0.145
GameConfig.FloorHealthQuad = 0.0015
function GameConfig.GetFloorDifficulty(floor: number): number
	local f = math.max(floor - 1, 0)
	return 1 + GameConfig.FloorHealthLinear * f + GameConfig.FloorHealthQuad * f * f
end

-- Enemy damage grows linearly, not with the HP curve: hero health only grows
-- a few percent a level, so exponential damage turned deep bosses into
-- one-shots (the Lich hit for 400+ at floor 12, ~3500 at floor 25).
-- Balance pass 3: a gentle curve on top, for the builds that outgrew the
-- line (x1.7 at floor 10, x2.7 at 20, x3.9 at 30).
-- Balance pass 4: x1.5 at floor 10, x2.1 at 20, x2.9 at 30. Heroes with the gear
-- of someone who came down the usual way have about x1.3, x2 and x2.5 the health
-- they had at floor 5, and deeper foes hit harder by their own numbers already.
GameConfig.FloorDamageGrowth = 0.05
GameConfig.FloorDamageQuad = 0.0005
function GameConfig.GetFloorDamageScale(floor: number): number
	local f = math.max(floor - 1, 0)
	return (1 + GameConfig.FloorDamageGrowth * f + GameConfig.FloorDamageQuad * f * f) * (GameConfig.EarlyDamage[floor] or 1)
end
-- The first floors teach the game. Every room has to be cleared and little
-- heals, so floor 2 used to cost a new hero more health than they had.
GameConfig.EarlyDamage = { 0.7, 0.7, 0.75, 0.75, 0.85, 0.88, 0.9, 0.93, 0.96 }
-- seconds of warning before a normal foe's blow lands (bosses have their own);
-- 0.28 is about as fast as people react, so the first floors give more
GameConfig.EarlyWindup = { 0.45, 0.45, 0.4, 0.4, 0.35, 0.35 }
function GameConfig.FoeWindup(floor: number): number
	return GameConfig.EarlyWindup[floor] or 0.28
end

function GameConfig.GetXPToLevel(level: number): number
	return math.floor(GameConfig.BaseXPToLevel + GameConfig.XPCurveScale * math.max(level - 1, 0) ^ GameConfig.XPCurvePower)
end

function GameConfig.IsBossFloor(floor: number): boolean
	return floor % GameConfig.FloorsPerBoss == 0
end

-- ===== Rewards =====
GameConfig.GoldScale = 0.35         -- every enemy's gold is scaled by this
GameConfig.RewardFloorGrowth = 0    -- XP and gold per kill grow this much a floor
                                    -- (deeper foes already give more)
GameConfig.ShopPriceGrowth = 0.18   -- shop prices rise this much a floor
-- Bosses: table HP x BossHealthMult, +3% a floor. They no longer ride the
-- normal HP curve, which stacked on their own table growth and made deep
-- bosses take minutes. Balance pass 4, measured with tools/qa/boss_bot.lua: a
-- hero with the gear, weapon and upgrades of someone who came down the usual way
-- takes about 35s for the first boss and 90s for the Nightmare, and a plain
-- blow costs them 8% of their health at floor 5, 15 to 20% from 10 to 25 and a
-- quarter below. (Before, floor 10 took 100s and floor 25 over 200.)
GameConfig.BossHealthMult = 2.7
GameConfig.BossFloorGrowth = 0.03
GameConfig.FirstBossHealth = 0.65       -- the first boss is met with next to no build
function GameConfig.GetBossHealthScale(floor: number): number
	return GameConfig.BossHealthMult * (1 + GameConfig.BossFloorGrowth * math.max(floor - 1, 0))
		* (floor <= 5 and GameConfig.FirstBossHealth or 1)
end

-- ===== DataStore =====
-- Studio playtests share the live game's saves. To test without touching them,
-- set the workspace attribute QAStore to a name: every store gets it as a prefix.
local qa = game:GetService("RunService"):IsStudio() and workspace:GetAttribute("QAStore")
GameConfig.StorePrefix = type(qa) == "string" and qa .. "_" or ""
GameConfig.DataStoreName = GameConfig.StorePrefix .. "PlayerProfile_v1"
GameConfig.DataStoreAutoSaveInterval = 60       -- seconds

-- ===== floor size =====
-- rooms per floor grow with depth; enemy XP and gold are scaled so a floor
-- pays about what a 7-room floor did (the level curve was fitted to that)
function GameConfig.RoomRange(floor: number): (number, number)
	return math.min(6, 3 + math.floor(floor / 8)), math.min(12, 6 + math.floor(floor / 4))
end
function GameConfig.RoomRewardScale(floor: number): number
	local lo, hi = GameConfig.RoomRange(floor)
	return 7 / ((lo + hi) / 2) * (GameConfig.EarlyReward[floor] or GameConfig.FewerFoesPay(floor))
end

-- the fewest and most foes in a fight: 3-5 on floors 1 and 2, 4-6 on floor 3,
-- 4-7 on floor 4, 5-8 from 5 to 8, 6-9 on 10, 8-11 on 20, 11-14 on 30. It used to
-- double between floors 5 and 10 (11-14 there), just as each foe also grew three
-- times as strong: a room took four times as long and cost fourteen times the
-- health (measured with tools/qa/boss_bot.lua, BossRooms).
GameConfig.EarlyFoes = { { 3, 5 }, { 3, 5 }, { 4, 6 }, { 4, 7 }, { 5, 8 } }
-- fewer foes there, so each pays more: a floor is worth what it was
GameConfig.EarlyReward = { 1.125, 1.375, 1.1, 1.18, 1.15 }
function GameConfig.RoomFoes(floor: number): (number, number)
	local early = GameConfig.EarlyFoes[floor]
	if early then return early[1], early[2] end
	local base = math.min(11, 5 + math.floor((floor - 5) * 0.24))
	return base, base + 3
end
-- from floor 6 on each foe pays for the ones that no longer come, so a floor is
-- worth what the level curve was fitted to
function GameConfig.FewerFoesPay(floor: number): number
	local old = 3 + math.floor(0.45 * floor + 0.035 * floor * floor)
	local lo, hi = GameConfig.RoomFoes(floor)
	return math.max(1, (math.min(old, 14) + math.min(old + 3, 14)) / (lo + hi))
end

-- ===== stat ceilings (RunManager:DeriveStats) =====
GameConfig.MoveSpeedCap = 1.4     -- x base move speed
-- with no fight on, heroes jog: rooms are a walk apart, and that walk should be short
GameConfig.TravelSpeedMult = 1.3
GameConfig.TravelSpeedCap = 36    -- studs/s, so a fast build doesn't outrun the camera
GameConfig.RollCooldown = 2       -- seconds between dodge rolls (untouchable for 0.34 of them)
GameConfig.AttackSpeedCap = 2.2   -- x base attack speed
GameConfig.CritChanceCap = 0.6

-- ===== staying alive (CombatService) =====
-- Defences used to multiply until 4% of a hit got through, and lifesteal gave
-- back a fifth of the hero's health every second. With everything at its
-- ceiling about a quarter of the damage now lands.
GameConfig.ArmorBlockCap = 0.45         -- armor stops at most this much of a hit
GameConfig.DamageReductionCap = 0.35
GameConfig.DodgeCap = 0.35
GameConfig.HealthMultSoft = 2.5         -- max health bonuses past this count half
GameConfig.HitCap = 0.6                 -- no single hit takes more of max health than this
GameConfig.FloorHeal = 0.3              -- going down a floor gives back this much of max health
-- lifesteal, heal on kill and weapon siphons share one pool (of max health)
GameConfig.SustainPerSecond = 0.01
GameConfig.SustainBurst = 0.04          -- how much the pool holds when full

-- ===== Daily reward =====
GameConfig.DailyRewardEchoes = 100
GameConfig.DailyRewardCooldown = 60 * 60 * 20   -- 20 hours
-- a login streak: each day in a row pays more; day 7 adds Soul Shards and the
-- streak loops. Missing more than StreakGrace since the last claim resets it.
GameConfig.DailyStreakEchoes = { 100, 150, 200, 250, 300, 400, 600 }
GameConfig.PartyHealthPerHero = 0.65 -- extra foe health for each hero past the first
GameConfig.DailyStreakShards = { 0, 0, 0, 0, 0, 0, 1 }
GameConfig.DailyStreakGrace = 60 * 60 * 48

return GameConfig
