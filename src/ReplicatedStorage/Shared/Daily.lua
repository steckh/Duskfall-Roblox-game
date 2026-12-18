--!strict
-- Daily Descent
-- Everyone gets the same dungeon each UTC day: one shared seed and one
-- featured Pact. Any hero may take it; the first attempt of the day is the
-- ranked one (double Echoes, posted to the day's leaderboard). Later attempts
-- are practice. The server owns the seed and pact; clients only display them.

local Pacts = require(script.Parent.Pacts)

local Daily = {}

Daily.ECHO_MULT = 2 -- ranked attempt reward
Daily.BOARD_SIZE = 10

-- days since the Unix epoch (UTC); the daily changes at 00:00 UTC
function Daily.day(t: number?): number
	return math.floor((t or os.time()) / 86400)
end

-- a well-mixed seed from the day number (same on every server)
function Daily.seedFor(day: number): number
	local x = (day * 2654435761 + 97531) % 2147483647
	x = (x * 48271) % 2147483647
	return x
end

-- the featured Pact: walks the list in a shuffled-looking order
function Daily.pactFor(day: number): string
	local list = Pacts.List
	return list[((day * 7 + 3) % #list) + 1].Id
end

-- "Dec 18" for the panel header
function Daily.label(day: number): string
	return os.date("!%b %d", day * 86400) :: string
end

-- seconds until the next daily
function Daily.secondsLeft(t: number?): number
	local now = t or os.time()
	return (Daily.day(now) + 1) * 86400 - now
end

return Daily
