# Duskfall — a Roblox Cave-Roguelike RPG

Duskfall is a complete, **dark-fantasy cave roguelike** for Roblox, written in
Luau. You descend through procedurally generated, multi-room cave floors, clear
sealed combat rooms, raid shops/treasure/altars, fight a boss every fifth floor,
and cash your run out into permanent meta-progression.

Everything — the caves, the rooms, the enemies, the UI, the sword and shield, the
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
clear every enemy; then the gates lower. You can skip rooms you never enter, so
routing is a real choice. Somewhere on the floor is the **exit room** — clear it
and step through the glowing door to descend. Every **5th floor** is a boss,
waiting in the exit room.

**Special rooms.** Some rooms are non-combat and hold a glowing interactable
(walk up and press **E**):
- **Shop** — spend in-run **gold** on randomized boons.
- **Treasure** — a free boon plus a burst of pickups (one-time).
- **Altar** — a one-time effect: full heal, or a permanent run buff.

Special rooms and the exit door stay **hidden on the minimap and in the world
until you actually enter their room** (fog-of-war).

**Descent.** The caves get wilder the deeper you go. Every 3 floors is a new
biome, ordered by how untouched it is:

| Floors | Biome | Feel |
| --- | --- | --- |
| 1–3 | The Old Workings | a worked mine: timber shoring, lit lanterns, rail tunnels, flagstone paths, supply crates, a campfire by the spawn |
| 4–6 | Forsaken Delvings | the same mine, abandoned: leaning or missing posts, dead lanterns, broken rails, toppled barrels |
| 7–9 | Amethyst Hollows | the last timber gives way to raw cave and crystal veins |
| 10–12 | Frostvein Depths | wild ice-blue caverns |
| 13+ | Emberdeep | untouched, ember-lit and dark; the hero's own light carries the way |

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

**Combat.** Left-click swings your weapon in a forward wedge with a smooth
semicircle slash effect. Hold **right-mouse** to raise your shield and **block**
— but only hits coming from the frontal arc you're facing are negated, so
positioning matters; you also move slower and can't attack while blocking. **Q**
(or the hotbar slot) fires your class ability, shown on a Roblox-style hotbar
with a cooldown sweep.

**Progression.** Gold is spent within a run (mostly at shops). Dying converts
your run into **Echoes**, a permanent currency spent in the Hub's **Forge** on
six upgrade tracks. Persistent **questlines** unlock additional heroes.

---

## Architecture

The game is **server-authoritative**: the client sends intent (attack, block,
interact, cast) and renders; the server owns all combat math, enemy state, room
state, and progression. Each player runs on their own isolated set of floors,
offset far apart in the world and tagged by owner, so solo runs never collide.

`Main.server.lua` builds a single `services` table, requires every server module
into it, then calls `:Init(services)` on each in dependency order. Modules reach
each other lazily through that table at call time, so there are **no circular
`require`s**. Cross-cutting events ride a dependency-free `ServerEvents` signal
bus, and every client⇄server message is mapped through `Net`.

### Project layout

```
src/
  ReplicatedStorage/Shared/      -- shared data + helpers (ModuleScripts)
    GameConfig, RNG, Signal, Net, Util,
    Weapons, Classes, Abilities, Enemies,
    Upgrades, Quests, MetaShop

  ServerScriptService/Server/    -- authoritative game logic
    Main (Script)                -- boot + service wiring
    ServerEvents                 -- signal bus
    DataService                  -- profiles / DataStore (graceful offline fallback)
    PlayerManager, RunManager    -- player lifecycle + run state
    FloorGenerator, RoomController, SpecialRooms
                                 -- multi-room floors, sealing, shops/treasure/altars
    DungeonGenerator             -- legacy single-arena builder (superseded)
    EnemyService, CombatService, ProjectileService, DropService
    AbilityService, UpgradeService, QuestService, MetaService
    Hub, LightingController

  StarterPlayer/StarterPlayerScripts/Client/
    ClientMain (LocalScript)     -- boot + remote routing
    UIController                 -- Hub, HUD, minimap, shop panel, hotbar
    InputController              -- attack / block / interact / ability input
    EquipmentController          -- held weapon (by family) + shield, hero pose
                                 -- (swing / guard), slash VFX, carried light
    EnemyAnimator                -- procedural enemy gaits, attack windups,
                                 -- flinch, emerge and death animations
    BossBar                      -- boss health bar, title + "Vanquished" cards
    CombatFeedback, Effects      -- damage numbers, hit flashes, world VFX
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
  - `Pickups/Coin` and `Pickups/Heart`

  Every consumer falls back to primitive Parts when an asset is missing, so a
  fresh Rojo sync still plays. Keep the `.rbxl` saved alongside the code.
- Animation is procedural, with no uploaded Animation assets. The hero's pose
  layer composes onto the joints' `.Transform` every `PreSimulation` step; it
  handles both `Motor6D` and the `AnimationConstraint` joints current R15 avatars
  use. Enemies hang their visual mesh off the hitbox on a `VisualJoint` Motor6D,
  and `EnemyAnimator` drives it from the gait type, the `AttackSeq` / `HitSeq`
  counters and the `Dead` attribute that `EnemyService` sets.
- The held weapon follows the run weapon's family (`Weapons.familyOf`, exposed
  as the character's `WeaponFamily` attribute). Only one-handed melee families
  carry the shield.
- Balance values (drop rates, block arc width, enemy counts per room, shop
  prices, altar odds) are first-pass and meant to be tuned from playtesting.

---

## Roadmap

- Pets and quest-giver NPCs (scaffolding deferred; special rooms are the natural
  home).
- Image-asset icons.
- Generated meshes for the enemies that are still primitives (Brute, Wraith,
  Golem, Sorcerer, Revenant, Wisp, Necromancer, Troll, Banshee, Wendigo,
  Abomination).
- Weapons found mid-run go to the profile inventory, and the profile's
  `EquippedWeapon` field is never read, so runs always start with the class
  weapon. An equip screen in the Hub would close the loop.
- More attack patterns.
- Balance passes from playtest feedback.

---

## License

All rights reserved. See [LICENSE](LICENSE). This is proprietary source — no
permission is granted to use, copy, modify, or distribute it without the
copyright holder's written consent.
