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
GameConfig.BaseEnemiesPerFloor = 6
GameConfig.EnemiesPerFloorGrowth = 1.35        -- multiplier of count scaling per floor
GameConfig.FloorDifficultyGrowth = 1.18        -- enemy HP/damage multiplier per floor
GameConfig.HealOnFloorClearPct = 0.25          -- heal % of max HP after clearing a floor
GameConfig.UpgradeChoicesPerLevel = 3          -- how many boons offered on level up

-- ===== Leveling =====
GameConfig.BaseXPToLevel = 25
GameConfig.XPCurveGrowth = 1.22                 -- xp-to-next multiplier per level
GameConfig.MaxRunLevel = 50

-- ===== Combat feel =====
GameConfig.GlobalDamageMultiplier = 1.0
GameConfig.RespawnHubAfterDeathDelay = 4        -- seconds before sending player back to hub
GameConfig.ProjectileLifetime = 4               -- seconds before a projectile despawns
GameConfig.DamageNumberLifetime = 1.0

-- ===== Difficulty / scaling helpers =====
function GameConfig.GetFloorDifficulty(floor: number): number
	return GameConfig.FloorDifficultyGrowth ^ (floor - 1)
end

-- Enemy damage grows linearly, not with the HP curve: hero health only grows
-- a few percent a level, so exponential damage turned deep bosses into
-- one-shots (the Lich hit for 400+ at floor 12, ~3500 at floor 25).
GameConfig.FloorDamageGrowth = 0.07 -- +7% of base damage per floor
function GameConfig.GetFloorDamageScale(floor: number): number
	return 1 + GameConfig.FloorDamageGrowth * math.max(floor - 1, 0)
end

function GameConfig.GetEnemyCount(floor: number): number
	return math.floor(GameConfig.BaseEnemiesPerFloor * (GameConfig.EnemiesPerFloorGrowth ^ (floor - 1) ^ 0.6))
end

function GameConfig.GetXPToLevel(level: number): number
	return math.floor(GameConfig.BaseXPToLevel * (GameConfig.XPCurveGrowth ^ (level - 1)))
end

function GameConfig.IsBossFloor(floor: number): boolean
	return floor % GameConfig.FloorsPerBoss == 0
end

-- ===== DataStore =====
GameConfig.DataStoreName = "PlayerProfile_v1"
GameConfig.DataStoreAutoSaveInterval = 120      -- seconds

-- ===== Daily reward =====
GameConfig.DailyRewardEchoes = 100
GameConfig.DailyRewardCooldown = 60 * 60 * 20   -- 20 hours

return GameConfig
