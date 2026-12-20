# Duskfall — Launch Plan

Goal: a finished, fair, stable game that can be published and earn from
cosmetics and convenience, with no paid random items.

## Done in code (Claude)

- [x] Save safety: session-locked profiles (UpdateAsync). A second server waits
      for the first to let go; a server that lost the player can't overwrite
      newer progress; every save on shutdown runs in parallel. Robux purchases
      save before Roblox is told they're done.
- [ ] A real ending: the descent is 30 floors (5 biomes x 6 floors). Bosses
      on 5/10/15/20/25, drawn from a pair per slot so runs differ; The
      Nightmare waits on floor 30. Beating it wins the run.
- [ ] Endless: after a first win, later runs may keep descending past 30.
- [ ] Deep-floor test: build and clear floors 1-30 with every class, no errors.
- [ ] Back up the place (generated models live only there) into git.
- [ ] Store-page screenshots captured from the game for the user to upload.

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
