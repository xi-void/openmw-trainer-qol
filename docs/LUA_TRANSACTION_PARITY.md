# Lua training transaction parity

TrainerQoL v0.1.2 runs on OpenMW 0.51.0 (Lua API 129) and 0.52.0 (167).
The original implementation references below use the 0.51.0 source.

| Mechanic | TrainerQoL behavior |
| --- | --- |
| Service entry | Normal dialogue checks whether an NPC offers or refuses Training. TrainerQoL uses that window's target and checks validity, NPC type, Training service and death before payment and progression. |
| Offered skills and cap | Reads live skills and reproduces the engine's ordered top three. Set `trainerSkillBasis` to match the engine where auto detection is ambiguous. |
| Attribute restriction | Compares player base skill to the modified governing attribute, matching native Training. |
| Maximum skill | Rejects an increase beyond 100 up front, including fractional overshoot. This prevents payment when default progression would reject a capped skill. |
| Price and payment | Uses the verified source-derived selection-charge formula and current disposition, barter stats, fatigue and GMSTs. Debits player gold and credits the trainer's barter pool by the same amount. The native display can show a nonzero quote where its actual charge is zero. |
| Progression | Dispatches the same Trainer source as native Training, once. Default handlers apply a one-point gain and level/attribute/specialization progress. They retain stored XP, so its displayed fraction can fall. |
| Interaction | Refreshes the custom window after purchase and keeps the skill selected if still offered. Escape removes Training and leaves the original dialogue. No per-level session limit. |
| Time and effects | Two hours by default, instant when disabled. Both settings omit native rest and its regeneration and timed effect processing. |

[Native training workflow and duration](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/trainingwindow.cpp#L163-L235) ·
[Default progression handler](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data-mw/scripts/omw/playerskillhandlers.lua#L38-L116) ·
[Pricing details](TRAINING_BACKEND.md#price-calculation)

## OpenMW 0.52 audit

The 0.52.0 Lua declarations, bundled scripts and engine bindings were compared
with 0.51.0. No call signature or transaction formula used here needed a
version-specific replacement. [In-game results](TESTING.md#v012-verification)

| Area | Finding for API 167 |
| --- | --- |
| [UI interface](https://openmw.readthedocs.io/en/openmw-0.52.0/reference/lua-scripting/interface_ui.html) and MWUI | The bundled UI v3, MWUI templates and mode notification still support the Training window ID, target, show/hide callbacks, mode stack and return to dialogue. Registration disables the native window, so the player waits for global readiness when purchases are on. |
| [Widgets](https://openmw.readthedocs.io/en/openmw-0.52.0/reference/lua-scripting/openmw_ui.html) and [input](https://openmw.readthedocs.io/en/openmw-0.52.0/reference/lua-scripting/openmw_input.html) | The Windows layer, vector2 sizes, alignments, text, image, flex, widget and container layouts, content, textures, element creation/update/destruction and showMessage remain available. The arrow textures, async callbacks, click and key events, key codes, modifier flags and held-key reads are unchanged. |
| [Core](https://openmw.readthedocs.io/en/openmw-0.52.0/reference/lua-scripting/openmw_core.html) and [types](https://openmw.readthedocs.io/en/openmw-0.52.0/reference/lua-scripting/openmw_types.html) | Object identity, validity, enabled state, records, Training service, death, disposition, skill and attribute lookups, fatigue and GMST inputs are available in both contexts. The engine now uses record IDs internally for governing attributes. The mod already uses those IDs. |
| [Pricing](https://github.com/OpenMW/openmw/blob/openmw-0.52.0/apps/openmw/mwgui/trainingwindow.cpp) and [barter](https://github.com/OpenMW/openmw/blob/openmw-0.52.0/apps/openmw/mwmechanics/mechanicsmanagerimp.cpp) | Skill ranking, selection charge, attribute and trainer caps, fatigue and barter arithmetic are unchanged. Prices remain source-derived. |
| [SkillProgression](https://openmw.readthedocs.io/en/openmw-0.52.0/reference/lua-scripting/interface_skill_progression.html) and [stat bindings](https://github.com/OpenMW/openmw/blob/openmw-0.52.0/apps/openmw/mwlua/stats.cpp) | The bundled v2 interface and Morrowind handler still accept the Trainer source. Skill base, XP fraction, level progress and both counter groups retain deferred writes. The [XP requirement](https://github.com/OpenMW/openmw/blob/openmw-0.52.0/apps/openmw/mwmechanics/npcstats.cpp) remains proportional to base + 1 for a fixed class and skill. |
| [Inventory](https://github.com/OpenMW/openmw/blob/openmw-0.52.0/apps/openmw/mwlua/objectbindings.cpp), [actor gold](https://github.com/OpenMW/openmw/blob/openmw-0.52.0/apps/openmw/mwlua/types/actor.cpp) and [world](https://openmw.readthedocs.io/en/openmw-0.52.0/reference/lua-scripting/openmw_world.html) | Counting, locating and removing stacks, getting and setting barter gold, creating and moving refund gold, and advancing time still work. The time argument is in hours and core clock readings are in seconds. Clock sampling is advisory. |
| [Events and lifecycle](https://openmw.readthedocs.io/en/openmw-0.52.0/reference/lua-scripting/engine_handlers.html) | Global and player events still pass object references via self.object and world.players. Save/load handlers retain the same data. onPlayerAdded runs on new games and loads, when global inventory and object methods can be checked without moving gold. |

The startup checks establish availability. They cannot establish that a future
engine applies writes in the same order. The same quote, balance, one-level,
XP, counter, refund and replay checks run on every accepted revision.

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
The release checks covered one Tamriel Rebuilt trainer and a controlled veto.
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
