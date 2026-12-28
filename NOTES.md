# Threat Readout: design notes

Status (2026-12-28): first version built (`mod/ThreatReadout`) and seen working in game
(Medium, Concordia, 1 survivor, Compass on). Remaining checks are at the end.

A small *Stranded: Alien Dawn* mod that shows enemy wave strength on the standard
HUD, with a tooltip breaking down where it comes from. Display only: it reads the
game's values and changes nothing.

Everything here comes from reading the game's Lua (`ModTools\Src` in the game
folder). None of it has been checked in a running game.

## How wave strength works

The game keeps one number, `EventProgress`, recalculated every in-game hour
(`Lua/Moon.lua`, the "Progress" thread):

    EventProgressNoVar = Time + Survivors + Buildings + Resources + Bonus
    EventProgress      = EventProgressNoVar * random(VariationMin..VariationMax) / 100

| Global | What it counts |
|---|---|
| `EventProgressSurvivors` | Flat amount per living survivor; skills and health don't matter |
| `EventProgressBuildings` | Materials spent on buildings, mechs and crawlers, plus a surcharge (`progress`) on military and late-game items |
| `EventProgressResources` | Stored goods plus survivors' equipped gear; resource piles on the ground don't count |
| `EventProgressTime` | Points per 48-day year |
| `EventProgressBonus` | Robots DLC: Hope's sentience stages add 200, 400 and 600 |

After each recalculation the game sends `Msg("EventProgressChanged")`, but only
if `EventProgress` changed.

### Difficulty

| | Easy | Medium | Hard | VeryHard | Insane |
|---|---|---|---|---|---|
| Points per survivor | 10 | 15 | 25 | 30 | 40 |
| Buildings factor | 50% | 75% | 125% | 175% | 300% |
| Resources factor | 40% | 75% | 125% | 175% | 300% |
| Points per year | 0 | 0 | moon's | 50 | 200 |

These are the same on every moon. The moons define their own buildings and resources
factors (Concordia 80% and 40%), but **the game doesn't use them**: a difficulty
modifier starts from the setting's class default (100%), not the moon's value
(`base_<prop>` in `CommonLua/Classes/Modifiers.lua`), and every difficulty modifies
both. Points per year only survive on Hard, which doesn't modify them. Seen live on a
Medium/Concordia save: both factors are 75, base 100.

The live values are on `MoonInstance` (`ProgressSurvivor`, `ProgressYear`,
`ProgressBuildingsFactor`, `ProgressResourcesFactor`, `ProgressVariationMin/Max`).
Sources: `Data/MoonDef.lua`, `Data/GameDifficultyDef.lua`.

### Moons

- Concordia: no effect on strength.
- Nyx: 50 points per year, on Hard only.
- Jason: always x1.5.
- Chaos: random x0.5 to x1.5, rerolled hourly; 100 points per year, on Hard only.

### From strength to enemies

    count = EventProgress * attack multiplier / average EventProgressValue of the mix

(`InvaderSpawnDef:CalculateInvadersCountMod`, `Lua/UnitComponents/UnitInvaderSpawn.lua`.)
The fraction left over is the chance of one more enemy.

- Costs: Skarabei 10, Dragonfly 30, Shrieker 45, Glutch 50, Scissorhands 90,
  Scissorhands Brute 180, Juno 250, Juno Brute 500.
- Multiplier: 100%, except Military Outpost: 125% when attacking survivors, 150%
  when attacking the wonder.
- Strength is read when the attack spawns, and the mix is random, so any wave size
  we show is an estimate.
- Unlocked types: `UnlockedInsectMinions`, `UnlockedInsectBosses`.
- Guardian robots (DLC) use the same number (`DLC/Robots/Code/Guardians.lua`).

## When the next wave comes

- Every in-game hour the game has a 10% chance to try an attack
  (`StoryBitCategory` "Attacks", `Data/StoryBitCategory.lua`; hourly tick in
  `Lua/__const.lua`).
- It can only succeed once two cooldowns have run out: `Attack` and
  `MinTimeBetweenAttacks`. At least one conscious survivor must also be on the map.
- Both can be read: `Game:GetCooldown(id)` returns the game time left, or nil when it
  has run out (it can also return `true` for an open-ended one).
