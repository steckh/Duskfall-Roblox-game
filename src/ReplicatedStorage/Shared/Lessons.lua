--!strict
-- Lessons
-- What the end-of-run screen teaches a fallen hero: how to answer the move that
-- struck them down, and the one thing in the castle that would help most.
-- `Lessons.dodge` is drawn by RunUI, `Lessons.nextStep` is picked by RunManager.

local Enemies = require(script.Parent.Enemies)
local Gear = require(script.Parent.Gear)
local MetaShop = require(script.Parent.MetaShop)
local SoulTree = require(script.Parent.SoulTree)
local Hazards = require(script.Parent.Hazards)

local Lessons = {}

-- by a foe's move (Enemies: Behavior)
Lessons.MOVES = {
	split = "It bursts into two small ones. Step back as it dies, then finish them.",
	leap = "It jumps on the marked spot. Step off the mark, then hit it as it lands.",
	charge = "It runs straight down the marked lane. Step sideways, not back.",
	stomp = "The ring on the ground shows how far it reaches. Walk out, then come back in.",
	fan = "Its three bolts spread out. Stand to its side, or get close before it throws.",
	blink = "It vanishes and comes back out of reach. Save a roll for when it returns.",
	summon = "It keeps raising others. Kill it first and let the small ones follow you.",
	shade = "A fallen hero fights with that hero's own ability. Leave the marked ground at once.",
	bomb = "It stops, lights a fuse and bursts. Kill or stun it in time, or get out of the ring.",
	lob = "Its throw lands on the marked spot. Keep moving and close in between two throws.",
	burrow = "Watch the ground, not the foe: it comes up where the mark is.",
	erupt = "It comes up on the mark, then spits a fan. Step off, and to its side.",
	guard = "Its shield stops blows from the front. Go round it, or strike while it bashes: the shield is down then.",
	rally = "Its drum hurries every foe near it. Take the drummer down first.",
	hook = "It drags in whoever stands on its line. Step aside when the line shows.",
	ambush = "It jumps on the marked spot when you come near. Step off, then strike while it recovers.",
	mend = "It heals the others. Kill it first, or stand between them.",
	thrust = "Its stab is long but narrow. One step to the side and it misses.",
	roll = "It rolls down the lane and once more off the wall. Then it is dizzy: that is your moment.",
	beam = "The ray starts beside you and sweeps across. Get behind something solid, or roll through it.",
	combo = "It swings three times. Stay out until the third, then strike.",
	latch = "Once it is on your back, only a roll shakes it off.",
	mirror = "Only one of the three is real. The false ones fall to a single hit.",
	boulder = "It throws from afar and stomps up close. Stay at middle range until it moves.",
	stalk = "It is hard to see until it pounces. Keep your back to a wall and roll when it shimmers.",
	barrier = "Its ice soaks up your blows. Keep hitting until it breaks: that stuns it.",
	breath = "Fire fills the marked cone. Run past its side, not away from it.",
	onslaught = "It charges, then swings twice. Step off the lane and wait out both swings.",
	shockwave = "The wave stays in its lane. Step off it, or roll through.",
	lure = "Its light pulls you in for a bite. Walk away from the light as soon as it glows.",
	voltage = "Lightning strikes where you stand, three times. Keep walking and don't turn back.",
	surge = "The water is broad and slow. Go to its edge, or roll through it.",
	plunge = "It lands on the mark and leaves brine there. Move well clear and don't walk back in.",
	riftstrike = "When it vanishes it is about to stand behind you. Roll, then turn round.",
	trail = "It spoils the ground it walks on. Fight it on clean ground.",
	spores = "Its spores linger where it dies. Kill it, then leave the spot.",
}
-- foes with no move of their own
Lessons.PLAIN = {
	Ranged = "It shoots from afar. Close in from the side, or put a pillar between you.",
	Melee = "It winds up before every blow. Step back when it raises its arm, then strike.",
}
Lessons.BOSSES = {
	Boss_SlimeKing = "His slam shows as a ring: walk out of it. Clear his brood before it surrounds you.",
	Boss_BoneLord = "He throws from afar and raises skeletons. Stay close to him and strike between two calls.",
	Boss_SpiderQueen = "She leaps on the marked spot and calls spiders. Step off, then clear the small ones first.",
	Boss_BruteChieftain = "He charges down the marked lane, three times once he is hurt. Sidestep each one.",
	Boss_Archmage = "After he vanishes, bolts fly out in a ring. Stand far off, where the gaps are wide.",
	Boss_Lich = "His ring of bolts comes twice once he is hurt. Slip through a gap, then through the next.",
	Boss_DuskWyrm = "Its breath sweeps across the ground before it. Get to its side or behind it and strike there.",
	Boss_Titan = "Rocks fall on every mark, and the first one is always yours. Keep moving until they land.",
	Boss_Nightmare = "When it fades it is about to land behind you. Roll away at once and wait for the ring to pass.",
	Boss_Foreman = "The ground breaks in lanes. Stand between two of them, then move: a second row follows.",
	Boss_Tide = "Walk against its breath until it lets go. Between two waves there is always a dry lane.",
}
Lessons.HAZARDS = {
	ceiling = "A shadow shows where the rock will land. Step out of it.",
	kegs = "One blow lights a keg. Strike it when foes stand around it, not you.",
	cart = "When the bell rings, get off the rails.",
	crystals = "Strike one, then get well back or stand right beside it: the burst is a ring.",
	ice = "Thin ice holds you for a second. Cross it, never stop on it.",
	vents = "The vents glow for a second before they blow. Move when they light up.",
	flood = "When the bell rings, get on a raft and stay there until the water falls.",
	slime = "Slime falls on the marks and slows whoever stands in it. Fight on clean ground.",
	webs = "A web falls on every mark and holds you there. Step off before it lands.",
	night = "The black pools keep hurting. Lead the fight to clear ground.",
	ground = "Burning ground keeps hurting. Step off it first, then fight.",
}
local KIND_OF: { [string]: string } = {} -- what the end screen calls it -> the hazard
for kind, name in Hazards.SLAYER do KIND_OF[name] = kind end

