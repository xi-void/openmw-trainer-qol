# OpenMW Trainer QoL

Standalone Training window replacement for **OpenMW 0.51.0**. A compact
Morrowind-style window shows the trainer, three aligned skill rows, prices and
gold. Buy repeated sessions directly from the window. Training is instantaneous
by default. The player verified the purchase backend in-game. The redesigned
window still needs visual checks in OpenMW.

## Install and enable

Requires OpenMW 0.51.0, standard Morrowind Lua scripts and Morrowind data.
No MWSE, ESP, extra Lua library or runtime compilation is needed.

1. Keep `TrainerQoL.omwscripts` and `scripts/TrainerQoL/` together. This repository
   root can be used directly as the data directory.
2. Add that directory in the launcher and enable `TrainerQoL.omwscripts` in
   Content Files. Equivalent additions to your existing `openmw.cfg`:

   ```ini
   data="/home/anon/Projects/openmw-trainer-qol"
   content=TrainerQoL.omwscripts
   ```

   Substitute your actual path. Preserve existing game data/content entries.
3. Set `enabled = true` in [config.lua](scripts/TrainerQoL/config.lua).
   Set `enablePurchases = true` to test purchases. Both ship set to false.
   Leave `advanceTrainingTime = false` for your first test.
4. Disable competing Training mods, including Quicktrain's automatic reopening.
5. Fully restart, load a disposable save and enter Training through normal NPC
   dialogue. Follow [TESTING.md](docs/TESTING.md).

Only the manifest and `scripts/TrainerQoL/` are needed for a minimal installation.
API revisions other than 129 or UI versions other than 3 retain native Training
until investigated.

## Controls and configuration

| Input | Current behavior |
| --- | --- |
| Up / Down | Select a skill, wrapping at either end |
| Enter / E / keypad Enter | Train once, or refresh eligibility in preview mode |
| Click a skill row | Select and train if available. A blocked row shows its reason. |
| Train / check control | Send the same request for the selected skill |
| Escape / Close | Return to dialogue |

Requests keep the window open and selection on the same skill ID if still
offered. Held keys do not repeat; release and press again for another request.
Wait for the result before pressing again. There is no five-session limit.

The window uses OpenMW's Morrowind fonts, colors and border templates. Skill
names wrap inside their own column, and blocked rows show their current level
and **Unavailable**. There are no new UI settings. The layout uses the Windows
layer width and native font size at opening. Close and reopen Training after a
resolution change to remeasure it.

With `advanceTrainingTime = true`, each verified purchase advances the clock
by two game hours through OpenMW's world API. Both settings omit native rest,
including regeneration and the rest-specific processing of active effects.
See [LUA_TRANSACTION_PARITY.md](docs/LUA_TRANSACTION_PARITY.md).

Other options in [config.lua](scripts/TrainerQoL/config.lua)

- `debug = true`: log openings and rejection codes to `openmw.log`. Errors are
  logged even when debug is false.
- `trainerSkillBasis = 'auto'`: accept only offers/eligibility that do not depend
  on the engine's trainer-skill setting. To explicitly match
  `[Game] trainers training skills based on base skill`, choose `'base'` for true
  or `'modified'` for false. This does not change the engine setting.

Prices use the source's selection-charge equation, binary32 rounding, derived
disposition, Mercantile, Luck, Personality, fatigue and GMSTs. They are labelled
source-derived because no native quote API exists. The native zero-skill display
can differ from the actual zero charge; this mod shows the charge. Invalid/missing
inputs produce `Unavailable`, not an estimate.

Maximum skill is 100 under default progression. Restricted rows have no
next-level arrow. The window gives distinct reasons for insufficient gold, unknown
prices and read-only mode. Progression mods can change or veto a gain. Content
trainers use their native service and live stats. Tamriel Rebuilt purchases still
need in-game verification.

## Disable or remove

Set `enabled = false` and fully restart to restore native Training. There is no
public unregister function, so `reloadlua` is not a supported live toggle.
To remove, quit and disable the manifest, then remove its data entry if desired.
Wait for the purchase result before saving. The mod saves request counters
and a fault marker to prevent replay after a load. If a save was taken during
a pending purchase, return to a save from before the purchase.

## Structure and tests

| Module | Responsibility |
| --- | --- |
| `player.lua` | Input, mode lifecycle, deduplication and selection |
| `model.lua` | Trainer offers and live data |
| `pricing.lua` | Source-derived binary32 price arithmetic |
| `backend.lua` | Shared eligibility and fresh quotes |
| `global.lua` | Payment, compensation, and optional world time |
| `progression.lua` | Trainer-source progression and compensation of known stats |
| `view.lua` | Layout, currency and blocking reasons |
| `config.lua`, `log.lua` | Startup options and logging |

From the repository root:

```sh
lua5.1 tests/run.lua
luajit tests/run.lua
python3 tests/check_pricing.py
```

The last command needs `g++`, Lua 5.1 and LuaJIT for development only.
The Lua suite exercises payment, progression, repeated purchases, UI controls
and injected failures using API doubles. The C++ comparison covers 5,436 price
cases in each runtime. Follow the disposable-save procedure for acceptance.
[TESTING.md](docs/TESTING.md)

The backend uses public Lua APIs across several event batches. Compensation
can restore known fields after detectable failures. Other mods can still alter
state during a purchase, and OpenMW offers no atomic rollback for those
side effects. [Transaction protocol](docs/TRAINING_BACKEND.md)
