--!strict
-- RNG
-- A small seeded random generator wrapper. Using a seed per run makes runs
-- reproducible, which lets players share "seeds" with friends -> viral hook.

local RNG = {}
RNG.__index = RNG

export type RNG = {
	_rng: Random,
	Seed: number,
	Int: (self: RNG, min: number, max: number) -> number,
	Float: (self: RNG, min: number, max: number) -> number,
	Chance: (self: RNG, p: number) -> boolean,
	Pick: <T>(self: RNG, list: {T}) -> T,
	Shuffle: <T>(self: RNG, list: {T}) -> {T},
	Weighted: <T>(self: RNG, entries: {{value: T, weight: number}}) -> T,
}

function RNG.new(seed: number?): RNG
	local s = seed or math.floor(os.clock() * 1e6) % 2147483647
	local self = setmetatable({
		_rng = Random.new(s),
		Seed = s,
	}, RNG)
	return (self :: any) :: RNG
end

function RNG:Int(min: number, max: number): number
	return self._rng:NextInteger(min, max)
end

function RNG:Float(min: number, max: number): number
	return self._rng:NextNumber(min, max)
end

function RNG:Chance(p: number): boolean
	return self._rng:NextNumber() < p
end

function RNG:Pick(list)
	return list[self._rng:NextInteger(1, #list)]
end

function RNG:Shuffle(list)
	local copy = table.clone(list)
	for i = #copy, 2, -1 do
		local j = self._rng:NextInteger(1, i)
		copy[i], copy[j] = copy[j], copy[i]
	end
	return copy
end

-- entries: { {value=..., weight=10}, ... }
function RNG:Weighted(entries)
	local total = 0
	for _, e in entries do
		total += e.weight
	end
	local roll = self._rng:NextNumber() * total
	local acc = 0
	for _, e in entries do
		acc += e.weight
		if roll <= acc then
			return e.value
		end
	end
	return entries[#entries].value
end

return RNG