-- how to answer what killed the hero: `id` is the foe's (nil for the dungeon's
-- own dangers), `name` what the end screen calls it
function Lessons.dodge(id: string?, name: string?): string?
	local hazard = name and KIND_OF[name]
	if hazard then return Lessons.HAZARDS[hazard] end
	if not id then return nil end
	if Lessons.BOSSES[id] then return Lessons.BOSSES[id] end
	local def = (Enemies :: any)[id]
	if type(def) ~= "table" then return name and name:match("'s Shade$") and Lessons.MOVES.shade or nil end
	return def.Behavior and Lessons.MOVES[def.Behavior] or (def.Ranged and Lessons.PLAIN.Ranged or Lessons.PLAIN.Melee)
end

-- the one thing to do before going down again, from what the profile holds
function Lessons.nextStep(profile: any, classId: string): string?
	-- gear in the stash for a place where nothing is worn, or clearly better
	local gear = profile.Gear
	if gear and gear.Stash and gear.Equip then
		local worn = gear.Equip[classId] or {}
		local byId = {}
		for _, item in gear.Stash do byId[item.id] = item end
		local taken = {}
		for _, set in gear.Equip do for _, id in set do taken[id] = true end end
		local bestGain, best, bare = 0, nil, false
		for _, item in gear.Stash do
			local base = Gear.BASES[item.base]
			if not base or taken[item.id] then continue end
			local now = byId[worn[base.Slot]]
			local gain = Gear.score(item) - (now and Gear.score(now) * 1.15 or 0)
			if gain > bestGain then bestGain, best, bare = gain, item, now == nil end
		end
		if best then
			return bare and ("Your %s slot is empty and %s is in your stash. Put it on in the castle: Heroes, then Gear."):format(Gear.BASES[best.base].Slot:lower(), Gear.nameOf(best))
				or ("%s in your stash beats what you wear. Swap it in the castle: Heroes, then Gear."):format(Gear.nameOf(best))
		end
	end
	-- a permanent upgrade within reach: the ones that keep a hero alive first
	local levels = profile.MetaLevels or {}
	for _, id in { "Health", "Damage", "Crit", "Speed" } do
		local have = levels[id] or 0
		local cost = MetaShop.costFor(id, have)
		if cost <= (profile.Echoes or 0) then
			return ("You can afford %s %d (%d Echoes). Buy it at the castle's Forge: it lasts for every run."):format(MetaShop[id].Name, have + 1, cost)
		end
	end
	local soul = profile.Soul
	if soul then
		for _, n in SoulTree.Nodes do
			if not SoulTree.blocker(soul, n.Id) then
				return ("You hold %d Soul Shard%s. %s is open in the Soul Tree."):format(soul.Shards, soul.Shards == 1 and "" or "s", n.Name)
			end
		end
	end
	-- nothing to buy: how far off the next upgrade is
	local cost = MetaShop.costFor("Health", levels.Health or 0)
	if cost < math.huge then
		return ("%d more Echoes buy %s %d, which lasts for every run."):format(cost - (profile.Echoes or 0), MetaShop.Health.Name, (levels.Health or 0) + 1)
	end
	return nil
end

return Lessons
