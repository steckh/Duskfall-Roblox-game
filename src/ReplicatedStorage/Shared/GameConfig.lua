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
GameConfig.BaseXPToLevel = 35
GameConfig.XPCurveGrowth = 1.27                 -- xp-to-next multiplier per level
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
GameConfig.FloorHealthLinear = 0.25
GameConfig.FloorHealthQuad = 0.012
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
	return math.floor(GameConfig.BaseXPToLevel * (GameConfig.XPCurveGrowth ^ (level - 1)))
end

function GameConfig.IsBossFloor(floor: number): boolean
	return floor % GameConfig.FloorsPerBoss == 0
end

-- ===== Rewards =====
GameConfig.GoldScale = 0.5          -- every enemy's gold is scaled by this
GameConfig.RewardFloorGrowth = 0.04 -- XP and gold per kill grow this much a floor
GameConfig.BossHealthMult = 2.5     -- bosses are this much tougher than their table HP

-- ===== DataStore =====
GameConfig.DataStoreName = "PlayerProfile_v1"
GameConfig.DataStoreAutoSaveInterval = 120      -- seconds

-- ===== Daily reward =====
GameConfig.DailyRewardEchoes = 100
GameConfig.DailyRewardCooldown = 60 * 60 * 20   -- 20 hours

return GameConfig
