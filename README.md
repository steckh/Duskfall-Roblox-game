# Duskfall — a Roblox Cave-Roguelike RPG

Duskfall is a complete, **dark-fantasy cave roguelike** for Roblox, written in
Luau. You descend through procedurally generated, multi-room cave floors, clear
sealed combat rooms, raid shops/treasure/altars, fight a boss every fifth floor,
and cash your run out into permanent meta-progression.

Everything — the caves, the rooms, the enemies, the UI, the weapons and armor, the
slash VFX, the minimap — is **built from code at runtime**. There are no imported
meshes, textures, or animations, so the project runs immediately after you load
the scripts. Swap in your own art and animation assets whenever you like.

The codebase is ~5,900 lines of Luau across 37 modules, organized to mirror
Roblox Studio's service hierarchy and ready for [Rojo](https://rojo.space) or
manual install.

---

## Gameplay

**The loop.** From the Hub you pick a hero, optionally type a **seed**, and
descend. Each floor is a connected graph of **3–11 cave rooms**. Walking into a
combat room drops **stone gates** across its doorways, sealing you in until you
clear every enemy; then the gates lower. Somewhere on the floor is the **exit
room**. Its glowing door stays sealed until **every room on the floor is clear**
(a merchant, chest or shrine room counts as soon as you walk in); the map says
how many are left. The order is up to you. Every **5th floor** is a boss,
waiting in the exit room.

**Special rooms.** Some rooms are non-combat and hold a glowing interactable
(walk up and press **E**):
- **Shop** — the Wandering Merchant keeps a fixed shelf for that room: three
  boons, a weapon (Uncommon or better, Rare+ from floor 8), two potions and a
  half-heal service. Prices rise 10% per floor. Bought items stay marked
  **SOLD**; leaving and coming back shows the same shelf. **Reroll stock**
  replaces everything unsold, for a price that climbs with each reroll.
- **Treasure** — a free Uncommon-or-better boon plus a burst of pickups (one-time).
- **Altar** — a one-time effect: full heal, or a permanent run buff.

Special rooms and the exit door stay **hidden on the minimap and in the world
until you actually enter their room** (fog-of-war).

**Descent.** The caves get wilder the deeper you go. Every 6 floors is a new
biome, ordered by how untouched it is:

| Floors | Biome | Feel |
| --- | --- | --- |
| 1–6 | The Old Workings | a worked mine: timber shoring, lit lanterns, rail tunnels, flagstone paths, supply crates, a campfire by the spawn |
| 7–12 | Forsaken Delvings | the same mine, abandoned: leaning or missing posts, dead lanterns, broken rails, toppled barrels |
| 13–18 | Amethyst Hollows | the last timber gives way to raw cave and crystal veins |
| 19–24 | Frostvein Depths | wild ice-blue caverns |
| 25–30 | Emberdeep | untouched, ember-lit and dark; the hero's own light carries the way |
| 31+ | The Drowned Works | a mine under water: flooded floors, teal light, timber that never dried |

Each biome's `Wild` value (0 to 1, in `Theme.BIOMES`) drives all of it in
`FloorGenerator`: how much human work survives, how dense the stalactites and
crystals grow, and (through `LightingController`) how strong the light around
the hero is.

**Bosses.** Every 5th floor's boss gets a title card and a boss health bar
across the top of the screen. Bosses glow in their own colour and, besides their
normal attacks, use a special every few seconds: melee bosses **slam**, with a
red ring on the ground marking where it will land, and ranged bosses fire a
**volley** fan of bolts. Below half health they **enrage**: faster, with
specials more often and wider volleys.

**Enemy moves.** Most enemies have a special move on top of their basic
attack, always telegraphed by a ground marker or a wind-up:
- **Charge** (Hellhound, Brute, Wendigo, Revenant): dashes down a marked lane.
- **Leap** (Spider, Ghoul): jumps onto a marked ring.
- **Stomp** (Crystalback, Golem, Troll, Abomination): pounds a ring around itself.
- **Fan** (Cultist, Sorcerer, Banshee): fires a spread of three bolts.
- **Blink** (Wraith, Wisp): vanishes and reappears out of reach.
- **Summon** (Necromancer): raises skeletons, at most three at a time.
- **Split** (Slime): bursts into two Slimelets when it dies.

**The casts.** Each depth of six floors has foes of its own (38 in all), and
`Enemies.poolForFloor` says who is met on a floor: the `CAST` table gives every
foe the first and last floor of its stay. Floors 1 to 6 bring one new kind each.
Their moves are in `Server/FoePowers`, drawn by `Client/FoeEffects`:
- **The Old Workings:** Kobold Miners (in threes), Sporeling (spores when it
  dies), Cave Crawler (poison trail), Rockslinger (thrown rocks), Powder Rat
  (bursts beside you), Tunneler (comes up under you).
- **The Forsaken Delvings:** Shieldbearer (hit it from behind, or as it
  strikes), Bone Pikeman (long stab), Grave Drummer (hurries the rest), The
  Wrapped One (drags you in), Mimic (a chest until you come near), Crypt Priest
  (heals the others).
- **The Amethyst Hollows:** Shard Spider, Geode Beetle (rolls and bounces once),
  Prism Watcher (sweeping ray), Hollow Armor (three swings), Gem Leech (roll to
  shake it off), Mirror Wisp (two false copies).
- **The Frostvein Depths:** Frost Wolves (in threes), Rimeghast and Rime Archer
  (their frost slows you), Frozen Knight (a shell of ice), Snow Stalker (hard to
  see), Yeti (throws boulders).
- **The Emberdeep:** Cinderling, Magma Crab, Ember Drake (cone of fire), Ash
  Knight, Lava Serpent, Forge Brute (a wave down a lane).
- From floor 20: Void Stalker and Duskcaller.
- **The Drowned Works** (floor 31 on; all of them swim, so rising water does them no
  harm): Brine Crawler, Drowned Miner, Lure Fish (its light pulls you in: walk away
  from it), Bilge Eel (a charge that jumps from hero to hero), Tide Caller (a wave down
  a lane), Old Diver (goes under and comes up at your feet). The boss of floor 35 is the
  Foreman, who whistles for his crew; of floor 40 the Tide Below, who breathes in and
  then sends the sea.

A foe without a mesh in `Assets/Enemies` gets a plain body. The server's
`FoePowers` puts every foe back on its feet after a move, as a room only opens
once all its foes are dead.

Summoned and split enemies count toward clearing the room.

**Elites.** From floor 3, some enemies (up to 15% at depth) spawn as elites.
They are marked by a coloured nameplate and aura, have 2.2× health and +25%
damage, give triple XP and gold, and have a 40% chance to drop a weapon. Each
carries one affix:
- **Swift:** faster movement and attacks.
- **Regenerating:** heals over time.
- **Volatile:** explodes shortly after dying.
- **Shielded:** takes 45% less damage.
- **Frenzied:** below half health, hits harder and attacks faster.

**Boss signatures.** Each boss alternates its slam or volley with a move of its
own:

| Boss | Signature move |
| --- | --- |
| Slime King | spawns a brood of Slimelets |
| Bone Lord | raises skeletons |
| Spider Queen | leaps, then calls spiders |
| Brute Chieftain | charges (three times in a row when enraged) |
| Lich | fires a ring of bolts (two rings when enraged) |
| Archmage | blinks, then fires a ring of bolts |
| Stone Titan | drops boulders on marked rings |
| Dusk Wyrm | sweeps a fire breath across the room |
| Nightmare | blinks behind you and slams |

