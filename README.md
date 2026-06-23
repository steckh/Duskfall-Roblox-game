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

**Combat.** Left-click swings your sword in a forward wedge with a smooth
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
    EquipmentController          -- sword + shield + semicircle slash VFX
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
- All geometry and UI are generated from primitive `Part`s and code. Minimap
  icons are Unicode glyphs (`$` shop, `▣` treasure, `♦` altar, `↧` exit) rather
  than image assets, since uploaded assets are tied to a specific account.
- The character intentionally does **not** play joint-driven swing/block arm
  animations — on R15 the shoulder `C0` is owned by the animator and read-only
  from scripts, so the attack feel is carried by the slash VFX and the welded
  shield prop instead. To add real arm motion, upload an Animation asset and play
  it on the Humanoid's `Animator`; the hook point is `EquipmentController`.
- Balance values (drop rates, block arc width, enemy counts per room, shop
  prices, altar odds) are first-pass and meant to be tuned from playtesting.

---

## Roadmap

- Pets and quest-giver NPCs (scaffolding deferred; special rooms are the natural
  home).
- Real uploaded animations and image-asset icons.
- More enemy types and attack patterns.
- Balance passes from playtest feedback.

---

## License

All rights reserved. See [LICENSE](LICENSE). This is proprietary source — no
permission is granted to use, copy, modify, or distribute it without the
copyright holder's written consent.