- So the earliest time is known exactly: the longer of the two. After that it is a
  roll: about 50% within 7 hours, 92% within a day, 10 hours on average.
- The `Attack` cooldown is rolled after each attack from the moon's
  `AttackCooldownMin/Max` (3-7 days on Concordia), but a difficulty that changes these
  (all but Medium) uses the default 3-9 days instead, scaled. On moons with
  `AttackCooldownProgressReduction` it also gets shorter from 300 strength up
  (`Lua/Moon.lua`).
- Nyx: attacks only start at night, so the wait can run on to the next night.
- The wave gathers for about 6 hours after it appears before it advances (`Data/SpawnDef.lua`;
  shorter on Nyx). The estimate is for when it appears.
- Things that move the date: attacks on the military wonder set their own shorter
  cooldown, and Hope can delay an attack by 5 days. Reading the live cooldowns covers
  both.
- Orbital radio attacks are a separate category that doesn't use the `Attack`
  cooldown, so the estimate doesn't cover them.

## Proposed design

**On the HUD:** an icon and the number, e.g. `412`.

**Tooltip:** same look as the game's resource bar tooltips (the user's reference is
Raw food): a title, a one-line summary, then headers with indented details, and
amounts on the right. No icons (decided 2026-12-28). Contents are a proposal. Example for Hard on Concordia:

                      Threat
    Next wave in about 3-4 days.

    Difficulty                         Hard
        All sources                   x1.25
    Moon                          Concordia
    Survivors                           150
        6 survivors x 25                150
    Buildings                           170
        Construction materials           60
        Turrets                          90
        Traps and lures                  20
    Resources                            92
        Equipped gear                    30
        Medicines                        25
        Cooked meals                     15
        Building materials               10
        Everything else                  12

- Summary line: time to the next wave, not its size (decided 2026-12-28). Proposed
  wording, from the longer cooldown to one day later:
  - More than a day left: "Next wave in about 3-4 days."
  - Less than a day left: "Next wave within about 2 days."
  - Cooldowns run out: "Next wave could come at any time." (Nyx: "any night".)
  Whole days on purpose: the exact earliest hour is known, but showing it would take
  away the surprise.
- Order is fixed, from least to most volatile (decided 2026-12-28): Difficulty, Moon,
  Hope's bonus, Time, Survivors, Buildings, Resources.
- Defenses and stored goods are split by kind (decided 2026-12-28), biggest first:
  - Defenses: Turrets (crawler guns too), Traps and lures (with flamethrower and
    siren), Mechs and robots, Communications (orbital radio and antenna), Ansible
    Relay. Listed by class in the code; a test checks the list against the game's
    source. Buildings from other mods show as "Other special items".
  - Stored goods: the resource bar's groups, with the ten building materials
    combined. The five biggest are named (`storage_rows`), the rest are "Everything
    else". With four, "Everything else" was the biggest row on a large colony.
- Difficulty and Moon always show. They aren't points: they scale the sources below,
  whose numbers already include them.
  - Difficulty: one "All sources" row when the multipliers match (Hard), otherwise a
    row per source. VeryHard and Insane also add points per year.
  - Moon: its buildings and resources factors only if the game uses them (see
    Difficulty above), plus a "Total" row on Jason (x1.5) and Chaos (x0.5 to
    x1.5). That one applies to the sum, so the source rows do NOT include it: on
    Jason they add up to less than the HUD number.
- A points source at 0 is left out (e.g. Time on Concordia below VeryHard).
- Header totals are the game's own globals. The Buildings and Resources details are
  not stored anywhere: we'd work them out the way `GetProgressBuildings` and
  `GetProgressResources` do (`Lua/Moon.lua`). Do that when the tooltip opens, not
  continuously. They can differ slightly from the header, which is hourly.

How the game builds its version, to copy:
- The control uses `RolloverTemplate = "Rollover"`, with a title and a
  `GetRolloverText` function (`Lua/XTemplates/InfobarButton.lua`).
- The text is the summary, a blank line, then the rows
  (`StrandedInfobar:GetRolloverText`, `Lua/UI/Infobar.lua`).
