# OpenMW Trainer QoL: feasibility

Historical Milestone 1 report. The user subsequently confirmed its replacement
window in-game. The current [Milestone 2 investigation](TRAINING_BACKEND.md)
adds source-derived prices and documents public `world.advanceTime` and the
separate missing native rest/effect operation. Statements below about unavailable
price displays describe the first deliverable.

Investigated on 2026-11-18 for **OpenMW 0.51.0**, before implementing the mod.
Source baseline: official tag `openmw-0.51.0`, commit
[`f4bec41444214a7903bebd178389ca22ca13f646`](https://github.com/OpenMW/openmw/tree/f4bec41444214a7903bebd178389ca22ca13f646).
The [release build definition](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/CMakeLists.txt#L86)
and versioned documentation identify Lua API v129. Findings below concern this
release, not the development branch or MWSE/TES3MP.

The supplied `latest` [overview](https://openmw.readthedocs.io/en/latest/reference/lua-scripting/overview.html),
[UI](https://openmw.readthedocs.io/en/latest/reference/lua-scripting/interface_ui.html),
[SkillProgression](https://openmw.readthedocs.io/en/latest/reference/lua-scripting/interface_skill_progression.html)
and [input](https://openmw.readthedocs.io/en/latest/reference/lua-scripting/openmw_input.html)
pages were also checked. The latest UI page reports **API v166**, confirming that
it is not the 0.51 baseline. No later API is used by the prototype.

## Decision

**A standalone read-only replacement is feasible. The complete requested native
training workflow is blocked by missing public Lua price/transaction bindings.**
Do not implement purchases by writing skill values or calling `skillLevelUp`
alone. This deliverable stops at that boundary: no gold transfers, skill changes,
time advancement, engine patch, or simulated purchases.

| Investigation | 0.51 result | First-deliverable decision |
| --- | --- | --- |
| Override Training | Supported: `I.UI.registerWindow('Training', show, hide)` | Replace only this window when explicitly enabled |
| Identify trainer/service | Show callback receives the mode's actor argument; `UiModeChanged` also carries `arg`; NPC records expose `servicesOffered.Training` | Use the actual actor supplied by dialogue |
| Obtain three skills | No native offer-list accessor; live NPC skill stats and ordered skill records are readable | Derive both possible rankings; show offers only when they agree |
| Obtain native prices | No public binding found for native training quotes or `getBarterOffer` | Display `Unavailable`; do not estimate a price |
| Invoke native transaction | No public binding found for training selection/commit | No purchase handler |
| Keyboard in UI mode | Player key handlers and widget key events exist, with focus/consumption caveats | Event-driven selection, guarded against repeat/duplicate delivery |
| Remain open after purchase | Custom UI can stay visible; native training completion closes Training and the underlying dialogue | Read-only window stays open; actual purchase loop deferred |

## Window and trainer integration

The [UI interface documentation](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/interface_ui.html)
documents `registerWindow`, mode inspection and mode removal. This is
`require('openmw.interfaces').UI.registerWindow`, **not** a function on
`openmw.ui`. The interface only accepts names in its window registry.

Crucially, Training is actually registered in this release:
[`TrainingWindow::getWindowIdForLua`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/trainingwindow.hpp#L34)
returns `Training`.
[`WindowManager`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/windowmanagerimp.cpp#L453)
associates it with `GM_Training` and builds the registry from window IDs.
[`ui.lua`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data/scripts/omw/ui.lua#L19)
disables the engine window, tracks visibility and calls `showFn(arg)` on mode
changes. The callbacks are ordinary functions; widget event callbacks instead
use `openmw.async:callback`.

[`DialogueWindow::onSelectListItem`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/dialogue.cpp#L411)
checks service refusal before pushing Training with `mPtr`. The
[`pushGuiMode` implementation](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/windowmanagerimp.cpp#L1398)
forwards that reference through the Lua mode-change notification. There is no
need to guess the trainer from the crosshair, proximity or an NPC ID list.
The [documented `UiModeChanged` event](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/events.html)
also supplies `oldMode`, `newMode` and `arg`.

The prototype must enter through vanilla dialogue, validate the reference as an
NPC and check its service flag. It must not call `addMode('Training')` on arbitrary
actors: opening a mode directly does not itself perform dialogue's refusal check.
Returning from an intervening mode can supply no actor argument, so an active
session may retain its target until Training leaves the mode stack. Closing must
remove Training only; `setMode()` would discard the dialogue stack as well.

No public unregister/restore-window function exists in UI interface version 3.
Disabling this prototype therefore means skipping registration on a **full game
restart**, or disabling its manifest. Runtime restoration through private
underscore functions is outside this deliverable. Another Training replacement
can override this one according to load order; disable it while testing.

## Skills, caps and modded trainers

[`TrainingWindow::setPtr`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/trainingwindow.cpp#L61)
selects the actor's three highest training skill values. Ties retain skill-store
order. This is calculated from live stats, including autocalculated NPCs; it is
not the NPC class's major-skill list or a fixed trainer database.

The [types API](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/openmw_types.html)
exposes `NPC.record(actor).servicesOffered.Training`,
`NPC.stats.skills[skillId](actor).base` and `.modified`, and player attribute stats.
`core.stats.Skill.records` supplies skill IDs, display names and governing
attributes. Its [record-store binding](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/recordstore.hpp)
uses the engine store's indexed order. Use indexed iteration for deterministic
ties; an unordered `pairs(NPC.stats.skills)` sort is insufficient.

There is a second limitation: native `getSkillForTraining` switches between base
and modified NPC skills using `[Game] trainers training skills based on base
skill`. The [release default](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/settings-default.cfg#L360)
is `false`. No public getter for that engine setting was found. `core.getGMST`
reads content/fallback settings, not arbitrary `settings.cfg` values; script
settings interfaces are not a general engine-settings reader.

The read-only prototype will calculate the ordered top three for **both** bases.
If the IDs and their order agree, it can show that list without assuming the
setting. Otherwise it must report that the offer list is unavailable. Both
trainer values can be displayed, but neither may be called the definitive cap
when they differ. Player base skill plus one is a preview of the requested next
level, not a promise of eligibility. No invalid or incomplete data is replaced
with invented levels or prices.

This approach has no content-specific NPC IDs, so Tamriel Rebuilt and other
content trainers can supply data through the same APIs. Compatibility is a
design property to test, not a claim of completed in-game validation. Custom
training systems that bypass native dialogue or replace Training need separate
integration.

## Prices and the native transaction boundary

The authoritative code is
[`trainingwindow.cpp`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/trainingwindow.cpp).
The displayed base price truncates player base skill multiplied by `iTrainingMod`
to an integer, clamps it to at least one, then calls `getBarterOffer(trainer,
price, true)`. The selection handler recomputes the price without that preliminary
clamp. At zero skill this can make the displayed quote differ from the charge;
do not silently normalize this release-specific behavior in Lua.

[`MechanicsManager::getBarterOffer`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwmechanics/mechanicsmanagerimp.cpp#L574)
uses derived disposition (including temporary dialogue effects), both parties'
Mercantile, Luck, Personality and fatigue terms, plus truncation and bounds.
`NPC.getDisposition` and some inputs are exposed, but they are not a native price
quote. A formula port would duplicate game mechanics and cannot supply the
preferred native transaction.

On selection the engine checks funds, trainer superiority, and player base skill
against the **modified governing attribute** before requesting a skill increase.
It removes player gold, adds it to the NPC's trading gold pool, runs the training
progress/fade, calls `rest(2, false)` and `advanceTime(2)`, and then closes the
Training mode and exits the underlying GUI mode. These are separate operations;
incrementing a Lua stat does not reproduce them.

The inspected public API declarations and relevant bindings expose no training
quote, offer list, selection or completion function/event:

- [UI bindings](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/uibindings.cpp)
- [NPC bindings](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/types/npc.cpp)
  and [actor bindings](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/types/actor.cpp)
- [Core bindings](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/corebindings.cpp)
  and [world bindings](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/worldbindings.cpp)
- [Public package declarations](https://github.com/OpenMW/openmw/tree/f4bec41444214a7903bebd178389ca22ca13f646/files/lua_api/openmw)

Consequently neither a fictional `NPC.train` API nor synthetic clicks on private
MyGUI buttons are acceptable implementation paths.

## SkillProgression is necessary machinery, not a purchase API

The [SkillProgression interface](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/interface_skill_progression.html)
documents `skillLevelUp(skillId, source)` and the `Trainer` source. Its
[`skillhandlers.lua`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data/scripts/omw/skillhandlers.lua#L76)
builds options and dispatches registered handlers. It does not return an atomic
training transaction result or accept a trainer.

The default Morrowind
[`playerskillhandlers.lua`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data-mw/scripts/omw/playerskillhandlers.lua)
applies the skill increase, major/minor level-progress contributions,
attribute-increase counters, specialization counters and notifications. Trainer
increases preserve existing fractional skill progress; usage increases reset it.
Handlers can be overridden or veto an increase. The native window dispatches this
pipeline separately from charging gold, so its current behavior is not a new
guarantee of atomicity across arbitrary progression mods.

Calling `skillLevelUp(id, I.SkillProgression.SKILL_INCREASE_SOURCES.Trainer)` alone
does **not** price training, verify the service/skill/caps/attribute/funds, transfer
gold or pass time. Calling it in addition to a native purchase would award the
increase twice. The prototype calls neither path.

## Input and lifecycle

The [input API](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/openmw_input.html)
defines `KEY.UpArrow`, `DownArrow`, `Enter`, `NP_Enter`, `E`, and `Escape`.
[Player engine handlers](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/engine_handlers.html)
include `onKeyPress`/`onKeyRelease`.
[Widget events](https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/widgets/widget.html)
include `keyPress`, `keyRelease`, and `mouseClick`. Returning from a widget event
controls propagation to parent widgets; it is not a general veto of engine input.

[`KeyboardManager`](https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwinput/keyboardmanager.cpp#L32)
offers presses to MyGUI before sending unconsumed, non-repeat presses to Lua.
Widget presses can repeat. Use one shared key-down guard for both routes, clear it
on release, and ignore keys held when the window opens. Mouse rows select a skill;
Enter/E and a mouse preview control only explain that purchases are unavailable.
Escape is also subject to native GUI exit handling and needs an in-game check for
double-close behavior. Only process input while the replacement is visible and
Training is the current mode. Avoid frame polling.

A future native bridge would also need a pending-request guard and completion
acknowledgement before accepting another purchase. A key-down guard alone does not
make asynchronous gameplay operations atomic. No such operation is implemented
in this prototype.

## Quicktrain reference and licensing

The supplied [Quicktrain listing](https://modding-openmw.com/mods/quicktrain/)
links to [Quicktrain by DaisyHasaCat](https://www.nexusmods.com/morrowind/mods/53771).
The author page returned HTTP 403 during investigation. Searches for its public
GitHub/GitLab source did not locate an attributable source repository or verified
license. Its implementation and license therefore remain unverified. No Quicktrain
code or assets were copied, and its advertised behavior is not evidence of a
native transaction API. If a source archive becomes available, inspect its license
and mechanics before considering reuse. Engine source was inspected as evidence;
it is not bundled in this mod.

## Smallest practical workaround and next boundary

For ordinary gameplay on unmodified 0.51, leave the replacement disabled and use
native Training. That preserves the full engine transaction today. A mod that
reopens Training after a generic skill-up event would still need to distinguish
cancellation, vetoes and completion of native time passage; this report does not
claim that workaround is reliable.

To implement the requested custom purchase loop while retaining native mechanics,
the smallest robust upstream change is to extract the existing training logic into
an engine service shared by the native window and a Lua binding. **Proposed
capabilities, not existing API names:**

1. Query current offers, effective caps, prices and eligibility for the active
   trainer using the engine's settings and barter calculation.
2. Request one validated training transaction on the engine thread, rechecking
   actor/service/skill/funds/restrictions immediately before mutation.
3. Report success/failure after progression and time passage, support retaining
   the Training session, and reject duplicate/pending request IDs.

The bridge must resolve progression-handler veto behavior and the zero-skill
quote discrepancy explicitly. It must not add a five-sessions-per-level limit.
There is no engine modification in this deliverable. A Lua reimplementation would
be a larger alternative with a different compatibility burden, requiring separate
approval of that scope and differential tests against native training.

## Validation scope

Source inspection confirms the APIs above. Local Lua tests can verify the
read-only contract, ordering, ambiguity handling and input/lifecycle logic with
test doubles; they cannot validate MyGUI rendering or actual input dispatch.
The machine has the `openmw 0.51.0-3` package, but an `openmw --version` invocation
failed during SDL initialization because no video device was available. No
in-game success is claimed. See [TESTING.md](TESTING.md) for the manual acceptance
procedure and [README.md](../README.md) for installation and disabling.
