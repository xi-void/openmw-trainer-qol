# Lua training transaction parity

TrainerQoL runs on official OpenMW 0.51.0 (Lua API 129). Purchases are
experimental and opt-in. The references below pin engine behavior to the
release used for the implementation.

| Mechanic | TrainerQoL behavior |
| --- | --- |
| Service entry | Normal dialogue checks whether an NPC offers or refuses Training. TrainerQoL uses that window's target and checks validity, NPC type, Training service and death before payment and progression. |
| Offered skills and cap | Reads live skills and reproduces the engine's ordered top three. Set `trainerSkillBasis` to match the engine where auto detection is ambiguous. |
| Attribute restriction | Compares player base skill to the modified governing attribute, matching native Training. |
| Maximum skill | Rejects an increase beyond 100 up front, including fractional overshoot. This prevents payment when default progression would reject a capped skill. |
| Price and payment | Uses the verified source-derived selection-charge formula and current disposition, barter stats, fatigue and GMSTs. Debits player gold and credits the trainer's barter pool by the same amount. The native display can show a nonzero quote where its actual charge is zero. |
| Progression | Dispatches the same Trainer source as native Training, once. Default handlers apply a one-point gain, level/attribute/specialization progress and retain fractional skill XP. |
| Interaction | Refreshes the custom window after purchase and keeps the skill selected if still offered. Escape removes Training and leaves the original dialogue. No per-level session limit. |
| Time and effects | Instant by default. Optional advancement calls the world API for two hours. Both settings omit native rest and its regeneration and timed effect processing. |

[Native training workflow and duration](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/trainingwindow.cpp#L163-L235) ·
[Default progression handler](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data-mw/scripts/omw/playerskillhandlers.lua#L38-L116) ·
[Pricing details](TRAINING_BACKEND.md#price-calculation)

## Public APIs and contexts

| API | Use and context |
| --- | --- |
| `I.UI.registerWindow`, `I.UI.getMode`, `I.UI.modes`, `I.UI.removeMode` | Player script receives native Training targets, checks the active mode and returns to dialogue. |
| `openmw.ui.create`, element `update` / `destroy`, `openmw.input.KEY` / `isKeyPressed` | Player presentation and input, including a release guard shared by widget and engine key handlers. |
| `GameObject:isValid`, `types.NPC.objectIsInstance` / `record` / `getDisposition`, `types.Actor.isDead`, `types.NPC.stats.skills`, `types.Actor.stats`, `core.stats` / `getGMST` | Player and global scripts read eligibility, price inputs and progression. |
| `types.Actor.inventory(player):countOf('gold_001')` | Read inventory in both contexts. |
| `Inventory:findAll('gold_001')`, `GameObject:remove(count)` | Global script removes the verified charge across stacks. |
| `types.Actor.getBarterGold` / `setBarterGold` | Global script reads and updates the trainer's merchant pool. |
| `I.SkillProgression.skillLevelUp(skillId, I.SkillProgression.SKILL_INCREASE_SOURCES.Trainer)` | Player script dispatches default and modded progression handlers. The API supplies no success result. |
| `types.NPC.stats.skills[skillId](self)`, `types.Actor.stats.level(self)` | Player script writes the captured fields only for best-effort compensation after a failed progression call. |
| `world.createObject('gold_001', amount):moveInto(player)` | Global script refunds a verified debit when a failed purchase can be compensated. |
| `world.advanceTime(2)`, `core.getGameTime()` | Global script queues optional time advancement and checks the elapsed game time. |
| `world.players[1]`, `self.object`, `core.sendGlobalEvent`, `GameObject:sendEvent` | Player/global event exchange carries object references, request IDs and phase results. |
| `onSave`, `onLoad`, `onPlayerAdded` | Game lifecycle handlers preserve request counters and surface a fault from an interrupted purchase. |

[Core and inventory API](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/openmw_core.html) ·
[Actor and NPC API](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/openmw_types.html) ·
[SkillProgression interface](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/interface_skill_progression.html) ·
[UI interface](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/interface_ui.html) ·
[World API](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/openmw_world.html)

## Failure and compatibility limits

Inventory removal adjusts counts immediately and queues container side effects.
Pool, world time and player stat writes also use delayed actions. Player stat reads
can see cached writes before the engine applies them. The backend therefore
verifies payment on a later event batch before dispatching progression, then reads
applied stats globally before reporting completion. The protocol serializes
TrainerQoL purchases. Other scripts can still interleave changes between phases.
[Inventory binding](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/objectbindings.cpp#L443-L509) ·
[Barter gold binding](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/types/actor.cpp#L427-L443) ·
[Player stat cache](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/stats.cpp#L48-L57)

There is no atomic commit. On a known failure, the mod attempts to restore the
selected skill, skill XP, level progress, attribute and specialization counters,
gold and trainer pool. Compensation does not undo messages, sounds, achievements
or arbitrary third-party changes. It avoids overwriting balances that visibly
diverged and stops purchases if it cannot verify recovery. A save or interruption
between phases can retain partial changes. Use a save from before the attempt if
a transaction stalls or reports a payment or progression fault. An optional
clock error leaves verified purchases successful and is reported separately.

Content mod trainers use the same live NPC data, including autocalculated skills.
Tamriel Rebuilt and custom progression handlers still need in-game verification.
Another mod can veto progression, grant something besides a one-point increase,
adjust stats between events, or replace Training. A progression handler that
grants exactly one point but changes its normal bonuses can satisfy the skill
check and give that mod's bonuses. Dialogue refusal remains the native entry
point. Lua does not repeat the full dialogue refusal evaluation during payment.

## Optional time advancement

`advanceTrainingTime = false` leaves the clock and actor resources alone.
When true, a confirmed purchase calls `world.advanceTime(2)` once. That API
advances calendar and weather, fast-forwards AI, and uses the world's normal
time-advance effects including loaded-item recharge. It does not call
`MechanicsManager::rest(2, false)`. Fatigue regeneration and the native rest
pass for active effects, deaths and summons are omitted.

The binding queues the advance in the engine's synchronized action phase.
TrainerQoL samples the clock before queuing the action and in the following
regular Lua event batch. Normal frame ordering applies the action before that
second sample, but the shared clock can also include unpaused time and script
changes between readings. There is no per-action result in the API. TrainerQoL
logs both samples and their delta at debug level, or at warning level when the
delta differs from 7,200 seconds by more than one second. These readings do not
gate verified payment and progression. An immediate API error also appears in
the purchase message. Neither case retries the advance. For a manual comparison,
read the clock while Training keeps the world paused.

[Engine synchronization and clock updates](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/engine.cpp#L226-L265) ·
[Lua event batching](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/luamanagerimp.cpp#L245-L261) ·
[World binding](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/worldbindings.cpp#L74-L82) ·
[Native world advancement](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwworld/worldimp.cpp#L787) ·
[Native rest](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwmechanics/actors.cpp#L1876-L1918)