- Each row is one line of tagged text (`StrandedInfobar:FormatRolloverTextLine`):
  `<indent><color HUDAmount>NAME</color><right><em>AMOUNT</em><left>`
  - `<indent>` is a tab for detail rows and empty for headers
    (`Infobar:GetResourceRowText`, `CommonLua/Libs/Sim/UI/Infobar.lua`).
  - Header amounts leave out `<em>`, which is why they look dimmer.
- The game's own rows use a `<res(...)>` tag for the amount, which adds an icon. Ours
  use a plain number instead.

**Other details:**
- Chaos rerolls hourly, so a raw `EventProgress` would jump around. Show the steady
  value on the HUD and the range in the tooltip. Jason's fixed x1.5 should be
  included in the HUD number.
- Hide it in Peaceful mode (`IsGameRuleActive("PeacefulMode")`), which turns off the
  regular attack waves.

## Where it goes

The top-left HUD column (`idTopLeft` in `Lua/XTemplates/InGameInterface.lua`), which
holds the season/research/temperature strip (`Lua/XTemplates/HUDTimeControls.lua`).
It goes inside that strip, at its right end, which makes the strip longer (decided
2026-12-28).

- The strip should grow by itself: it is left-aligned and sized by its contents, and
  its background art stretches (`Dock = "box"`, with only the angled right end, 21
  units, kept fixed). No new art needed.
- Add our control as the last item of the strip's inner row (research, temperature,
  indoors/outdoors). That row has no Id: find it as the parent of the research button.
- The indoors/outdoors label has a 20-unit right margin that clears the angled end.
  Move that margin to our control, or there will be a gap before it.
- That label keeps the same width whichever text it shows, so ours shouldn't shift as
  the cursor moves. Give our number a MinWidth so 3 to 4 digits don't resize the strip.
- Space on the right: the resource bar is the close neighbour (the portraits sit below
  it). Measured on a 2000 px wide screenshot: about 50 px free with 19 resources shown.
  - The bar is centred and can show 21, which would take about 49 px of that.
  - It ignores UI scale above 100% (`StrandedInfobar:SetOutsideScale`) but the strip
    doesn't. At maximum UI scale the bar covered the last digit of a 4-digit number, so
    the readout has no extra spacing (`gap`, `icon_gap`). By the screenshot that
    leaves it only just clear with 19 resources: one more shown, or a 5-digit number,
    would be covered again at that scale.
  - With the resource bar hidden, the portraits slide up to the top edge
    (`SurvivorSelector:PlayExpandAnimation`). By the same measurements they'd need about
    11 survivors to reach the strip.
  - If it's a problem, the fallback is our own row below.

- The strip's research button is a stock example of a HUD control with a tooltip
  (`RolloverTitle`, `RolloverText`, `RolloverAnchor`).
- Not the resource bar: it slides away when the resource overlay is off.

**SAD Compass already does the hard part.** `Compass.lua` listens for
`InGameInterfaceCreated`, adds stock `XWindow`/`XText` controls to `idTopLeft`, and
also attaches right away if a game is already running. Reuse that pattern instead of
replacing a game template. Differences here:
- Update on `EventProgressChanged` instead of a polling thread.
- The control must handle the mouse for its tooltip (Compass turns that off).

Compass adds its strip to the same column, so test with both mods on.

The game has its own readout of these numbers in the pause menu
(`Lua/XTemplates/InGameMenuMain.lua`, "progress debug"), shown only with
`Platform.cheats` or `Platform.developer`. Useful for checking ours.

## Open questions

- Exact number, or a label such as Low / High as well?
- Any mod options?

## Seen in game (2026-12-28, two saves)

- The strip grows to fit, clear of the resource bar, and Compass sits below untouched
- The icon (`UI/Hud/st_combat`, a crosshair) fits the strip
- Very Hard, 8 survivors: Time and per-source Difficulty rows are right, and 4 digits fit
- Maximum UI scale (Very Hard, 19 resources): the number is clear of the resource bar,
  and the tooltip fits with room for about 7 more rows
- The split defense and storage rows add up to their headers
- Tooltip matches the resource bar's look; the sources add up to the HUD number

## Check in game

- The strip against the portraits with 11+ survivors and the resource bar hidden
- Gamepad: can the tooltip be reached?
- Chaos and Jason tooltips, and a Peaceful game (hidden)
- A new game, and enabling the mod mid-game
