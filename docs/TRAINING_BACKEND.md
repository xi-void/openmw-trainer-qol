# Training backend: Milestone 2

**Status: blocked for actual purchases on stock OpenMW 0.51.0. Milestone 2 is not
complete.** The user has confirmed the Milestone 1 window replacement in-game.
No skill gain, gold debit or training-time advancement by this mod has been
verified in-game. This iteration implements source-derived prices, eligibility
diagnostics, refreshed requests and input fixes. Every purchase request returns
a failure before any gameplay mutation.

## Confirmed capabilities

Baseline: official `openmw-0.51.0`, commit
[`f4bec41444214a7903bebd178389ca22ca13f646`](https://github.com/OpenMW/openmw/tree/f4bec41444214a7903bebd178389ca22ca13f646),
Lua API 129, UI interface 3. Installed declarations were cross-checked with the
official versioned documentation and release source. No development-only API,
MWSE function, private UI function or engine fork is used.

| Capability | Confirmed 0.51 access | Decision |
| --- | --- | --- |
| Trainer reference/service/skills | Native Training target, NPC records, live stats | Used |
| Native quote/commit | No public binding found | Quote formula reproduced; commit unavailable |
| Derived disposition | `types.NPC.getDisposition(trainer, player)` | Used, including native modifiers |
| Mercantile, attributes, fatigue, GMSTs | Stats accessors and `core.getGMST` | Used for pricing |
| Gold removal | Global `GameObject:remove(count)` on inventory stacks | Exists; not called independently |
| Merchant gold pool | `types.Actor.getBarterGold` / `setBarterGold` | Exists; not changed independently |
| Skill/level progression | Player `I.SkillProgression.skillLevelUp(id, 'trainer')` | Exists; not called independently |
| Clock/weather/item recharge | Global `world.advanceTime(hours)` | Exists; does not perform native rest |
| Rest/effect processing | No public equivalent of `MechanicsManager::rest(hours, false)` found | Blocking requirement |
| Native trainer-skill setting | No public getter found | Agreement check or explicitly matching config |
| Atomic commit/result | No training completion/result API | Requires an engine contract |

## Price calculation

`pricing.lua` implements the native selection-charge equations. It is a
**source-derived calculation**, not a native quote call. The UI identifies it as
such. Inputs are reread on every request and reopening.

Sources:

- [`TrainingWindow::setPtr` / `onTrainingSelected`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/trainingwindow.cpp):
  base price, display-versus-debit behavior and restrictions.
- [`MechanicsManager::getBarterOffer`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwmechanics/mechanicsmanagerimp.cpp#L574):
  purchase-price equation.
- [`NPC.getDisposition` binding](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/types/npc.cpp#L264):
  the same derived-disposition calculation used by barter.
- [`CreatureStats::getFatigueTerm`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwmechanics/creaturestats.cpp#L39),
  [`Stat::getModified`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwmechanics/stat.cpp#L23)
  and [`Npc::getSkill`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwclass/npc.cpp#L1256):
  fatigue and modified-skill inputs.

In mathematical notation, with float rounding at the corresponding engine steps:

```text
base = trunc(player base skill * iTrainingMod)
fatigue maximum = max(0, fatigue base + modifier)
ratio = 1 if floor(maximum) == 0, otherwise max(0, current / maximum)
fatigue term = fFatigueBase - fFatigueMult * (1 - ratio)
rating = min(Mercantile, 100) + min(0.1 * Luck, 10) + min(0.2 * Personality, 10)
player term = (derived disposition - 50 + player rating) * player fatigue term
trainer term = trainer rating * trainer fatigue term
buy factor = 0.01 * (100 - 0.5 * (player term - trainer term))
charge = 0 if base == 0, otherwise max(1, trunc(base * buy factor))
```

The implementation preserves source evaluation order; the shorthand `rating`
above must not be regrouped when implementing float arithmetic. Lua uses doubles;
the engine uses binary32 here. A round-to-nearest-even helper reproduces binary32
intermediates, constants and integer-to-float conversions. It handles nonpositive
fatigue, maximum fatigue below one, fatigue above maximum, caps and truncation.
Invalid/missing/nonfinite inputs and out-of-range integer prices produce
`price_unavailable`, never an invented fallback.

At zero base skill, native `setPtr` displays a price after a preliminary minimum
of one; native `onTrainingSelected` omits that minimum and can charge zero. The
custom cost intentionally follows **the selection charge**. Reconciling this
native quote/debit discrepancy belongs in a future API contract.

Validation: 5,436 cases match an independent C++ float reference under both Lua
5.1 and LuaJIT. The reference disables float contraction and fast-math. It checks
the release's scalar equations, not the running engine. Custom builds with
different equations or float optimization are outside that claim; in-game price
comparison is still required. The C++ harness is a development test, not a mod
dependency, and no Quicktrain source is used.

## Eligibility and content compatibility

Offer ranking retains native content order for ties and reads live stats,
including autocalculated and content-mod NPCs. There is no trainer database.
With `trainerSkillBasis = 'auto'`, both ordered top-three lists must agree. If the
selected skill's base/modified caps straddle the player's skill, eligibility is
indeterminate. Alternatively explicitly match the engine setting: `'base'` for
`trainers training skills based on base skill = true`, `'modified'` for false.
This does not change the engine setting. A wrong choice can show wrong offers/caps.

Checks report distinct maximum, trainer, attribute, unknown-setting, unknown-price,
insufficient-gold and unavailable-backend reasons. Definite skill restrictions
precede affordability in the UI, so money does not appear to solve an impossible
increase. This differs from the native handler's first-failure ordering. The
governing restriction compares player **base** skill to the **modified** attribute.
Maximum 100 follows default Morrowind progression. The requested safeguard also
rejects fractional values whose +1 would exceed 100; custom leveling systems need
separate integration. No five-sessions-per-level limit is added.

`row.eligible` means these known mechanical checks passed. `row.trainable` remains
false while the backend is unavailable. Restricted rows have no next-level arrow:
100 → 101 is never presented. A quoted cost does not imply a purchasable session.

## The missing rest step

This refines the first investigation: **`world.advanceTime(2)` is public in 0.51**.
Its [documentation](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/openmw_world.html)
explicitly excludes regeneration. The
[`binding`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/worldbindings.cpp#L74)
queues engine time advancement and AI fast-forwarding. The
[`world implementation`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwworld/worldimp.cpp#L787)
handles loaded-cell magic-item recharge, weather, calendar and related updates.
Changing GameHour or time scale would not be equivalent.

Native Training separately calls `MechanicsManager::rest(2, false)` **before**
advancing time. Its
[`Actors::rest`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwmechanics/actors.cpp#L1876)
restores fatigue on living managed actors, processes effects according to range,
death and state, updates visuals and fast-forwards AI. Effect duration uses the
game-time scale, including its zero case. Its
[`adjustMagicEffects`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwmechanics/actors.cpp#L779)
also handles effect-caused deaths and summons. `sleep = false` matters: this is
not an unconditional health/magicka refill.

Removing active spells, restoring only player fatigue or moving the clock omits
this native processing. No timed active-spell update/rest operation was found in
the public API or built-in events. The
[`durationLeft` binding](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/magicbindings.cpp#L315)
is explicitly read-only, so subtracting time from active effects is not an
available shortcut. Reimplementing rest would expand into engine
magic, death and summon logic, with substantial content-mod incompatibility. The
mod does not charge for an incomplete imitation of a session.

## Progression and atomicity

Native training uses SkillProgression with source `trainer`. Default
[`playerskillhandlers.lua`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data-mw/scripts/omw/playerskillhandlers.lua)
handles skill gain, retained fractional XP, character-level progress, governing
attribute and specialization counters. A direct `.base` write bypasses that
integration. The progression call must not be repeated after a native commit.

The dispatcher has no transaction success result; handlers can veto or throw.
Gold removal/pool changes are global operations; progression is in the player
context with delayed stat writes. A boolean lock and event exchange do not make
those operations atomic or supply rollback. This revision performs **none** of
the mutations when the full behavior is unavailable. Tests do not fabricate a
successful engine purchase.

## Code and input

`model.lua` reads data; `pricing.lua` supplies pure arithmetic; `backend.lua`
inspects eligibility and explicitly rejects requests. `player.lua` shares one
Enter/E/keypad/mouse request route and keeps selection by ID. `view.lua` retains
the layout while displaying integer currency and reasons. `log.lua` always logs
errors and enables extra diagnostics through `config.debug`.

A shared key-down guard prevents widget/engine duplication until release. A
generation guard rejects stale mouse callbacks after closing. Repeated deliberate
presses work; row clicks select and request. Requests refresh gold, cost and
restrictions and retain the selected ID if still offered. Escape removes only
Training. There is no frame polling. This is request deduplication, not proof of
a future asynchronous purchase protocol: its pending guard must last until
engine completion.

## No-fork investigation: Quicktrain and native-window alternatives

The extracted Quicktrain source was inspected on 2026-11-18. It reveals two
separate approaches, not a previously missed native purchase API:

- [quicktrain.lua:7–25](../references/quicktrain/scripts/QuickTrain/quicktrain.lua#L7-L25)
  reopens Training through public UI modes after simulation timers and a
  `skillraise` sound check. With replacement disabled, the original window makes
  the native purchase, including rest and time. This is a reopening heuristic,
  not a continuously open custom window or a transaction completion event.
- [training_window.lua:110–148](../references/quicktrain/scripts/QuickTrain/training_window.lua#L110-L148)
  implements its own purchase through a global gold-removal event, the Trainer
  progression source and a time event. Its
  [time helper:17–57](../references/quicktrain/scripts/QuickTrain/quicktrain_time.lua#L17-L57)
  temporarily sets game-time scale to 35,000 and restores it after the target is
  exceeded. It does not invoke native rest. Payment and progression are not
  acknowledged as a single completed operation.

An additional confirmed native capability is keyboard button navigation:
Tab/arrows and Enter/keypad Enter/Space are handled by
[keyboardnavigation.cpp:169–298](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/keyboardnavigation.cpp#L169-L298).
Retaining native buttons can preserve native purchases, but Lua cannot activate
a selected native skill, guarantee retained focus or keep the original dialogue
alive through native completion. A documented progression hook plus UI events
is worth evaluating for native reopening; it is not a verified completion
contract and is not implemented here.

See [QUICKTRAIN_ANALYSIS.md](QUICKTRAIN_ANALYSIS.md) for exact references and
verified author permissions, and [NO_FORK_OPTIONS.md](NO_FORK_OPTIONS.md) for the
architecture comparison. The no-fork constraint remains absolute: the proposal
below is for a future official upstream API, not a custom engine distribution.
The existing prototype and tests remain unchanged by this investigation.

## Smallest complete solution: future official upstream API

No engine fork, patch, invented callable API or runtime compiled dependency ships
here. For gameplay now, disable the replacement and use native Training.

The smallest missing mechanics primitive is native rest/effect processing.
Exposing rest alone would still leave atomicity, trainer settings and completion
to solve. The smallest robust solution for the complete request is an upstream
training service shared by the native window and Lua:

1. **Query** the active trainer's offered IDs, effective caps, actual charge and
   eligibility using native settings/arithmetic. Use a quote token; changed
   prices are rejected/refreshed rather than silently charged.
2. **Commit one session** after rechecking dialogue target/service, validity,
   offer, cap, modified attribute, maximum and funds. Coordinate exactly one
   progression dispatch, gold removal/pool credit, native rest and two hours of
   time advancement. Honor vetoes without charging and specify what is guaranteed
   when arbitrary third-party handlers throw or mutate unrelated state.
3. **Acknowledge completion** with success/failure, request ID and refreshed state
   after effects/time finish, keeping Training open. Duplicate/pending IDs cannot
   mutate twice. Closing/target loss invalidates uncommitted requests; input
   resumes only after acknowledgement.

These are proposed capabilities, **not current OpenMW functions**. Calling the
existing native selection handler blindly is insufficient: it dispatches skill
progression separately from charging, has no such acknowledgement, and closes
Training and the underlying dialogue on completion.

## Test boundary

22 local tests pass: blocking reasons, price refresh, input deduplication, repeated
requests, gold formatting, selection, Escape and reopening. 5,436 C++ price cases
pass in each Lua runtime; syntax checks pass. Successful purchases, progression
integration, gold transfers and training rest/time are explicitly **BLOCKED**, not
counted as passes. See [TESTING.md](TESTING.md) for disposable-save verification
and the future purchase acceptance gate.
