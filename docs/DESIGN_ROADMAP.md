# Duskfall — Design Roadmap

Where Duskfall is going, and which games each idea comes from. Duskfall is an
action roguelike: short runs through a descending cave, build-defining boons,
and permanent progress between runs. The genre's best games show what makes
that loop compelling.

| Game | What it does best | What Duskfall takes from it |
| --- | --- | --- |
| **Hades** | Boons from distinct gods, duo boons, a reward shown on every door, the Mirror, Heat, a hub with characters who react to your runs | Build tags and set bonuses (done), per-door reward previews, Heat-style pacts, a narrated hub |
| **Dead Cells** | Tight melee feel, dodge roll with i-frames, cursed chests, scrolls, blueprints that grow the item pool, Boss Cells | Dodge roll, hitstop, cursed chests, unlocking new weapons into the drop pool |
| **Risk of Rain 2** | Stacking items with procs, Shrines of Chance, lunar (risk and reward) items, difficulty that climbs | Shrines (chance, blood, combat), risk-and-reward items |
| **The Binding of Isaac** | Devil and angel deals, secret rooms, item synergies | A Blood Pact altar: trade max health for power |
| **Slay the Spire** | A visible branching map, elites as an opt-in risk, events with choices | Elites (done), choice events in special rooms |
| **Enter the Gungeon / Vampire Survivors** | Weapon synergies and evolutions | Weapon evolutions: max a weapon family's set to evolve it |
| **Diablo / Path of Exile** | Loot beams by rarity, satisfying drops | Rarity beams (done), damage numbers (done) |
| **Hollow Knight / Hyper Light Drifter** | Hitstop, screen shake, readable telegraphs, atmosphere | Hitstop, telegraphs (done), ambient audio |
| **Spelunky** | Daily challenge with one attempt and a leaderboard | A daily seeded run with a global leaderboard |

## Pillars

1. **Feel first.** Every hit lands with sound, hitstop, a flash and a number.
   Dodging is a skill.
2. **Every run is a different build.** Tags and sets, weapon families,
   risk-and-reward choices.
3. **Read, then react.** Every enemy and boss move is telegraphed. Deaths feel
   fair.
4. **Descending into the unknown.** The atmosphere deepens floor by floor:
   light, sound, wildness.
5. **Always a reason for one more run.** Echoes, unlocks, pacts, dailies,
   quests.

## Phases

### Phase 1 — Feel (in progress)
- [x] Hero grip, armed stance, three-hit combo, block pose
- [x] Enemy special moves, elites, boss signature moves
- [x] **Audio:** sword swings, hits, crits, block clangs, pickups, level-up,
      enemy deaths, boss stingers; music per biome and for bosses (Audio API)
- [x] **Dodge roll** (Shift / gamepad X) with brief i-frames (Dead Cells,
      Hades), with a cooldown pip on the HUD
- [x] **Hitstop:** a 40–70 ms freeze on heavy hits and crits, plus a small
      camera kick

### Phase 2 — Run variety
- [x] **Shrine of Chance** (Risk of Rain 2): pay gold; it may grant a boon or
      weapon, at worse odds each try
- [x] **Blood Pact** (Isaac's devil deal): lose 15% max health for a
      Rare-or-better boon of your choice
- [x] **Cursed Chest** (Dead Cells): an Epic boon and gold, but you take
      triple damage until you have slain ten foes
- [x] **Combat Shrine** (Risk of Rain 2): summon a wave with two elites for
      a guaranteed Rare+ gear piece, gold and a Rare boon
- [x] Door previews (Hades): signs over doorways naming the room beyond,
      and those rooms shown dimmed on the minimap

### Phase 3 — Replay
- [x] **Pacts of the Deep** (Hades' Heat): once you reach floor 10, bind
      pacts before a run (Hardened, Sharpened, Restless, Lean, Teeming,
      Wrath). Each point of Heat adds 20% Echoes.
- [x] **Daily Descent** (Spelunky): one seed and one featured Pact per UTC
      day for everyone. The first attempt is ranked (x2 Echoes, daily
      leaderboard by depth); later attempts are practice. Still to do: rank
      ties by time, and a reward for the daily top 10
- [x] **Weapon evolutions:** a family weapon plus three of its set's boons
      evolves into one of 14 named Legendary relics (Dawnbreaker, Starfall,
      The Last Light...)
- [x] **Codex:** a bestiary (with field notes, kill tallies and mastery
      stars), an arsenal with relic recipes, and a boon book

- [x] **Gear:** five armor/charm slots with random stats, rarities, sets,
      upgrades and salvage; armor drawn on the hero
- [x] **Smith and more gear:** Smith NPC with daily wares and reforging; 34
      bases, 12 sets, 12 uniques, Bone/Gilded/Crystal armor shapes; all of
      it logged in the Codex's Gear tab

### Phase 4 — Story and onboarding
- [x] **Narrated intro** using Roblox text-to-speech, which auto-translates
      for each player: the fall of the old mine, the Dusk below, why heroes
      descend
- [x] **The Last Lit Hall:** the Hub rebuilt as a gothic cathedral-citadel on
      a cliff (towers, rose window, stained glass, vaulted nave, the Rift,
      apse throne room, courtyard, mountains, dusk sky)
- [x] First-run training coach: move, attack, block, dodge, skill, clear a
      room, descend, plus a one-time boon explainer; text follows the device
- [x] Hub characters with lines that react to your deaths and records
      (Hades): the Smith comments on your last run. Next: more characters

### Phase 5 — Launch
- [ ] Publish and enable DataStores; test saving and migration
- [x] Mobile and gamepad controls (Input Action System): touch buttons with
      cooldowns, auto-aim for touch and gamepad, device-aware key hints.
      Place settings: StarterGui.ScreenOrientation = LandscapeSensor; consider
      setting Workspace.PlayerScriptsUseInputActionSystem to Enabled in Studio
- [x] Fair monetization, cosmetics only: the Wardrobe sells slash colours,
      auras and trails for Echoes, depth milestones or Robux Game Passes
      (5 premium passes + a Supporter pass; IDs still to be created and
      pasted into Shared/Monetization.lua). No paid random items
- [ ] Next monetization ideas: weapon skins, a Supporter extra loadout slot
- [ ] Store page: icon and thumbnails. A first narrated trailer cut exists
      (media/duskfall_trailer.mp4, not in git)
- [x] Enemy HP curve: no longer compounds 18% a floor; it matches the old
      curve to floor 10, then grows gently (10x at 20, 18x at 30). Still to
      do: playtest deep floors to confirm
- [x] Performance pass: Hub touch/raycast/shadow strip on start; client
      light and effect culling by distance, capped on low settings, off in
      the dungeon. Still to do: profile on a real phone after publishing
- [x] Analytics: onboarding funnel, run-depth funnel, Echo economy, run-end
      and death-cause events (Server/Analytics.lua)
