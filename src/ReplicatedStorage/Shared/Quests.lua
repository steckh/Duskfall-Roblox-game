--!strict
-- Quests
-- Persistent questlines that span across runs (meta progression). Quests chain
-- via the Next field to form questlines. Completing quests grants Echoes and can
-- unlock classes -> gives players long-term goals and reasons to return (viral retention).
--
-- Quest Types and how progress is reported (see QuestService):
--   "Kill"        -> +1 per enemy defeated
--   "KillBoss"    -> +1 per boss defeated
--   "ReachFloor"  -> progress set to highest floor reached in a run
--   "CollectGold" -> += gold collected this run
--   "UseAbility"  -> +1 per ability cast
--   "CompleteRuns"-> +1 per run finished (win or lose)
--   "WinRun"      -> +1 per run where a boss floor milestone is cleared

export type Quest = {
	Id: string,
	Name: string,
	Description: string,
	Type: string,
	Target: number,
	RewardEchoes: number,
	UnlockClass: string?,
	Next: string?,         -- next quest in the line
	Line: string,          -- questline name, for grouping in UI
}

local Quests: { [string]: Quest } = {
	-- ===== The Proving questline =====
	Proving_1 = {
		Id = "Proving_1", Name = "First Blood", Line = "The Proving",
		Description = "Defeat 15 enemies.", Type = "Kill", Target = 15,
		RewardEchoes = 75, Next = "Proving_2",
	},
	Proving_2 = {
		Id = "Proving_2", Name = "Descent", Line = "The Proving",
		Description = "Reach floor 5 in a single run.", Type = "ReachFloor", Target = 5,
		RewardEchoes = 150, Next = "Proving_3",
	},
	Proving_3 = {
		Id = "Proving_3", Name = "Giant Slayer", Line = "The Proving",
		Description = "Defeat your first boss.", Type = "KillBoss", Target = 1,
		RewardEchoes = 250, UnlockClass = "Mage", Next = "Proving_4",
	},
	Proving_4 = {
		Id = "Proving_4", Name = "Deeper Still", Line = "The Proving",
		Description = "Reach floor 10 in a single run.", Type = "ReachFloor", Target = 10,
		RewardEchoes = 400, UnlockClass = "Ranger", Next = nil,
	},

	-- ===== The Hoarder questline =====
	Hoarder_1 = {
		Id = "Hoarder_1", Name = "Pocket Change", Line = "The Hoarder",
		Description = "Collect 500 gold total.", Type = "CollectGold", Target = 500,
		RewardEchoes = 100, Next = "Hoarder_2",
	},
	Hoarder_2 = {
		Id = "Hoarder_2", Name = "Treasure Hunter", Line = "The Hoarder",
		Description = "Collect 2,500 gold total.", Type = "CollectGold", Target = 2500,
		RewardEchoes = 300, UnlockClass = "Assassin", Next = nil,
	},

	-- ===== The Veteran questline =====
	Veteran_1 = {
		Id = "Veteran_1", Name = "No Stranger to Death", Line = "The Veteran",
		Description = "Complete 5 runs.", Type = "CompleteRuns", Target = 5,
		RewardEchoes = 150, Next = "Veteran_2",
	},
	Veteran_2 = {
		Id = "Veteran_2", Name = "Spellblade", Line = "The Veteran",
		Description = "Cast 50 abilities.", Type = "UseAbility", Target = 50,
		RewardEchoes = 200, Next = "Veteran_3",
	},
	Veteran_3 = {
		Id = "Veteran_3", Name = "Legend", Line = "The Veteran",
		Description = "Reach floor 20 in a single run.", Type = "ReachFloor", Target = 20,
		RewardEchoes = 1000, UnlockClass = "Frostweaver", Next = nil,
	},

	-- ===== The Slayer questline =====
	Slayer_1 = {
		Id = "Slayer_1", Name = "Cull the Weak", Line = "The Slayer",
		Description = "Defeat 100 enemies.", Type = "Kill", Target = 100,
		RewardEchoes = 200, Next = "Slayer_2",
	},
	Slayer_2 = {
		Id = "Slayer_2", Name = "Bonebreaker", Line = "The Slayer",
		Description = "Defeat 500 enemies.", Type = "Kill", Target = 500,
		RewardEchoes = 600, Next = "Slayer_3",
	},
	Slayer_3 = {
		Id = "Slayer_3", Name = "Boss Hunter", Line = "The Slayer",
		Description = "Defeat 5 bosses.", Type = "KillBoss", Target = 5,
		RewardEchoes = 800, Next = "Slayer_4",
	},
	Slayer_4 = {
		Id = "Slayer_4", Name = "Nightmare's Bane", Line = "The Slayer",
		Description = "Defeat 15 bosses.", Type = "KillBoss", Target = 15,
		RewardEchoes = 2000, Next = nil,
	},

	-- ===== The Conqueror questline =====
	Conqueror_1 = {
		Id = "Conqueror_1", Name = "Stormchaser", Line = "The Conqueror",
		Description = "Reach floor 15 in a single run.", Type = "ReachFloor", Target = 15,
		RewardEchoes = 500, Next = "Conqueror_2",
	},
	Conqueror_2 = {
		Id = "Conqueror_2", Name = "Champion", Line = "The Conqueror",
		Description = "Win 3 runs (clear a boss milestone).", Type = "WinRun", Target = 3,
		RewardEchoes = 900, Next = "Conqueror_3",
	},
	Conqueror_3 = {
		Id = "Conqueror_3", Name = "The Abyss Beckons", Line = "The Conqueror",
		Description = "Reach floor 25 in a single run.", Type = "ReachFloor", Target = 25,
		RewardEchoes = 1500, Next = "Conqueror_4",
	},
	Conqueror_4 = {
		Id = "Conqueror_4", Name = "Undying", Line = "The Conqueror",
		Description = "Complete 25 runs.", Type = "CompleteRuns", Target = 25,
		RewardEchoes = 3000, Next = nil,
	},
}

-- The quest that starts each line (used to seed new profiles).
Quests.LineStarts = { "Proving_1", "Hoarder_1", "Veteran_1", "Slayer_1", "Conqueror_1" }

function Quests.allLines(): { string }
	return { "The Proving", "The Hoarder", "The Veteran", "The Slayer", "The Conqueror" }
end

return Quests
