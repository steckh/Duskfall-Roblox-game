# Duskfall — Launch Plan

Goal: a finished, fair, stable game that can be published and earn from
cosmetics and convenience, with no paid random items.

## Done in code (Claude)

- [x] Save safety: session-locked profiles (UpdateAsync). A second server waits
      for the first to let go; a server that lost the player can't overwrite
      newer progress; every save on shutdown runs in parallel. Robux purchases
      save before Roblox is told they're done.
- [x] A real ending: the descent is 30 floors (5 biomes x 6 floors). Bosses
      on 5/10/15/20/25, drawn from a pair per slot so runs differ; The
      Nightmare waits on floor 30. Beating it wins the run.
- [x] Endless: at the last door the hero may "Descend beyond"; the win is
      counted either way and the dark keeps going, bosses cycling.
- [x] Deep-floor test: floors 1-35 build in ~0.5s each with no errors; the
      floor-30 boss, the dawn choice and both endings were played through;
      all 9 heroes pass the 3-floor soak.
- [x] The place is kept in git: place/Duskfall.rbxl (see place/README.md).
- [x] Store-page screenshots captured: media/store/ (local, not in git).

## Next for Claude

- Watch the FellThroughFloor analytics event after launch (one catch in the
  last soak, cause not yet found; the safety net put the hero back).
- A first-win reward in the castle (a title or cosmetic for reaching the dawn).
- More store shots in the Amethyst Hollows and Frostvein Depths.

## Only the owner can do these (Roblox account)

1. Publish the place to Roblox (File > Publish to Roblox).
2. Game Settings > Security: turn on "Enable Studio Access to API Services"
   so saving can be tested in Studio.
3. Create the Game Passes and Developer Products listed in
   `src/ReplicatedStorage/Shared/Monetization.lua` on the Creator Dashboard
   and paste their IDs there (every ID is 0 until then, so nothing is for sale).
4. Upload the icon and thumbnails; write the description.
5. Fill in the experience questionnaire (content maturity).
6. Server size: 1-4 players suits the co-op runs.
7. Play one run on a phone after publishing to check performance.