**Combat.** Left-click swings your weapon in a forward wedge with a smooth
semicircle slash effect. There is no shield or block: **Shift** rolls through
danger (you can't be hit mid-roll), once every 2 seconds. With no fight on,
heroes move 30% faster. **Q** or **right-mouse** (or the hotbar
slot) fires your class ability, shown on a Roblox-style hotbar with a cooldown
sweep.

**Weapon effects.** Every weapon carries its family's signature effect on
its hits, shown in the Armory, the Codex, the shop and the pickup prompt.
Relics carry a stronger version (×1.5, or one more chain jump).

| Effect | Families | What it does |
|---|---|---|
| Keen Edge | Sword, Spear | +8% crit chance |
| Cleave | Axe, Claymore | every third swing in a row deals +60% and knocks harder |
| Bleed | Dagger, Scythe, Katana, Chakram | 60% of the hit over 3s |
| Burn | Gun, Tome, Inferno, Dragon's Breath | 50% of the hit over 2.5s |
| Chill | Staff, Frostbrand | 40% slower for 2s |
| Hobble | Bow | 30% slower for 1.5s |
| Stagger | Mace, Crossbow, Hand Cannon | 20% chance to stun for 0.8s |
| Chain Lightning | Wand, Storm Caller, Spellblade | arcs to 2 more enemies for 45% |

Bosses can't be stunned and feel half of any slow; an enemy carries at most
three bleeds or burns at once. Daggers are held one in each hand, and Rare and
better weapons glow in their rarity colour (Epic and up also shed sparks).

**Class abilities.** Every hero has an ability of their own, each a
whole-body move with its own effect. Ability damage is the hero's damage plus
60% of the held weapon's, so abilities grow with your gear. Aimed abilities
follow the mouse (or the stick); Meteor and the Leap land on the enemy
nearest your aim.

| Hero | Ability | What it does |
|---|---|---|
| Warrior | Whirlwind | two spins with the weapon out, hitting all around twice |
| Mage | Meteor | a burning orb hurled up; a rune circle marks the spot, the meteor falls for a big blast |
| Ranger | Dash | a low lunge that cuts everything along its path |
| Assassin | Shadowstep | vanish into smoke and reappear behind the nearest enemy, stabbing for a sure crit that bleeds |
| Lamplighter | Waylight | stands a lamp at their feet for 12s: heroes in its light deal 12% more and take 10% less, foes in it are slower and hit 12% weaker |
| Hollow | Let It Out | a lunge and a rake; when their hunger is full it changes them into a monster for 8s instead, and then it is a leaping pounce |
| Frostweaver | Frost Nova | a slam that bursts rings of ice spikes: enemies freeze for 0.7s and slow 60% |
| Berserker | Skullsplitter Leap | leap in and crash down, smashing everything nearby; each enemy hit heals 4% (up to 20%) |
| Gunslinger | Fan the Hammer | six quick shots fanned across 60°, each passing through one enemy |
| Reaper | Soul Harvest | a full sweep that pulls enemies in; each soul reaped flies back and heals 3% (up to 18%) |
| Tempest | Thunderstorm | a storm overhead drops six lightning strikes on nearby enemies, each arcing to another |

**Hero bodies.** Each hero has a modelled body of their own, outfit included,
so players see the hero and not their Roblox avatar. The avatar still does the
moving and colliding; it is only hidden, and the hero body copies its joints
(`HeroBody`). Gear shows on top: the Helm slot as a helmet (steel, leather, a
hood, horns for Bone, wings and a plume for Gilded, a shard crown for Crystal)
and the Chest slot as shoulder guards. Gloves, boots and charms don't show.
Legendary and set pieces shimmer.

Every hero comes as a man or a woman, and their outfit takes any of 13 colours.
Both are free, picked under the hero on the Hub's Hero page, and saved for each
hero (`Shared/HeroLooks`, `profile.HeroLook`). Roblox doesn't tell a game a
player's gender, so the player chooses. A body without a female model yet wears
its male one. The bodies are made in Studio and prepared with two tools:
`tools/bake_hero.lua` fits a generated avatar to the hero skeleton, and
`tools/dye_hero.lua` marks which pixels are cloth, so one texture takes every
colour and skin, hair, leather and metal keep theirs. A third,
`tools/fist_hands.lua`, bends a copy of each hand round a handle, because the
generated hands are flat: `HeroBody` shows the fist when something is in it.

`tools/shape_hood.lua` made the cloth hood worn in the Helm slot: it lays the
crown and back of the original mesh against the skull, so it doesn't stand out
behind the head.

`tools/unstick_hero.lua` mends a flaw in the generated rigs: bits of a coat or a
robe that hang near a hand were tied to the arm's bones, and stretched across the
body when the arms moved. `look` lists them, `mend` gives them back.

`tools/shrink_hero.lua` brings a body's shine and metal maps down to 512 or
256 px (the generator makes them up to 4096) and takes off metal maps that are
black all over. Run its `mend` afterwards: Roblox refuses texture packs that
are sent too fast, and a part without one can show no texture in the game. The
maps from before are listed in `ServerStorage.HeroMapsBackup`; `undo` puts them
back.

**Holding and swinging.** `Client/HeroMoves` has one style for each kind of
weapon: how it is carried in the castle, held ready in a run, and used. Swords
cut from both sides and overhead, daggers strike with each hand in turn, axes and
scythes swing with both hands, spears thrust, bows are drawn and loosed, pistols
kick, and a Mage raises a hand while the book hangs at the belt. On a weapon
with a second grip the free arm is worked out from where that grip is, so the
hand stays on the haft or the string.

**Level-up boons.** Level 2 takes 80 XP and each level after it more
(`GameConfig` XP curve): about level 5 at the first boss, 10 by floor 10 and 16
by floor 20. Extra projectiles from boons deal half damage
(`GameConfig.ExtraShotDamage`). Every 2nd level offers three boons (more with the Midas set
or Avarice), and every 4th offer guarantees one Rare or better. **Every boon
is unique**: once taken it leaves the pool. Boons come in **9 sets of four**,
one Common, one Uncommon, one Rare and one Epic each:

| Set | Colour | Boons (C / U / R / E) | Completion bonus |
|---|---|---|---|
| Warlord | Might | Sharpened, Brutality, Warcry, Overpower | +10% damage, +5% attack speed |
| Bastion | Guard | Vitality, Iron Skin, Juggernaut, Warding | +2 armor, +8% max health |
| Quicksilver | Swift | Swift Feet, Adrenaline, Momentum, Phantom | +5% dodge, +6% move speed |
| Deadeye | Precision | Keen Eye, Heavy Hits, Executioner, Assassin | +5% crit chance, +25% crit damage |
| Sanguine | Blood | Bloodthirst, Feast, Lifeblood, Bloodlust | every kill heals 2% |
| Archon | Arcane | Insight, Quickcast, Archmage, Sorcerer's Pact | −14% ability cooldown |
| Midas | Fortune | Greed, Scholar, Serendipity, Lucky Star | +10% gold from kills, +1 boon choice |
| Barrage | Volley | Piercing Rounds, Multishot, Volley, Detonate | +1 projectile (half damage), +1 pierce |
| Briarheart | Thorns | Spiked Hide, Toughened, Thorns, Iron Maiden | +12% thorns, +2 armor |

Holding all four completes the set and grants its bonus on top. **Legendary**
boons (Glass Cannon, Berserker, Unstoppable, Bulwark, Apex Predator, Avarice)
belong to no set and are one-offs. Offers lean toward sets you've started, and
strongly toward the last missing piece. Once every boon is taken, level-ups
offer repeatable **Gold Cache** and **Second Wind** (heal 50%) instead.
Each card shows the boon's icon, its stats, its piece number and the set's
four icons (held ones lit). Projectile boons are only offered while you hold
a ranged weapon. Pick with a click, a tap, keys **1–3** (R rerolls) or the
gamepad. You start a run with one **reroll** and earn one more per floor (up
to 3). The HUD shows one chip per set (2/4, ✓ when complete); click it, the
☰ button under the map or press **B** for **Your Build**, a collection
sheet of every set with its pieces and bonus, plus your Legendaries.

**Weapon auras and the bag.** Every Epic and Legendary weapon carries an aura
with its own passive (`Shared/Weapons` for the data, `Server/WeaponAuras` for
the rules, `Shared/WeaponAuraFX` for the look). The 120 weapons of
`Shared/Arsenal` (the Lamplighter's ten lanterns and the Hollow's ten claws are
written in `Shared/Lanterns` and `Shared/Claws`) each have an aura of their own at every rarity, worth about 5%
(Common), 8, 12, 17 or 28% (Legendary) of the hero's damage a second, or as much
in defence; what those do is in `Server/AuraKinds`. **V** (D-pad down, or the bag
button) opens the weapon bag during a run to swap between weapons found in it.

**Lairs.** The lobbies for each depth are the lairs of beaten bosses
(`Server/LairDesigns`, built with `LairKit` and `LairRemains`). Each holds a
hoard that pays Echoes once a day, three hidden keepsakes and a plaque with the
hero's record (`LairService`).

**Prestige.** At a rest site, at the dawn, or in a lobby with a saved run, a
hero can give the run up for a permanent rank (`Shared/Prestige`, up to 10 per
hero). The run pays its Echoes and the hero picks a Mark: +2% damage, +2% max
health or +5% Echoes. Ranks ask for floor 10, then 20, then 30 every time, and
each makes that hero's foes about 3% tougher. Daily runs and runs begun with a
Descent Key don't count. The rank shows as a star before the hero's name.

**Boon balance.** Each pick is budgeted in "+10% damage" units: Common about
1, Uncommon 1.5, Rare 2, Epic 3, Legendary 4 or a unique effect, and a set
bonus is worth about an Epic. Hard caps keep builds sane: dodge 35%,
lifesteal 8%, damage reduction 35%, and armor blocks at most 45% of any hit.
Lifesteal, heal on kill and weapon siphons share one pool that refills 1% of
max health a second, and no single hit takes more than 60% of max health.
Going down a floor gives back 30% of max health (`GameConfig.FloorHeal`).
Floors 1 to 6 go easier: smaller fights, softer hits and a longer warning
before each blow (`EarlyFoes`, `EarlyDamage`, `EarlyWindup`).

**Hero stats.** Heroes differ in health, damage, attack speed, move speed and
armor (`Shared/Classes`); the hero screens show them as bars
(`Shared/HeroStats`). The Warrior is the toughest and among the slowest, the
Ranger the fastest on their feet, the Assassin the fastest to strike, the
Berserker the hardest hitter up close and the Mage trades health for reach.

**Icons.** `Client/IconFactory.lua` draws every icon from UI shapes, so nothing
is uploaded: 54 glyphs (blades, shields, drops, runes, coins...) on a badge
in the item's colour, with a frame that grows with rarity (corner gems from
Rare, an inner ring from Epic, a moving shine on Legendary). Boons, sets,
gear, shop items, the Codex, toasts and the run summary all use it.

