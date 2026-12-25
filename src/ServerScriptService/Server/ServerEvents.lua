--!strict
-- ServerEvents
-- A single shared bus of server-side signals. Systems fire and listen here so
-- they never need to require each other directly (no circular dependencies).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Signal)

local ServerEvents = {
	EnemyDied = Signal.new(),        -- (enemyModel, killerPlayer?, enemyInfo)
	BossDied = Signal.new(),         -- (enemyModel, killerPlayer?)
	PlayerDamaged = Signal.new(),    -- (player, amount, fromPos?)
	AbilityUsed = Signal.new(),      -- (player, abilityId)
	GoldCollected = Signal.new(),    -- (player, amount)
	FloorReached = Signal.new(),     -- (player, floor)
	FloorCleared = Signal.new(),     -- (player, floor) a hero is through with a floor; may repeat
	RunWon = Signal.new(),           -- (player) at the last door, once a run, after Wins went up
	RunStarted = Signal.new(),       -- (player, runState)
	RunEnded = Signal.new(),         -- (player, summary)
	RoomGoalDone = Signal.new(),     -- (player, goalId, success), for each hero in the run
}

return ServerEvents
