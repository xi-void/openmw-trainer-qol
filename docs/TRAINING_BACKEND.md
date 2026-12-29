# Training backend

Purchases use the same protocol on OpenMW 0.51.0 and 0.52.0. The player
registers the purchase window after the global script checks payment and
refund support and sends `TrainerQoL_Ready` on player addition. Preview
registers independently. [API audit](LUA_TRANSACTION_PARITY.md#openmw-052-audit)
[OpenMW release source](https://github.com/OpenMW/openmw/tree/f4bec41444214a7903bebd178389ca22ca13f646)

## Transaction sequence

1. The player script obtains the trainer from the normal Training window entry.
   It revalidates the selected row and requires a fresh deliberate press if its
   displayed skill level or price changes. A request locks input until a result.
2. The global script accepts one request ID at a time, checks the actual player,
   and rereads the trainer, offer, cap, attribute, gold and price before payment.
   It debits the exact count across gold stacks and adds the same amount to the
   trainer's barter pool. A zero-price session skips both writes.
3. A subsequent global event checks both balances after deferred writes. The
   player checks that the same Training session is still open and revalidates
   eligibility and the quote, taking reserved gold into account. It dispatches
   Trainer-source progression once and checks for exactly one level.
4. The global script compares applied progression with the player's acknowledged
   skill, XP, level progress and attribute/specialization counters. It checks
   payment again and optionally requests a two-hour world time advance. After
   sampling the clock on the next event batch, the player refreshes the same
   window and selected skill. The observed clock delta is advisory.
5. Escape returns to dialogue. Closing before the progression call cancels
   it and triggers a refund when payment was already reserved. Closing after
   progression leaves the queued purchase to finish and shows its result
   without reopening Training.

Phase checks and monotonic request IDs prevent duplicate and stale events from
repeating writes. Session state survives temporary UI hide/show while a request
is pending. Saved request counters prevent replay. Loading a save that recorded
an in-flight transaction disables purchases because the engine cannot safely
resume or roll back the whole transaction. Use a pre-purchase save in that case.

## Diagnosing the Estirdalin progression mismatch

The in-game diagnostic trace confirms the failing field was `skillProgress`.
Estirdalin request 46 applied Illusion 10 → 11, level progress 54 → 55,
Personality 2 → 3 and Magic 69 → 70. All cached and applied counters agreed.
Cached XP was 0.68181824684143066 and the applied fraction was
0.62500005960464478, exactly the cached value × 11/12. The old path restored
player gold and the trainer's pool while the skill increase remained applied.
Requests 1–4 on the older save succeeded with a zero XP fraction throughout.
The reference was valid and the same throughout each purchase.

Set `debug = true` and look for
`[TrainerQoL] TRACE` in `openmw.log`. Each line carries the request ID, trainer
reference and record ID when available, trainer validity, skill ID and price.

| Trace stage | Evidence |
| --- | --- |
| `global.before_payment`, `global.payment_observed` | Original progression, player gold, original barter pool, and both applied balances before the grant. |
| `player.pre_grant_cached`, `player.post_grant_cached` | Player-script reads just before and immediately after the grant. The latter can include cached writes. Failed grants log their pre-compensation state and error in `player.failed_grant_cached`. |
| `player.grant_ack` | Whether progression was attempted and acknowledged, why a rejected grant stopped, and the current UI mode. |
| `global.verify_applied` | Engine-side progression, cached acknowledgment, balances and the first field that differs, with both values. On an XP mismatch, the expected value is the fraction for the applied skill level. |
| `global.refund_observed`, `global.result` | Final balances and progression after compensation, whether progression restoration was actually checked, and the result sent to the player. |

OpenMW applies deferred player stat writes during its synchronized update.
Events queued during a Lua event batch are delivered in a subsequent batch.
The global verification already reads the engine-side values in that later
batch. The question is whether the immediate acknowledgment and the later
observation express the same quantity. OpenMW exposes a skill XP fraction
divided by its current requirement. That requirement is proportional to
`(base + 1)` for a fixed skill, class, and settings. When the base rises from
10 to 11, unchanged stored XP predicts a new fraction of approximately the old
fraction × 11/12. Ordinary engine float rounding applies.
[Lua stat binding](https://github.com/OpenMW/openmw/blob/openmw-0.51.0/apps/openmw/mwlua/stats.cpp#L330-L413) ·
[XP requirement](https://github.com/OpenMW/openmw/blob/openmw-0.51.0/apps/openmw/mwmechanics/npcstats.cpp#L170-L209) ·
[Lua event and action phases](https://github.com/OpenMW/openmw/blob/openmw-0.51.0/apps/openmw/mwlua/luamanagerimp.cpp#L245-L261)

OpenMW's legacy `SetIllusion` opcode changes the base and clears its modifier
and damage. Its setter leaves stored skill XP and character counters intact.
Reducing a skill from 100 to 10 can therefore raise the exposed fraction if
the skill has stored XP. The same formula applies to naturally accumulated XP.
The older in-game save had zero XP, so it does not test that case.
[Console opcode](https://github.com/OpenMW/openmw/blob/openmw-0.51.0/apps/openmw/mwscript/statsextensions.cpp#L400-L423) ·
[Base setter](https://github.com/OpenMW/openmw/blob/openmw-0.51.0/apps/openmw/mwmechanics/stat.cpp)

The verifier now converts an unchanged cached fraction to the applied skill
level's denominator and allows only a small relative tolerance for engine
float rounding. Base skill, level progress and counters still have to match
exactly. An unresolved acknowledgment stops further training without refunding
or granting again. Failed grants still qualify for a refund after progression
restoration is verified. Automated tests cover the original Estirdalin values.
The in-game checks used Ajira and a controlled nonzero XP fraction.
[Estirdalin reproduction](TESTING.md#reproduce-the-estirdalin-progression-mismatch)

## Error handling

A declined or throwing progression handler triggers a best-effort restore of
the selected skill, its fractional XP, level progress, and the attribute and
specialization counters. The global script refunds gold and restores the barter
pool when observed balances make that compensation safe. It checks the resulting
state. Unexpected balances, failed compensation and ambiguous results can disable
further purchases for the save. An error from the optional time call is reported
alongside a successful purchase once payment and progression are verified. An
inconclusive clock sample goes to the log. Loading a save clears the old
clock-only lockout while preserving other transaction faults and request IDs.

The APIs apply some writes later and supply no shared commit or rollback.
Arbitrary handler side effects, unrelated mutations and interruptions can
survive compensation. Request/result delivery cannot be retried safely after an
ambiguous failure. Use the prior save if checks report an unresolved state.
[Mechanics parity and API details](LUA_TRANSACTION_PARITY.md)

## Price calculation

`pricing.lua` implements the native selection-charge equations. It is a
**source-derived calculation**. Inputs are reread on every request and reopening.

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

## Offers and restrictions

The model reads actual NPC records and live skills, so content NPCs do not need
a hardcoded trainer list. Ties retain native skill-record order. With
`trainerSkillBasis = 'auto'`, ordered base and modified top-three lists must
agree. An ambiguous cap blocks the affected purchase. Set the option explicitly
to match the engine setting if needed. The governing restriction compares the
player's base skill with their modified attribute. A purchase whose next value
would exceed 100 is rejected before payment.

The Quicktrain comparison and alternatives are recorded separately.
[QUICKTRAIN_ANALYSIS.md](QUICKTRAIN_ANALYSIS.md) · [NO_FORK_OPTIONS.md](NO_FORK_OPTIONS.md)

## Validation

The Lua tests use deferred API doubles. The pricing harness checks the existing
formula against a C++ float reference. See [TESTING.md](TESTING.md) for
in-game results and the disposable-save procedure.