**Dungeon look.** Menus are made of stone walls, iron frames, riveted buttons and
parchment. `Shared/Theme.lua` holds the colours, fonts and the image ids
(`Theme.Art`), `Client/UIKit.lua` builds windows, buttons, cards and rows from
them. The 12 images are drawn by `node tools/ui_art/draw.js <folder>`; after
redrawing one, upload it again and change its id.

**Settings.** The Hub's Settings button and the cog under the in-run map set
music and effect volume, screen shake and combat text; they're saved to the
profile.

**Weapons.** Weapons have rarities (Common to Legendary) and differ in damage,
speed and family. Enemies sometimes drop one: always Rare+ from bosses,
Uncommon+ from floor 4 and Rare+ from floor 10. It hovers in a beam of its
rarity colour; hold **F** to equip it. Every weapon you find, buy or equip goes
to that hero's **Armory** (click the weapon line on the hero card in the Hub),
where you choose which weapon the hero starts runs with. `Shared/Arsenal` holds
100 of them, 8 or 9 a family, as one table of numbers, colours and aura texts;
their looks are in `Shared/ArsenalLooks`. The Lamplighter's lanterns are written
the same way in `Shared/Lanterns` and `Shared/LanternLooks`, the Hollow's claws in
`Shared/Claws` and `Shared/ClawLooks`. None of them is sold, and the 19 Legendary ones only drop as relics.

**Evolutions.** Hold a weapon of a family and gather **3 boons of its set**
and it evolves on the spot into a named Legendary relic: a melee Sword with
Might becomes **Dawnbreaker**, a Bow with Volley becomes **Starfall**, an AoE
Staff with Arcane becomes **The Last Light**, and so on (14 relics, listed in
`Weapons.EVOLUTIONS`). The build line shows the recipe's progress, and boon
cards of that set are marked.

**Gear.** Heroes wear armor in five slots: Helm, Chest, Gloves, Boots and a
Charm. Pieces drop in runs (bosses always drop one, Rare or better; elites
often; other foes now and then; deeper floors roll rarer) and go to a stash of
up to 60 pieces shared by all heroes. Each hero wears their own loadout, set in
the Hub's **Gear** screen. Every piece has a main stat from its base (Iron
pieces reduce damage, Leather adds health or speed, Cloth adds dodge or crits,
charms add XP, gold, life steal or faster skills), up to three random bonus
stats by rarity, and can be upgraded to +5 with Echoes (+12% per level) or
salvaged for Echoes. **Wear the best** fills every slot with the strongest
piece (`Gear.score`), and **Salvage spares** melts every plain Common and
Uncommon piece nobody wears. There are 34 bases in seven looks (Iron, Leather, Cloth,
Bone, Gilded, Crystal and gem charms). Epic and Legendary pieces may belong to
one of twelve sets with 2- and 4-piece bonuses, and Legendaries can instead be
one of twelve **uniques**: named pieces with fixed stats and a line of lore
(Crown of the Last King, Seven-League Boots, the Lich's Phylactery...). Gear
can also roll Thorns, Skill Damage and Heal on Kill.

Every piece, set and unique you find is logged in the Codex's **Gear** tab.

**The Smith.** A blacksmith works the anvil by the castle forge; press E by
him to open his wares. He sells six pieces a day (one per slot plus a better
one on the end, scaled to your deepest floor) and can **reforge** a piece's
bonus stats for Echoes. Uniques can't be reforged. He also talks when you
walk up: his first line after a run is about that run (a new record, what
killed you, the gear you brought back), then general advice.

**Looks (cosmetics).** The Hub's **Looks** button opens the Wardrobe: slash
colours, auras and trails. They are visual only and never change stats.
Each look is free, bought with Echoes, unlocked by reaching a floor, or (a few
premium ones) owned through a Robux Game Pass. Every price is shown and every
purchase is a specific item; there are no paid random items. Catalog:
`Shared/Cosmetics.lua`; ownership and equipping: `CosmeticService`.

To sell the premium looks, create a Game Pass for each in the Creator
Dashboard (Associated Items > Passes) and paste its ID into
`Shared/Monetization.lua` (`CosmeticPass`, `SupporterPass`). Until then those
items show "Coming soon". Pass purchases only work in a published game.

**Store.** The castle menu's **Store** button opens the Robux store. Every
item is a specific thing at a shown price; nothing is random.

| Item | Kind | Suggested price | What it does |
|---|---|---|---|
| Soul Shards 5 / 15 / 40 | Developer Product | 149 / 399 / 1499 | Soul Tree currency; bosses and geodes still give shards free |
| Echoes 1,000 / 3,000 / 8,000 | Developer Product | 49 / 129 / 299 | Castle currency |
| Phoenix Feather ×1 / ×5 | Developer Product | 25 / 99 | On a killing blow, rise at half health; at most one per run; auto-use can be switched off. Offered for sale on a killing blow only after a first finished run |
| Descent Key ×1 / ×5 | Developer Product | 49 / 199 | Start a run on the floor after a boss you've already reached (6, 11, 16…), with matching levels, boons and gold; not in the Daily Descent |
| Grimoire of Echoes | Game Pass | 399 | Any hero can carry any signature ability (picked in the Store) |
| Exalted Armory | Game Pass | 499 | Seven Exalted weapons in every hero's armory |
| Echo Lantern | Game Pass | 299 | +50% Echoes per run |
| Reaper, Tempest, Gunslinger | Game Pass | (your price) | Unlocks the hero |
| Premium looks | Game Pass | 49–99 | In the Wardrobe; six new ones added |

The Exalted Armory's weapons are Epic-tier, about as strong as an Epic
dungeon drop. They never drop, and they can still evolve into relics.

Setup: create each Developer Product and Game Pass on the Creator Dashboard
(Monetization), then paste its ID into `Shared/Monetization.lua`
(`Products[].ProductId`, `Passes[].PassId`, `ClassGamePass`, `CosmeticPass`).
Anything left at 0 shows "Coming soon".

Purchases are handled in `Server/MonetizationService.lua`. Each receipt is
granted once:
- Its id is stored on the profile, and the profile is saved before Roblox is
  told the purchase is done.
- A player whose data didn't load gets "not processed yet", so Roblox retries
  later instead of the purchase being lost.

**Badges.** `Shared/Badges` lists seven Roblox badges; `Server/BadgeAwards` gives
them, and catches up heroes who earned one before badges existed. An `Id` of 0
means not created yet: what was earned is kept in the save and given later.
Studio only prints what would have been given. `docs/BADGES.md` has the names,
texts and steps.

**What's New.** `Shared/News` lists the updates; add one at the top and set
`Released` to true when it goes out. The notice board near the castle's spawn
(`Server/NewsBoard`) and the castle menu's **News** button open the page
(`Client/NewsUI`). A returning hero is told once about an update they missed.

**Analytics.** `Server/Analytics.lua` logs to the Creator Dashboard (only
from the published game; Studio playtests send nothing):
- Funnels > Onboarding: joined, intro finished, first run, first room cleared,
  floors 2 and 3, first boss floor, first boss killed, first run over, second
  run started. Shows where new players give up.
- Funnels > Run Depth: one step per floor reached, per run.
- Economy > Echoes: every Echo earned or spent, by source (run reward, quest,
  bounty, daily, salvage) and sink (cosmetics, Smith, upgrades, class unlocks).
- Custom > RunEnd (value = floor; class, reason, what killed you) and
  RoomCleared (rooms per run).
Charts fill in about a day after the first events.

**Performance.** `SceneOptimizer` runs on the Hub at server start and on
every dungeon floor as it's built: it turns off touch detection (nothing uses
it), raycasts on parts you can walk through, and shadows on small, see-through
or glowing parts. The client's `PerfController` switches lights and effects
in those scenes on only near the camera (fewer, and at most 18 lights, on low
graphics or phones), turns the Hub's off while you're in the dungeon, and
never re-lights anything the server switched off.

