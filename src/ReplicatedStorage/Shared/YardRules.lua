--!strict
-- YardRules
-- The practice yard's numbers (Server/Yard runs it, Client/YardPanel draws it).

return {
	DUMMIES = 3,
	CALL = 4,                   -- foes for one call
	MOST = 8,                   -- foes at a time
	TRY_SECONDS = 180,          -- a hero not owned yet leaves again after this
	DEPTHS = { 1, 9, 19, 29, 34 }, -- where the foes can come from, once reached
	LEVEL = 5,                  -- the least level a hero practises at
	FOOT = 1.5,                 -- a room's floor lies this far above its centre
}
