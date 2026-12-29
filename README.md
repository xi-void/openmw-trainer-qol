# OpenMW Trainer QoL v0.1.2

Standalone Training window replacement for **OpenMW 0.51.0 and 0.52.0**. A compact
Morrowind-style window shows the trainer, three aligned skill rows, prices and
gold. Buy repeated sessions directly from the window. Each purchase advances
the clock by two game hours by default. You can also train instantly or use
read-only preview. [Release notes](CHANGELOG.md)

## Install and enable

Requires OpenMW, the standard Morrowind Lua scripts and Morrowind data.
No MWSE, ESP, extra Lua library or runtime compilation is needed.

1. Extract `TrainerQoL-v0.1.2.zip` to its own data directory. Keep
   `TrainerQoL.omwscripts` and `scripts/TrainerQoL/` together at its root.
   When upgrading, replace the previous files and reapply any personal
   [config.lua](scripts/TrainerQoL/config.lua) settings.
2. Add that directory in the launcher and enable `TrainerQoL.omwscripts` in
   Content Files. You can also add these lines to your existing `openmw.cfg`.

   ```ini
   data="/path/to/TrainerQoL"
   content=TrainerQoL.omwscripts
   ```

   Substitute your actual path. Preserve existing game data/content entries.
3. The included configuration enables the window, purchases, two-hour time
   advancement and debug logging. Set `enablePurchases = false` for preview,
   `advanceTrainingTime = false` for instant training or `debug = false` for
   quieter logs.
4. Disable competing Training mods, including Quicktrain's automatic reopening.
5. Fully restart, load a disposable save and enter Training through normal NPC
   dialogue. Follow [TESTING.md](docs/TESTING.md).

## Compatibility

The minimum Lua API revision is **129** (OpenMW 0.51.0). The latest verified
revision is **167** (OpenMW 0.52.0). Both were tested in-game. Intermediate
revisions can run if the required capabilities are present. Newer revisions
also log a compatibility warning in `openmw.log`, even with debug off.
Future API behavior remains unverified.

The mod keeps native Training if the revision is invalid or too old, or if
required capabilities are missing at startup. Checks include UI v3 or later,
MWUI templates, input and pricing data. Purchases also require SkillProgression
v2 or later with the Trainer source and a working global payment and refund
handler. The handler must confirm readiness before the window is replaced.
Two-hour training requires `world.advanceTime`. Preview works without the
purchase APIs. [API audit](docs/LUA_TRANSACTION_PARITY.md#openmw-052-audit)

## Controls and configuration

| Input | Current behavior |
| --- | --- |
| Up / Down | Select a skill, wrapping at either end |
| Enter / E / keypad Enter | Train once, or refresh eligibility in preview mode |
| Click a skill row | Select and train if available. A blocked row shows its reason. |
| Train / check control | Send the same request for the selected skill |
| Escape / Close | Return to dialogue |

Requests keep the window open and selection on the same skill ID if still
offered. Release and press again for another request. Held keys do not repeat.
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

- `debug = true` logs window openings, rejection codes and transaction traces
  to `openmw.log`. Errors and warnings are logged even when debug is false.
- `trainerSkillBasis = 'auto'` accepts only offers and eligibility that do not
  depend on the engine's trainer-skill setting. To explicitly match
  `[Game] trainers training skills based on base skill`, choose `'base'` for true
  or `'modified'` for false. This does not change the engine setting.

Prices use the engine's selection-charge equation, binary32 rounding, derived
disposition, Mercantile, Luck, Personality, fatigue and GMSTs. The mod calculates
them because OpenMW has no native quote API. The native zero-skill display
can differ from the actual zero charge. This mod shows the charge. Invalid or
missing inputs produce `Unavailable`.

Maximum skill is 100 under default progression. Restricted rows have no
next-level arrow. The window gives distinct reasons for insufficient gold, unknown
prices and read-only mode. Progression mods can change or veto a gain. Content
trainers use their native service and live stats. See the
[in-game checks](docs/TESTING.md#v012-verification) for tested examples.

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
| `compat.lua` | Lua API revision, interface and capability checks |
| `player.lua` | Input, mode lifecycle, deduplication and selection |
| `model.lua` | Trainer offers and live data |
| `pricing.lua` | Source-derived binary32 price arithmetic |
| `backend.lua` | Shared eligibility and fresh quotes |
| `global.lua` | Payment, compensation, and optional world time |
| `progression.lua` | Trainer-source progression and compensation of known stats |
| `view.lua` | Layout, currency and blocking reasons |
| `config.lua`, `log.lua` | Startup options and logging |

Run the tests from the repository root.

```sh
lua5.1 tests/run.lua
luajit tests/run.lua
python3 tests/check_pricing.py
```

The last command needs `g++`, Lua 5.1 and LuaJIT for development only.
The Lua suite exercises both API revisions, simulated future versions, missing
capabilities, UI controls, payment, XP, rollback, time and save/load using API
doubles. The C++ comparison covers 5,436 price cases in each runtime.
For in-game checks, follow the [disposable-save procedure](docs/TESTING.md).

The backend uses public Lua APIs across several event batches. Compensation
can restore known fields after detectable failures. Other mods can still alter
state during a purchase, and OpenMW offers no atomic rollback for those
side effects. [Transaction protocol](docs/TRAINING_BACKEND.md)