- `tools/thin_mesh.lua` cut the generated props, castle pieces and foes from
  6,000-10,000 triangles each to 300-5,000, so a floor holds about 50,000 to
  180,000 instead of 0.7 to 2.4 million. The full ones are kept in
  `ServerStorage.FullMeshes`. Run new generated props through it too.
- `tools/rocks.lua` makes the cave's stone (Spike 56 triangles, Rock 80).
- `tools/repaint.lua` turns the purple some generated props came with into another
  colour and leaves the rest of the picture alone (the chandeliers and fire bowls use it).
- A floor is built in slices of about 8 ms a frame, and the old one stays under
  the heroes' feet until the new one is whole.
- Effects and shots are only sent to heroes within 450 studs (each run stands on
  its own plot, 4,000 studs from the next). The HUD and quest list are only sent
  when something on them changed.
- Effect parts, projectiles, damage numbers and hit sparks are reused. Foes,
  heroes and loot off screen are posed every fourth step.
- Only your own hero's textures load at the start; the others load while you
  look through them. Castle windows are built the first time they open.

**Phones.** While any menu is open the touch buttons and Roblox's thumbstick
hide. In a run on touch the HUD drops the quest list and the keyboard skill
bar (the touch buttons show the skill, roll and their cooldowns).

**QA.** `tools/qa/receipts.lua` checks Robux purchases with pretend receipts
(failed saves, repeats), `tools/qa/bot_server.lua` plays unprotected runs to
judge the balance, and `tools/qa/soak.lua` plays real runs on the server through every room
type, boss and descent, and reports errors and instance leaks. Run it before
publishing (instructions at the top of the file). `tools/qa/bot_server.lua` and
`bot_client.lua` are a bot that really fights, to see how hard floors are.
`badges.lua` checks who gets which badge, with a pretend Roblox, and the news hint.
`foes.lua` checks who is met on each floor, then fights two of every foe of the
five depths, and `foe_line.lua` stands them all in a row to look at.
`hazards.lua` plays every room hazard and the Pacts of `Server/PactRules`.
`paths.lua` casts every path ability and reports what it did; `saves.lua`
checks looks, shards, paths, saved runs, prestige and lairs (use a fresh
`QAStore` name each time). `elites.lua` checks that one seed gives everyone the
same foes and elites. `bounties.lua` checks how bounties are picked, counted,
paid and saved, and the change of day. `lamplighter.lua` checks the Lamplighter: lamps,
paths, lanterns and shade; `hollow.lua` does the same for the Hollow. `camps.lua` checks sleeping, monster raids,
camp records and raids on camps. `arsenal.lua` checks the 120 weapons of
`Shared/Arsenal`: numbers, models, what each aura is worth and that each hits and
kills; `arsenal_wall.lua` puts them all up on a wall to look at. `ui_tour.lua` with `ui_server.lua` and `ui_audit.lua` opens
every menu and lists text that is cut or buttons that are too small.
Playtests in Studio write to the live DataStores: first set the workspace
attribute `QAStore` to a name of your own to use separate test saves, and clear
it before saving the place.

**Door previews.** Once a room is safe, a sign over each doorway to an
unexplored room says what lies beyond (Foes, Merchant, Treasure, a shrine,
the Way Down or the Boss), and the minimap shows those rooms dimmed, so you
can choose your route.

**Room goals.** From floor 3 about one ordinary fight in four asks for something
other than killing everyone (at most two a floor, never the same one twice; the
sign over the door says which). They come from the run's seed, on dice of their
own, so a Daily Descent has the same ones for everybody:
- **Keep the lamp lit** — a lantern stands in the middle for 40 seconds while foes
  come in waves, some for it and some for you. Hold out, or beat every wave, for a
  purse of gold; what is left crumbles. If the lamp goes out you just finish the fight.
- **Break the nests** — three nests keep sending weak foes, which pay nothing, until
  you smash them. The nests pay what an ordinary room would.
- **Catch the thief** — a harmless thief with a sack of gold runs from you for 25
  seconds, stopping to gloat. Get close to it or bring it down. Either way the room opens.
- **The quiet room** — the foes are asleep. Staying near one, or hitting it, wakes it
  and maybe some around it. The first blow on a sleeper does double damage.

`Server/RoomGoals.lua` runs them (all numbers are in `RoomGoals.TUNE`), `GoalPanel`
shows them, and `ServerEvents.RoomGoalDone` tells other systems how one ended.
Clocks stop while a boon is picked, and every goal has a hard time limit, so a room
can't stay shut. `tools/qa/goals.lua` plays each one, won and lost.

**Room hazards.** From floor 3 about three in ten ordinary fight rooms without a
goal or a shade fight back, each depth in its own way. Hazards hurt foes too, about
three times as hard for their health (elites half of that, bosses not at all), and
such a kill counts as yours:
- **Loose ceiling** (Old Workings) — a shadow in a red rim, then rock falls on it.
- **Powder kegs** (Old Workings, Forsaken Delvings) — any blow lights the fuse; a
  blast lights the kegs near it.
- **Runaway cart** (Forsaken Delvings) — a bell, shaking rails, then it crosses.
- **Singing crystals** (Amethyst Hollows) — struck, one hums and bursts in a ring;
  right beside it, on the green ground, nothing happens. It grows back.
- **Thin ice** (Frostvein Depths) — it cracks under whoever stands on it, big foes too.
- **Lava vents** (Emberdeep) — quiet, glow, jet, in two groups that take turns.
- **Rising water** (Drowned Works) — a bell, then the room fills. Stand on a raft until
  it falls. The Tide Below's own hall floods as well.

