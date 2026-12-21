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
GameConfig.HealOnFloorClearPct = 0.25          -- heal % of max HP after clearing a floor
GameConfig.UpgradeChoicesPerLevel = 3          -- how many boons offered on level up

-- ===== Leveling =====
-- XP to the next level: 40 + 54 * (level-1)^1.4. Tuned against the floors'
-- real XP so a run reaches about level 3 after floor 1, 7 at the first boss,
-- 13 by floor 10, 21 by floor 20 and 27 at the Nightmare.
GameConfig.BaseXPToLevel = 40
GameConfig.XPCurveScale = 54
GameConfig.XPCurvePower = 1.4
GameConfig.MaxRunLevel = 50

-- ===== Combat feel =====
GameConfig.GlobalDamageMultiplier = 1.0
GameConfig.RespawnHubAfterDeathDelay = 4        -- seconds before sending player back to hub
GameConfig.ProjectileLifetime = 4               -- seconds before a projectile despawns
GameConfig.DamageNumberLifetime = 1.0

-- ===== Difficulty / scaling helpers =====
-- Enemy HP multiplier. It used to compound 18% a floor (4.4x at floor 10,
-- 23x at 20, 121x at 30), which outran any build: deep foes became sponges.
-- This curve matches the old one through floor 10, then grows gently
-- (about 10x at floor 20, 18x at 30, 29x at 40).
-- Balance pass 2: gentler again (x3.6 at floor 10, x8 at 20, x13 at 30), so
-- normal foes take about 3 hits at floor 5 and 5-6 deep down.
GameConfig.FloorHealthLinear = 0.18
GameConfig.FloorHealthQuad = 0.002
function GameConfig.GetFloorDifficulty(floor: number): number
	local f = math.max(floor - 1, 0)
	return 1 + GameConfig.FloorHealthLinear * f + GameConfig.FloorHealthQuad * f * f
end

-- Enemy damage grows linearly, not with the HP curve: hero health only grows
-- a few percent a level, so exponential damage turned deep bosses into
-- one-shots (the Lich hit for 400+ at floor 12, ~3500 at floor 25).
GameConfig.FloorDamageGrowth = 0.07 -- +7% of base damage per floor
function GameConfig.GetFloorDamageScale(floor: number): number
	return 1 + GameConfig.FloorDamageGrowth * math.max(floor - 1, 0)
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
-- bosses take minutes. Aim: ~25s at floor 5 up to ~55s for the Nightmare.
GameConfig.BossHealthMult = 3.1
GameConfig.BossFloorGrowth = 0.03
function GameConfig.GetBossHealthScale(floor: number): number
	return GameConfig.BossHealthMult * (1 + GameConfig.BossFloorGrowth * math.max(floor - 1, 0))
end

-- ===== DataStore =====
GameConfig.DataStoreName = "PlayerProfile_v1"
GameConfig.DataStoreAutoSaveInterval = 60       -- seconds

-- ===== floor size =====
-- rooms per floor grow with depth; enemy XP and gold are scaled so a floor
-- pays about what a 7-room floor did (the level curve was fitted to that)
function GameConfig.RoomRange(floor: number): (number, number)
	return math.min(6, 3 + math.floor(floor / 8)), math.min(12, 6 + math.floor(floor / 4))
end
function GameConfig.RoomRewardScale(floor: number): number
	local lo, hi = GameConfig.RoomRange(floor)
	return 7 / ((lo + hi) / 2)
end

-- ===== stat ceilings (RunManager:DeriveStats) =====
GameConfig.MoveSpeedCap = 1.55    -- x base move speed
GameConfig.AttackSpeedCap = 2.2   -- x base attack speed
GameConfig.CritChanceCap = 0.6

-- ===== Daily reward =====
GameConfig.DailyRewardEchoes = 100
GameConfig.DailyRewardCooldown = 60 * 60 * 20   -- 20 hours
-- a login streak: each day in a row pays more; day 7 adds Soul Shards and the
-- streak loops. Missing more than StreakGrace since the last claim resets it.
GameConfig.DailyStreakEchoes = { 100, 150, 200, 250, 300, 400, 600 }
GameConfig.DailyStreakShards = { 0, 0, 0, 0, 0, 0, 2 }
GameConfig.DailyStreakGrace = 60 * 60 * 48

return GameConfig
