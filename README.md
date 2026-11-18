# OpenMW Trainer QoL

Standalone Lua Training-window replacement for **OpenMW 0.51.0**. The user has
verified the Milestone 1 window in-game. **Milestone 2 remains blocked: this build
does not purchase training.**

This iteration adds source-derived training prices, integer gold formatting,
trainer/attribute/maximum/affordability checks, clear reasons and refreshed
requests that preserve selection. The existing layout is retained. No gold,
skills, progression counters or game time are changed by this build.

Lua can advance the clock, but does not expose vanilla training's native
rest/effect processing or an acknowledged training transaction. Charging for a
partial session would change gameplay. See [TRAINING_BACKEND.md](docs/TRAINING_BACKEND.md)
for evidence, price arithmetic and the smallest viable engine API proposal.
No engine fork is included.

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
3. Set `enabled = true` in [config.lua](scripts/TrainerQoL/config.lua). The shipped
   default is false. User configuration was not changed automatically.
4. Disable competing Training replacements, including Quicktrain's replacement UI.
5. Fully restart, load a disposable save and enter Training through normal NPC
   dialogue. Follow [TESTING.md](docs/TESTING.md).

Only the manifest and `scripts/TrainerQoL/` are needed for a minimal installation.
API revisions other than 129 or UI versions other than 3 retain native Training
until investigated.

## Controls and configuration

| Input | Current behavior |
| --- | --- |
| Up / Down | Select a skill, wrapping at either end |
| Enter / E / keypad Enter | Recheck the skill, report rejection and refresh values |
| Click a skill row | Select it and issue the same request |
| Check / refresh control | Recheck the selection |
| Escape / Close | Return to dialogue |

Requests keep the window open and selection on the same skill ID if still
offered. Held keys do not repeat; release and press again for another request.
No per-frame polling or five-session limit is added. Read-only/unavailable labels
remain because purchases are not implemented.

Other [configuration](scripts/TrainerQoL/config.lua) options:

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
next-level arrow. Insufficient gold is distinct from unknown price or unavailable
backend. Modified leveling systems need separate integration. Content trainers
use their native service and live stats; Tamriel Rebuilt purchases are unverified.

## Disable or remove

Set `enabled = false` and fully restart to restore native Training. There is no
public unregister function, so `reloadlua` is not a supported live toggle.
To remove, quit and disable the manifest, then remove its data entry if desired.
No custom gameplay/save state is stored.

## Structure and tests

| Module | Responsibility |
| --- | --- |
| `player.lua` | Input, mode lifecycle, deduplication and selection |
| `model.lua` | Trainer offers and live data |
| `pricing.lua` | Source-derived binary32 price arithmetic |
| `backend.lua` | Eligibility and rejection before mutation |
| `view.lua` | Layout, currency and blocking reasons |
| `config.lua`, `log.lua` | Startup options and logging |

From the repository root:

```sh
lua5.1 tests/run.lua
luajit tests/run.lua
python3 tests/check_pricing.py
```

The last command needs `g++`, Lua 5.1 and LuaJIT for development only. 22 contract
tests and 5,436 C++ arithmetic comparisons pass in both Lua runtimes. These do not
demonstrate a successful engine transaction. Purchase integration remains
explicitly blocked; **Milestone 2 is not complete**.

The historical [feasibility report](docs/FEASIBILITY.md) and current
[backend report](docs/TRAINING_BACKEND.md) contain pinned sources. No Quicktrain
code/assets were copied; its source/license could not be verified. Text is English,
with game names from records. Font/scaling checks remain manual.
