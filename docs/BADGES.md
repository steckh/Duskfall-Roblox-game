# Badges

The game can give seven Roblox badges. Each one has to be created once on the
Creator Dashboard, and its number pasted into the game. Until then nobody gets
that badge, but the game remembers who earned it, and they get it the next time
they join after the number is in.

## Create them

1. Open the [Creator Dashboard](https://create.roblox.com/dashboard/creations),
   hover over Duskfall, click the three dots and choose **Create Badge**.
2. Paste the name and description from the table, add a picture, leave **Badge
   is Enabled** on, and create it.
3. In Duskfall's **Engagement > Badges**, hover over the badge, click the three
   dots and choose **Copy Asset ID**.
4. Paste the number into `src/ReplicatedStorage/Shared/Badges.lua`, in place of
   the `0` after `Id =` on the line with the same key.

**Price.** Roblox lets you create a few badges a day for free and charges Robux
for more. Its guide says 5 free per 24 hours (GMT) and 100 Robux for each one
after that (read on 25 December 2026). Look at the price on the page before you
confirm. To pay nothing, create five one day and two the next.

## The list

Pictures are 512 x 512 and cut to a circle: keep the subject in the middle, big
and simple, as badges are shown small.

| Key in Badges.lua | Name | Description | Picture |
| --- | --- | --- | --- |
| `FirstRun` | First Descent | Finish your first run. Falling counts. | A hero's back at the top of a dark stair, torch in hand |
| `FirstBoss` | Bossbreaker | Beat your first boss. | The Slime King's crown, cracked, lying in slime |
| `Floor10` | Ten Floors Down | Clear floor 10. | A stone door marked X with firelight behind it |
| `Floor20` | Twenty Floors Down | Clear floor 20. | A deeper, colder door marked XX, with frost and blue light |
| `Nightmare` | The Dawn | Beat the Nightmare on floor 30 and win the run. | The Nightmare's dark shape breaking apart in front of a sunrise |
| `Prestige` | Marked | Give up a run for your first prestige rank. | A glowing rune burnt into the back of a gauntlet |
| `PartyWin` | Dawn Together | Win a run with two or more heroes in it when the Nightmare falls. | Two heroes side by side against the sunrise |

If you change a name or description on the Dashboard, players see the
Dashboard's version. Don't change the keys: they are written into saves.

## Good to know

- Players who earned a badge before badges existed get it about ten seconds
  after they join. Only the party badge can't be given for the past, because old
  saves don't say who won together.
- Badges are never given in Studio. The Output window says what would have been.
- If Roblox refuses or is down, the game tries three more times over about five
  minutes, then again the next time that player joins.