One hit costs 10 to 14% of max health whatever you wear, at most once a second.
Nothing stands on a way in from a door or where foes appear. Hazards run only while
the room's fight does, and start over from their quiet part after a boon is picked.
Which room gets one comes from the seed, on dice of its own. All numbers are in
`Shared/Hazards`; `Server/Hazards` runs them and `HazardEffects` draws them.

**Pacts that change how you play.** Besides the ones that only change numbers
(`Shared/Pacts` lists them all), `Server/PactRules` has: Haunted (a nameless shade on
the floor before each boss, for half a friend's purse and no gear), Bloodless Purse
(foes drop no gold, a room cleared unhurt pays it double; bosses pay as usual), The
Unquiet Deep (a hazard in every ordinary fight), Hot Ground (3 seconds in one spot
and it burns, foes on it too) and Blood Grudge (foes that see a friend die are faster
for 4 seconds).

**Combat Shrine.** From floor 2, a shrine room may summon a trial: the room
seals and a wave with two guaranteed elites attacks. Clear it for a
Rare-or-better gear piece, gold and a Rare boon.
Damage reduction from gear is capped at 50%. Data lives in `Shared/Gear.lua`;
the stash, drops and the Smith actions in `GearService`.

**Strangers.** From floor 2, about two floors in five have a room with a traveller in it:
the Mapmaker, the Tallyman, the Leech Doctor and seven more, in an order set by the run's
seed. Each has two offers, and the card says exactly what it costs and what it gives
(nothing is left to chance). Some are a trade, some a favor that wears off after a few
floors, some a promise: fell 35 foes by the end of the next floor, or win three fights
with half your health left. Promises and favors are on the build sheet and are saved with
the run. In a party everyone deals for themselves; the Prisoner's fight, and its prize,
is everyone's. The people and offers are data in `Shared/Strangers`, `StrangerService`
does what they say, `Client/StrangerUI` shows it. Test: `tools/qa/strangers.lua`.

**The Chronicle.** The Codex's page "Runs" keeps the last 20 runs (how deep, with what weapon
and boons, who ended it) and some totals: the deepest floor with each hero, the foe that slew
you most. `ChronicleService` writes them as a run ends and sends the book when asked. Test:
`tools/qa/chronicle.lua`.

**Bosses.** `tools/qa/boss_moves.lua` checks that every boss's own moves do what they
show: shots reach a hero, a brood has a limit, and past floor 40 no boss is weaker
than the Tide Below. `tools/qa/boss_bot.lua` measures how hard they are. Tell
`FireEnemyProjectile` who fires (`by`), or a tall foe's shot passes over everyone.

**The stash.** A full one melts its weakest unworn piece and says so; what was
bought is never the one. Test: `tools/qa/stash.lua`.

**Feats.** 38 hard or odd things to have done once (a boss unhurt, floor 10 in 15 minutes,
all ten strangers met). Each earns a title worn behind the name, and nothing else: no
Echoes, no power. They are a page of the Codex, where a title is put on. The list is data
in `Shared/Feats`; `FeatService` notices the deeds and keeps `profile.Feats`. What an
older profile already shows (floors, wins, trophies) is credited on joining. Test:
`tools/qa/feats.lua`.

