--!strict
-- ProjectileStyles
-- Which look a shot has. The server only sends a style name; each client
-- draws it (see Client/ProjectileController).
--   arrow   bow arrows (mesh, fletching trail)
--   bolt    crossbow bolts (shorter, heavier arrow)
--   bullet  pistol / gun shots (bright tracer streak)
--   cannon  hand-cannon balls (heavy, smoking)
--   orb     staff / wand / tome magic (glowing orb, sparks, trail)
--   disc    boomerang / chakram (spinning blade)
--   enemy   enemy bolts (dark-cored orb in the enemy's colour)
--   stone   a slinger's rock
-- A foe's own Shot (Enemies) comes before the look its kind gets here.

local ProjectileStyles = {}

local BY_FAMILY: { [string]: string } = {
	Bow = "arrow", Crossbow = "bolt", Gun = "bullet",
	Staff = "orb", Wand = "orb", Tome = "orb",
}

local BY_ID: { [string]: string } = {
	Bow = "arrow", Crossbow = "bolt", Flintlock = "bullet", HandCannon = "cannon",
	Staff = "orb", Spellblade = "orb", Boomerang = "disc", Chakram = "disc",
}

function ProjectileStyles.forWeapon(weapon: any): string
	if not weapon then return "orb" end
	if weapon.Shot then return weapon.Shot end
	if BY_ID[weapon.Id] then return BY_ID[weapon.Id] end
	if weapon.Family and BY_FAMILY[weapon.Family] then return BY_FAMILY[weapon.Family] end
	local id = string.lower(weapon.Id or "")
	if id:find("bow") then return "arrow" end
	if id:find("cannon") then return "cannon" end
	if id:find("pistol") or id:find("gun") or id:find("flint") then return "bullet" end
	return "orb"
end

-- enemies: archers loose arrows, everything else spits bolts
function ProjectileStyles.forEnemy(enemyId: string?): string
	if enemyId == "Archer" then return "arrow" end
	return "enemy"
end

return ProjectileStyles