**Daily Descent.** Once per UTC day everyone gets the same dungeon: a shared
seed and a featured Pact. Your first attempt of the day is ranked (x2 Echoes,
posted to that day's leaderboard); later attempts are practice.

**Weekly Descent and Boss Rush.** Both are under Contests, beside the Daily, and start
anew every week (`Shared/Contests`, boards in `DailyService`, the run's side in
`RunManager`). The *Weekly Descent* is one dungeon with one strange rule for everyone
(Land of Giants, Borrowed Blades, High Tide and five more), as often as you like; the
first run of the week earns x2 Echoes. The *Boss Rush*, once you have reached floor 10,
is every boss slot in a row. Levels, boons and a weapon are given on the way to each
hall, and the clock only runs while you fight. It pays Echoes and nothing else: no gear,
shards, records or saved run. Test: `tools/qa/contests.lua`.

**Trophies.** A shelf in the castle and in every lair holds likenesses of the bosses a
hero has beaten: carved in stone (150 Echoes, one win), painted (500, three wins), cast
in gold (1500, eight wins). They are only to look at, and anyone in the server can look
at yours. `Shared/Trophies` has the numbers, `Server/TrophyService` the shelf and the
buying, `Client/TrophyShelf` and `TrophyUI` what is seen. Test: `tools/qa/trophies.lua`.

**People of the castle.** Besides the Smith, an Archivist, an Old Delver and a Yard
Master stand in the hall (`Server/CastleFolk`, bodies in `ReplicatedStorage.Assets.People`).
Each has something to say about the last run and the profile (`Shared/CastleTalk`, shown by
`Client/HubBanter`). Test: `tools/qa/folk.lua`.

**Weapon mastery.** Foes felled with each of the 14 kinds of weapon count towards three
ranks (`Shared/Mastery`, 150 / 600 / 2500; a boss counts for ten). Ranks open shines, a
lit edge worn from the Wardrobe on kinds that have the rank. Looks only. Counted in
`Server/MasteryService`, read in the Codex. Test: `tools/qa/mastery.lua`.

Bugs that were mended once stay mended: `tools/qa/mends.lua` sets up each one
(a boon taken under a buff, a chill saved with a run, a closing server, a corpse
in an arrow's way) and checks it. `tools/qa/coop.lua` with CoopCases "dress"
checks that a friend who was far away comes back with their body and weapon on.

**Squads.** From floor 8 about a third of the fight rooms hold foes who fight as one: a
shield wall that keeps between you and its archers, a drummer who stays back behind a
gang. Fell the lead and the rest falter for a moment. The list and the numbers are in
`Server/FoeSquads`; a foe's AI asks it where to stand. Test: `tools/qa/squads.lua`.

**A boss's second half.** At half health the hall itself joins in (`HALLS` in
`Shared/Hazards`): slime, webs, black pools, loose rock, ice, vents, a cart, or kegs and
crystals that can be turned on the boss. It is built with the floor and hidden until
`Hazards:Wake`. Test: `tools/qa/halls.lua`.

**Practice yard.** One hall with three straw dummies, alone: *Run options*, or *Try for
3 minutes* on the page of a hero not owned yet. The panel at the top shows damage a
second; foes come when called, from any depth the hero has reached. Nobody dies there
and nothing there counts: no XP, gold, kills, quests, records or Echoes. Numbers in
`Shared/YardRules`, the hall in `Server/Yard`, the panel in `Client/YardPanel`.
Test: `tools/qa/yard.lua`.

**The end of a run** names what struck the last blow, how to dodge it, and one next step
worth taking (gear in the stash, an upgrade in reach, an open Soul Tree node). The tips
are in `Shared/Lessons`: a new foe, boss or hazard needs one. Test: `tools/qa/lessons.lua`.

**Shades.** A hero who falls on floor 4 or deeper leaves a shade there: a ghost
with their class, armor and skill (`Server/ShadeService`, numbers in
`Shared/Shades.lua`). On a later run it waits in one fight room of that floor, or
up to two floors deeper, with half the usual foes. Beating it pays back half the
gold that was carried (within limits) and a piece of gear, and it is gone. When
no shade of your own waits, a friend's may turn up within two floors of where they
fell; each fall of a friend can be beaten once. One shade a run, none in the Daily
Descent, and a shade's room never has a goal as well. The drawn body is made on
each client (`Client/ShadeBody`). Test: `tools/qa/shades.lua`.

**Camps and raids.** Every floor starts at a campfire (E, or Use on a phone).
- *Sleep* from floor 2, once a floor for each hero: ten seconds that mend up to 40%
  of max health. Monsters may come: 25%, rising to 50% by floor 20, and 10% more for
  each further sleeper. Then the gates shut on an ordinary fight in two waves, which is
  over after two minutes at the latest. Win it for gold, and finish the sleep in peace.
- *Raid a camp* from floor 4, once a floor for each group, on the leader's word: hold on
  at the fire for 8 seconds to take its ember, and get back to where you came in.
  A saved camp is guarded by its owner's shade and some foes; the owner loses nothing,
  hears of it when next online, and gets a few Echoes if the shade held. A live camp
  belongs to another run in the server: its ember is worth a tenth of the gold its heroes
  carry, within a cap.
Nobody dies on a raid, and it costs no feather. Heroes can hit each other only in a live
raid, by rules of their own (`Camps.hitShare`): 9 to 12 seconds of steady hits fell anyone,
and gear changes a hit by 7% at most. "Camp raids" in Settings turns off live raids, and
keeping your camp for others. Rules and numbers are in `Shared/Camps.lua`; `CampService`
runs the panel, sleep and records, `CampRaids` the raids, `CampUI` shows them.
With too few heroes' camps near, outlaws' camps (`Camps.outlaw`, no owner) fill
the list, marked as such.
None of it is in the Daily Descent except sleeping. Test: `tools/qa/camps.lua`.

**The Dark Stair.** From floor 3 on (never two floors in a row, never on the way to a
boss or a rest floor) two in five of the floors that can have it hold a second way down.
The lit stair is the next floor as it always was. The dark one, a black archway beside
it (walk up, E or Use), leads to the same floor with little light, foes with 25% more
health and 15% more damage and twice the elites, but also luckier gear, 25% more gold
from foes and one more treasure room. In a party everyone votes by going to a stair: the
dark needs more than half, a tie goes to the lit one, and time is up after 20 seconds.
Foes' eyes shine wherever it is dim, on low graphics too. The Pact *Snuffed* dims every
floor half as much and makes the hero's light small. A run saved on a dark floor comes
back to it. Rules and numbers are in `Shared/Stairs.lua`, the archway in
`Server/DarkStair`, the vote in `RunManager`; the panel and the eyes are
`Client/StairPanel` and `Client/DarkEyes`. Test: `tools/qa/stairs.lua` (and `soak.lua`
with SoakDark).

**Bounties.** Three small goals a day (40, 50 and 60 Echoes) and one a week
(450), under Bounties in the menu. Everyone gets the same ones, picked from the
UTC day and week (`Shared/Bounties.lua`); the numbers follow your best floor when
they are dealt and then stay. They pay by themselves when finished, like quests.
A missed day costs nothing, and none of them needs a hero you have to unlock.
A new one is an entry in one of the lists in `Shared/Bounties.lua`, of a type
`BountyService` counts. Changing the length of a list changes which goals the
coming days have.

**Codex.** The Hub's Codex fills in as you play: every foe (field notes, kill
tally, mastery stars at 25/100/500 kills), every weapon and relic (with each
relic's recipe), and every boon.

**Controls.** Keyboard and mouse, gamepad (R2 attack, X roll, B or L2
skill, Y use) and touch (on-screen Strike, Roll, Skill and Use buttons,
with a light aim assist) all run on the Input Action System; on-screen hints follow the
device you last used. A new hero gets a short training coach on their first
descent.

**Progression.** Gold is spent within a run (mostly at shops). Dying converts
your run into **Echoes**, a permanent currency spent in the Hub's **Forge** on
six upgrade tracks. Persistent **questlines** unlock additional heroes.

**The Soul Tree.** A huge dead tree hung with soul crystals stands on a broken
dais in the castle's west aisle (press E). Tree and dais are meshes in
`ReplicatedStorage.Assets.Hub` (`SoulTree`, `SoulDais`). It spends **Soul Shards**, the rarest thing in the game. They
come from only two places:

- **Bosses:** +2 shards the *first* time you defeat each boss. It can't be
  farmed.
- **Soul Geodes:** a glowing crystal sometimes grows on a dungeon floor. The
  chance is 0 above floor 5, about 3% there and at most 7% deep down;
  the Geode Sense passive raises it. Hold F to mine one: +1 shard, or +2 from
  floor 25 (each hero in a party gets it). Shards are banked at once, even if the run then ends in death.

Shards buy three kinds of nodes. All of them are permanent and shared by
every hero.

- **Body:** Vigor (health), Bulwark (armor), Might (damage), Precision
  (crit chance), Ferocity (crit damage, needs Precision 2), Haste,
  Fleetfoot and Wellspring.
- **Passives:** these unlock after you've spent 6 or 15 shards in the tree.
  - Soul Siphon: kills heal.
  - Tumbler: faster roll.
  - Mana Tide: faster mana regen.
  - Last Stand: once per floor, a killing blow leaves you at 1 HP with 2s of
    invulnerability.
  - Geode Sense: geodes grow more often.
- **Ability ranks:** these belong to each hero.
  - I Empowered: +25% ability damage.
  - II Attuned: cooldown and mana cost −20%.
  - III Awakened: changes the ability itself.

  | Ability | Awakened |
  |---|---|
  | Whirlwind | a third spin and a wider vortex |
  | Meteor | two extra meteorites |
  | Dash | stuns for 1s |
  | Shadowstep | a second step and stab |
  | Frost Nova | a second nova |
  | Leap | a wider crash that stuns |
  | Thousand Cuts | every thrust bleeds |
  | Fan the Hammer | 12 shots |
  | Soul Harvest | double healing, plus mana |
  | Thunderstorm | 10 strikes |
  | Waylight | a third lamp, and each burns for 18s |

**Paths.** The tree's second page holds each hero's specialisations: three
each, four for the Warrior, the Mage and the Assassin. A path is walked in three steps for 2, 4 and 6 shards:
its **calling** (always on), its **skill** (key R) and its **mastery** (key T).
A hero can open several paths and change between them for free in the castle;
one is walked at a time.

| Hero | Path | Calling | R | T |
|---|---|---|---|---|
| Warrior | **Paladin** | Healing and wards are 25% stronger, and you slowly mend wounds in a run. | Holy Light | Consecration |
| Warrior | **Knight** | +8 armor and 6% less damage taken. | Shield Charge | Bulwark Banner |
| Warrior | **Warlord** | +10% damage and +6% attack speed. | War Cry | Rain of Swords |
| Warrior | **Duelist** | +5% critical chance, +4% dodge chance and +6% attack speed. | Riposte | Perfect Lunge |
| Mage | **Arcanist** | +30 mana, and mana returns 25% faster. | Arcane Barrage | Singularity |
| Mage | **Necromancer** | Each foe you kill has a 12% chance to rise as a skeleton that fights for you. | Raise Dead | Bone Colossus |
| Mage | **Warlock** | 10% chance to burn foes on hit, and burning foes take 12% more damage. | Hex of Ruin | Hellgate |
| Mage | **Lifeweaver** | Healing is 30% stronger, and you slowly mend wounds in a run. | Mending Wave | Sanctuary |
| Ranger | **Beastmaster** | Your allies hit 25% harder, and you move 5% faster. | Call of the Wild | The Wild Hunt |
| Ranger | **Sharpshooter** | +6% critical chance and +20% critical damage. | Heartpiercer | Arrow Storm |
| Ranger | **Trapper** | 12% chance to make foes bleed on hit. | Snare Trap | Minefield |
| Assassin | **Shadowdancer** | +6% dodge chance, and your roll returns 10% sooner. | Smoke Veil | Shadow Clones |
| Assassin | **Venomblade** | 15% chance to poison foes on hit. | Poison Flask | Toxic Bloom |
| Assassin | **Nightblade** | +20% damage to foes below 35% health. | Death Mark | Execution |
| Assassin | **Bladedancer** | +6% attack speed and +5% move speed. | Blade Dance | Phantom Blades |
| Lamplighter | **Beacon** | Healing and wards are 20% stronger, and wounded heroes slowly mend in your lamps' light, up to 10% health a floor. | Lampguard | Great Beacon |
| Lamplighter | **Wildfire** | 8% chance to burn foes on hit, and foes in your lamps' light burn. | Oil and Spark | Every Flame at Once |
| Lamplighter | **Snuffer** | +15% damage while you stand outside all lamplight. | Snuff Out | Lights Out |
| Hollow | **Beast** | Each kill while you are changed keeps it out 1s longer, up to 6s more. | Maul | Off the Chain |
| Hollow | **Warden** | 12% less damage taken while changed, and a third of your hunger is left when you change back. | Leash | Black Ground |
| Hollow | **Swarm** | Two small shadows tear loose when you change, and 12% of your kills free another. They fight for 8s. | Scatter | Many Mouths |
| Frostweaver | **Cryomancer** | +10% ability damage and a 10% chance to chill foes on hit. | Ice Lance | Blizzard |
| Frostweaver | **Glacier Warden** | +10% health and +5 armor. | Ice Armor | Avalanche |
| Frostweaver | **Wintercaller** | Your allies hit 25% harder. | Frost Wisps | Heart of Winter |
| Berserker | **Ravager** | +3% lifesteal and a 10% chance to make foes bleed on hit. | Blood Rage | Carnage |
| Berserker | **Jarl** | +8% health, and your allies hit 15% harder. | Horn of the North | Hall of Ancestors |
| Berserker | **Earthshaker** | +12% ability damage. | Fissure | Worldbreaker |
| Gunslinger | **Outlaw** | +8% attack speed and +3% critical chance. | Dead Man's Hand | High Noon |
| Gunslinger | **Engineer** | Your turrets hit 25% harder. | Sentry Turret | Tesla Tower |
| Gunslinger | **Demolitionist** | 8% chance for foes you kill to explode. | Dynamite | Carpet Bomb |
| Reaper | **Soulbinder** | Your allies hit 20% harder, and healing is 10% stronger. | Soul Drain | Spectral Legion |
| Reaper | **Executioner** | +25% damage to foes below 35% health. | Grim Cleave | Doom |
| Reaper | **Phantom** | +6% dodge chance and +4% move speed. | Wraith Form | Nightfall |
| Tempest | **Stormcaller** | 10% chance for hits to arc to nearby foes. | Ball Lightning | Eye of the Storm |
| Tempest | **Windwalker** | +7% move speed, and your roll returns 10% sooner. | Gale Burst | Cyclone |
| Tempest | **Thunderlord** | +8% health and +8% ability damage. | Static Field | Thunderfall |

Allies raised by a path fight on their own, step back beside their hero when
they are stuck, and never block anyone. Wards soak damage before health does.
Code: `Shared/Paths` (the paths), `Shared/PathAbilities` (what R and T do),
`Server/PathService` (allies, buffs, healing, wards), `Client/PathEffects`.
Players who had bought the two borrowed abilities from before paths get those
shards back.

A Soul Rewind (see the store) returns every shard, paths included. Code: `Shared/SoulTree.lua`
(definitions and costs), `Server/SoulService.lua` (shards, geodes, applying
ranks at run start) and `Client/SoulTreeUI.lua`.

**Heroes.** Four heroes are free from the start: Warrior (sword or
spear), Mage (tome), Ranger (bow) and Berserker (axe). The Duelist, once a hero
of their own, is now a Warrior path; `Server/RetiredHeroes` moves an old
profile's Duelist weapons, points and prestige to the Warrior. A new player
picks one on a full-screen hero select right after the intro; after that, the
Hub's hero list switches heroes at any time, and the choice is saved. In the
castle the hero carries the selected class's weapon. Assassin and Frostweaver
unlock with Echoes or questlines, the Lamplighter with 1000 Echoes, the Hollow with 1500; Gunslinger, Reaper and Tempest are Game Pass
heroes (fill in their pass IDs in `Shared/Monetization.lua`).

**The Lamplighter** fights over ground. Their lantern hangs from its handle on a
chain and swings in a wide arc (`Client/LanternSwing`); foes it hits are *Lit* and
take 10% more damage from everyone for 3s. Waylight stands a lamp: two at most,
14 studs of light, 12 seconds. The light belongs to the run, so friends are
stronger in it too. Lamps on one spot don't add up, a boss feels half of what other foes do,
and all go out on a new floor, at the end of the run or when their owner dies.
Beacon keeps friends safe, with wards more than with healing; Wildfire burns
whoever stands in the light; Snuffer puts lamps out for a heavy hit and is
stronger in the dark. Code: `Server/Lamps` (one loop for all of them, numbers in
`Lamps.TUNE`) and `Client/LampEffects` (the post, the ring on the ground, the light).

---

## Architecture

The game is **server-authoritative**: the client sends intent (attack,
interact, cast) and renders; the server owns all combat math, enemy state, room
state, and progression. Each run has its own isolated set of floors, offset far
apart in the world and tagged by run, so runs never collide.

**Parties.** Up to four heroes in one server can share a run
(`Server/PartyService.lua` keeps the party, `RunManager`'s "shared runs" section
the group). Each hero keeps their own `runState` (class, boons, gold, level);
the group shares the floor, rooms, foes and loose gold. Foes gain 65% health per
extra hero, XP and gold are paid to everyone in full, a fight pulls the whole
party into the room, and a fallen hero has 45 seconds for a friend to raise them.
The Daily Descent stays solo.

`Main.server.lua` builds a single `services` table, requires every server module
into it, then calls `:Init(services)` on each in dependency order. Modules reach
each other lazily through that table at call time, so there are **no circular
`require`s**. Cross-cutting events ride a dependency-free `ServerEvents` signal
bus, and every client⇄server message is mapped through `Net`.

### Project layout

**The Hollow** has two sets of moves. Hits and kills fill their hunger (a bar under
health); when it is full, Let It Out changes them for 8 seconds: a fifth larger,
35% more damage, 20% less taken, faster, and claws half as long again. Beast stays
changed longer, Warden is safer and never quite empty, Swarm sheds shadows that
fight. They wield claws, one on each hand. Code: `Server/Hunger` (numbers in
`Hunger.TUNE`) and `Client/BeastForm` (what they turn into, laid over their own body).

```
src/
  ReplicatedStorage/Shared/      -- shared data + helpers (ModuleScripts)
    GameConfig, RNG, Signal, Net, Util,
    Weapons, Arsenal, ArsenalLooks, Lanterns, LanternLooks,
    Claws, ClawLooks,
    Classes, Abilities, Enemies,
    Upgrades, Quests, Bounties, Shades, Stairs, Hazards, MetaShop,
    SoulTree, Paths, PathAbilities, HeroLooks

  ServerScriptService/Server/    -- authoritative game logic
    Main (Script)                -- boot + service wiring
    ServerEvents                 -- signal bus
    DataService                  -- profiles / DataStore (graceful offline fallback)
    PlayerManager, RunManager    -- player lifecycle + run state
    FloorGenerator, RoomController, SpecialRooms
                                 -- multi-room floors, sealing, shops/treasure/altars
    StrangerService              -- travellers with offers; promises and favors
    ChronicleService             -- the last runs, for the Codex
    FeatService                  -- feats done once, and the titles they earn
    ShadeService                 -- fallen heroes who wait where they fell
    RoomGoals                    -- fight rooms with a goal: lamp, nests, thief, quiet
    DarkStair                    -- the second way down, and a dark floor's lamps
    Hazards                      -- fight rooms that fight back
    PactRules                    -- the Pacts that change how a run is played
    DungeonGenerator             -- legacy single-arena builder (superseded)
    EnemyService, CombatService, ProjectileService, DropService
    EnemyMoves, FoePowers        -- foes' and bosses' special moves; the casts' own tricks
    AbilityService, UpgradeService, QuestService, BountyService, MetaService
    SoulService, PathService     -- the Soul Tree, and what paths add to a fight
    Lamps                        -- the Lamplighter's lamps and who stands in their light
    Hunger                       -- the Hollow's hunger, and what it lets out
    WeaponAuras, AuraKinds       -- what a weapon's aura does
    Hub, LightingController

  StarterPlayer/StarterPlayerScripts/Client/
    ClientMain (LocalScript)     -- boot + remote routing
    UIKit                        -- the shared windows, cards, buttons and scaling
    UIController                 -- owns the screens below and their public methods
    HubUI, CastleUI, GearUI,     -- one module per group of screens
      CollectionUI, HudUI, RunUI, PrestigeUI, PartyUI, RestUI, WeaponBagUI,
      BountyUI
    InputController              -- attack / roll / interact / ability input
    HeroBody                     -- each hero's modelled body, helm, shoulders
    EquipmentController          -- held weapon (by family), plays the moves
    HeroMoves                    -- the moves: stances, attacks, ability poses
                                 -- (swing / guard), slash VFX, carried light
    EnemyAnimator                -- procedural enemy gaits, attack windups,
                                 -- flinch, emerge and death animations
    BossBar                      -- boss health bar, title + "Vanquished" cards
    ShadeBody                    -- draws a shade as the hero it was
    GoalPanel                    -- what a room's goal asks for, its clock and count
    StrangerUI                   -- a stranger's two offers
    StairPanel, DarkEyes         -- the vote on two stairs; foes' eyes on dim floors
    CombatFeedback, Effects      -- damage numbers, hit flashes, world VFX
    PathEffects, FoeEffects      -- what the heroes' paths and the casts' foes do
    HazardEffects                -- the warnings and blows of room hazards
    LampEffects, LanternSwing    -- a standing lamp; a lantern on its chain
```

`default.project.json` maps these folders to the matching Studio services for
Rojo.

---

## Installing

### Option A — Rojo (recommended)

1. Install [Rojo](https://rojo.space) (CLI + Studio plugin).
2. From the repo root:
   ```bash
   rojo serve
   ```
3. In Studio, connect via the Rojo plugin. The `src/` tree syncs into
   `ReplicatedStorage/Shared`, `ServerScriptService/Server`, and
   `StarterPlayer/StarterPlayerScripts/Client`.
4. Press **Play**.

### Option B — manual / Command-Bar install

The `studio-patches/` folder contains self-contained installer scripts (the
originals used during development). Each one creates or replaces the relevant
Script / ModuleScript when pasted into the Studio **Command Bar** and run with
**Ctrl+Enter**. They are kept for reference and for installing without Rojo; the
authoritative source of truth is always `src/`.

If you build the folders by hand instead, create:
- `ReplicatedStorage/Shared`
- `ServerScriptService/Server`
- `StarterPlayer/StarterPlayerScripts/Client`

and place each module from the matching `src/` directory inside (Scripts vs.
ModuleScripts vs. LocalScripts as named: `Main.server.lua` → a `Script`,
`ClientMain.client.lua` → a `LocalScript`, everything else → `ModuleScript`).

---

## Saving progress (DataStores)

Out of the box, runs work but **do not persist** in an unpublished place —
`DataService` detects that DataStores are unavailable and immediately falls back
to a temporary in-memory profile (you'll see a one-line log saying so). To enable
real saving:

1. **Publish** the place (File → Publish to Roblox).
2. Enable **Studio Access to API Services**
   (File → Game/Experience Settings → Security).

With API access on, profiles load and save normally and joins are instant.

---

## Conventions & notes

- Modern Luau throughout (`task.*`, typed modules where useful).
- Level geometry and UI are generated from code. Minimap icons are Unicode
  glyphs (`$` shop, `▣` treasure, `♦` altar, `↓` exit) rather than image assets.
  Some glyphs (`✦ ✕ ⛁ ↧ ➤ ⬢`) render as empty boxes in Roblox's fonts; avoid
  them.
- **Generated meshes live only in the place file, not in this repo.** Enemy,
  boss, weapon and pickup models were made with Studio's AI mesh generation and
  sit under `ReplicatedStorage/Assets`:
  - `Enemies/<EnemyId>`: a Model facing -Z
  - `Gear/<Family>`: Sword, Shield, Axe, Dagger, Mace, Spear, Scythe, Staff,
    Wand, Bow, Crossbow, Gun, Tome; stood upright with the grip at the bottom,
    except Crossbow and Gun, whose barrel points along -Z
  - `Heroes/<ClassId>`: a rigged body baked by `tools/bake_hero.lua`
  - `Armor/<Look>_Helm` and `Armor/<Look>_Shoulder`
  - `Pickups/Coin` and `Pickups/Heart`
  - `Hub/<Prop>`: OakTree, LampPost, MarketStall, Fountain, Bench,
    Chandelier, KnightStatue, Throne, Gargoyle, Candelabra, Crystals,
    Bookshelf, Forge, Brazier, BanquetTable, ArmorStand, used to dress the Hub
- **Also only in the place file:**
  - the Hub's material variants in `MaterialService` (`HubAshlar`,
    `HubMarbleFloor`, `HubRoofSlate`, `HubCobble`)
  - the dusk `Sky`
  - the terrain plateau and mountains around the Hub. `Hub.buildTerrain`
    regenerates it when the Terrain's `HubTerrain` attribute is missing or
    older than its version.
- **The Hub** (`Hub.lua`) is a gothic cathedral-citadel built from parts at
  server start: a cliff-top courtyard, a west front with twin spires and a
  rose window, a nave with pointed arcades, stained glass and a ribbed vault,
  the Rift (the way into the dungeon) in the middle of the nave, and the throne
  in the apse. The helpers at the top (`arch`, `spandrels`, `lancet`, `rose`,
  `pyramid`, `gable`, `lightShaft`) build the gothic pieces. It is about 7,500
  parts.
- **Intro:** `IntroCinematic` flies the camera through the Hub on a hero's
  first visit (and from the Hub's Intro button) with Roblox text-to-speech
  narration. Its shots point at Hub landmarks, so move them if the Hub moves.
- **Audio:** `AudioController` plays licensed library sound effects and
  per-biome and boss music by asset ID through the Audio API.

  Every consumer falls back to primitive Parts when an asset is missing, so a
  fresh Rojo sync still plays. Keep the `.rbxl` saved alongside the code.
- Animation is procedural, with no uploaded Animation assets.
  - `EquipmentController` builds every player's gear on each client.
  - It layers keyframed poses onto the arm, torso and head joints'
    `.Transform` every `PreSimulation` step, over the default walk. It handles
    both `Motor6D` and the `AnimationConstraint` joints current R15 avatars use.
  - The poses are:
    - an armed stance (blade up, off hand raised; twin daggers mirrored)
    - a three-hit melee combo (forehand, backhand, overhead chop), each with a
      matching slash arc
    - a cast motion for ranged weapons
    - a whole-body move for each class ability (`ABILITY_ANIMS`), which can
      also spin, lower or carry the hips (the Leap's arc)
  - Swing length follows the `AttackInterval` the server publishes on the
    character, and the client paces attack requests by it.
  - Other players' swings play from the server's `Swing` effect.
  - Pose angles are `{pitch, yaw, twist}` on each joint. Enemies hang their visual mesh off the hitbox on a `VisualJoint` Motor6D,
  and `EnemyAnimator` drives it from the gait type, the `AttackSeq` / `HitSeq`
  counters and the `Dead` attribute that `EnemyService` sets.
- The held weapon follows the run weapon's family (`Weapons.familyOf`, exposed
  as the character's `WeaponFamily` attribute); `WeaponGlow` carries its
  rarity for the glow.
- **Syncing without Rojo.** Studio's `execute_luau` cannot reach localhost
  over HTTP, so the scripts were synced by packing `src/` into an `.rbxmx` of
  ModuleScripts (named by path) in Studio's `content/` folder, loading it with
  `game:GetObjects("rbxasset://…")` in Edit mode, and copying each `Source`
  onto the matching script. Rojo remains the normal route.
- Balance values (drop rates, weapon effect strengths, enemy counts per room, shop
  prices, altar odds) are first-pass and meant to be tuned from playtesting.

---

## Roadmap

- Pets and quest-giver NPCs (scaffolding deferred; special rooms are the natural
  home).
- More attack patterns.
- Balance passes from playtest feedback.

---

## License

All rights reserved. See [LICENSE](LICENSE). This is proprietary source — no
permission is granted to use, copy, modify, or distribute it without the
copyright holder's written consent.
