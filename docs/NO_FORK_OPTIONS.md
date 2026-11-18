# TrainerQoL without an engine fork

Investigated 2026-11-18 against official OpenMW 0.51.0, commit
`f4bec41444214a7903bebd178389ca22ca13f646`, Lua API 129 / UI interface 3.
This is the latest stable release identified by the [official release listing][release]
at investigation time. No conclusion here assumes a future development API.

**The full Milestone 2 workflow remains blocked on this release.** Standalone Lua
can provide the custom UI and most individual mechanical operations, or retain
native purchases in the original window. It cannot connect the custom purchase
controls to a public native training transaction with native rest processing.
Quicktrain demonstrates useful compromises, not that missing connection.

The project will not ship an engine fork, modified binary, MWSE component or
third-party runtime. No implementation changes were made during this investigation.

## Architecture comparison

| Approach | Feasibility on official 0.51 | Gameplay correctness | Maintenance burden | Compatibility | Implementation complexity |
| --- | --- | --- | --- | --- | --- |
| **A. Pure Lua purchase backend** | UI, debit, progression and clock advancement possible; full requested parity blocked | Native progression can be reused. Pricing/restrictions must be reproduced; native rest and a coordinated result are missing | High: maintain equations, settings policy, validation and cross-script coordination | Content-added NPCs are discoverable. Effects, leveling overrides and engine-setting differences remain risks | High for a safe reduced implementation; no complete solution confirmed |
| **B. Custom UI driving native purchases** | Blocked: no public quote/commit or native-button invocation | Would preserve engine behavior if an upstream service existed; no usable implementation now | Low mechanical maintenance in principle, unavailable on target | Would avoid duplicated mechanics; proposed upstream API needs to respect progression handlers | Cannot implement the required bridge in supported standalone Lua |
| **C. Native-window enhancement** | Native purchases and keyboard navigation already work; mode reopening is public | Preserves native purchase/rest behavior and native quirks. Automatic reopening still needs validation | Low for native controls/informational additions; moderate for a carefully bounded repeat feature | Best mechanical compatibility with content mods. Other UI/leveling mods can affect lifecycle observations | Low for informational additions; moderate/uncertain for reliable automatic repetition |

Recommendation: keep the current custom prototype intact. If a reduced feature
set is acceptable, explore C in an optional native mode. Do not ship A as
vanilla-equivalent, or pretend B exists by using hidden engine functions.

## A. Pure Lua implementation

The available building blocks are substantial:

| Operation | Public capability | Remaining work or limitation |
| --- | --- | --- |
| Read trainer and offers | Training target, NPC service record, live skill stats, skill records | Reproduce native top-three ranking. Effective trainer skills depend on a non-exposed engine setting. |
| Calculate a price | GMSTs, actor stats, `NPC.getDisposition` | No native quote. Reproduce integer conversions, binary32 arithmetic and selection-charge behavior; existing TrainerQoL code already does this. |
| Remove money | Global `GameObject:remove(count)` on inventory stacks | Revalidate and coordinate debit with other operations. |
| Credit trainer | `Actor.getBarterGold` / `setBarterGold` | Available in 0.51; Quicktrain's replacement omits the credit. |
| Progress skill/character | `I.SkillProgression.skillLevelUp(id, 'trainer')` | Reuses progression handlers, including multipliers. No transaction success return; a handler can veto. |
| Advance the calendar | Global `world.advanceTime(2)` | Handles time/weather/AI, not the separate native rest step. |
| Process training rest | No public `MechanicsManager::rest(2, false)` equivalent found | Missing timed magic-effect processing and fatigue restoration across managed actors. |
| Keep custom UI open | Lua window lifecycle, mode stack, keyboard/widget events | Supported. An actual backend must hold its input lock until completion. |

Public declarations: [types.lua:25–36, 1060–1064][types],
[core.lua:271–276][remove], [SkillProgression interface][skill-doc],
[world.advanceTime documentation][world-doc], and [UI interface][ui-doc].
Source-derived pricing, progression and the missing rest step are detailed in
[TRAINING_BACKEND.md](TRAINING_BACKEND.md).

Quicktrain makes the basic custom purchase work by separating payment, progression
and accelerated clock time. Its base-only trainer/attribute checks, omitted
merchant credit and lack of payment acknowledgement are fixable Lua design
issues. They are distinct from the absent native rest primitive. See
[QUICKTRAIN_ANALYSIS.md](QUICKTRAIN_ANALYSIS.md) for exact file/line evidence.

Neither increasing game-time scale nor switching to `world.advanceTime` supplies
native rest. Removing spells or refilling player fatigue is also incomplete:
native [Actors::rest:1876–1918][rest] processes managed actors and their effects;
[`durationLeft` is read-only, magicbindings.cpp:315–324][duration]. Running general
simulation faster changes AI/physics and other scripts, and is not an equivalent
training operation.

A custom backend could be a viable **different gameplay policy** with explicit
limitations, but accepting those changes would revise the requirements. It would
not complete Milestone 2 as currently specified. No such policy change is assumed.

## B. Hybrid custom UI and native purchases

### What replacing Training actually does

`I.UI.registerWindow('Training', show, hide)` replaces presentation by disabling
the native window. It provides visibility callbacks, not the native window
object or its purchase functions. See [ui.lua:19–29][ui-register]. Native skill
buttons bind directly to the C++ selection handler:
[trainingwindow.cpp:123–130][buttons].

Keeping a hidden native window allocated does not help. The documented
[`openmw.ui` API][ui-api] exposes Lua elements, not the native MyGUI widget tree,
selected skill, click callback or a training transaction. An informational Lua
overlay alongside an unreplaced native window is possible, but the player must
still interact with the native buttons. Placing those buttons underneath custom
rows or sending synthetic key/mouse sequences would depend on focus, layout and
timing and is excluded by the architectural constraints.

There is also no public unregister/restore-native operation in UI interface 3.
An optional native mode must skip replacement registration when scripts initialize;
switching configurations requires reloading scripts/the game. Calling private
`ui._...` helpers is not an acceptable restoration mechanism.

### Opening a mode is not purchasing

`I.UI.addMode('Training', {target = trainer})` or `setMode` can open the service.
Neither accepts a skill or initiates a purchase. The underlying operation updates
the mode stack and calls `setPtr`, which constructs the native options. See
[ui.lua:60–99][ui-modes], [uibindings.cpp:251–274][ui-binding], and
[windowmanagerimp.cpp:1398–1437][push].

`input.activateTrigger('Activate')` is not a native GUI accept command. The
installed official action-binding script registers Activate as an input
notification, explicitly among actions/triggers unused by built-in scripts;
it forwards input into the Lua trigger, not from Lua into a MyGUI click.
See [actionbindings.lua:26–61][actions]. There is no Training purchase trigger in
that API. [KeyboardManager:47–64][input-order] also lets native UI consume keys
before Lua receives them. Lua cannot assume it observes every native Enter press.

### Native completion and progression are separate

The selection handler queues skill progression, debits/credits gold and starts
the native time sequence. Completion later runs rest/time and closes the modes.
See [trainingwindow.cpp:194–228][purchase]. A
`SkillProgression.addSkillLevelUpHandler` callback can observe source `trainer`,
but that is a progression notification, not a committed-session result. The
engine enqueues it through [luamanagerimp.cpp:574–577][queue]. It carries neither
trainer nor payment/rest status, can also originate in another Lua mod, and can
be affected by progression-handler veto/order.

Calling `skillLevelUp` again after a native purchase would award a second increase;
it cannot serve as a way to finish or acknowledge the native transaction.

**Result:** custom presentation plus hidden native purchases is unavailable through
confirmed public 0.51 APIs. A visible native purchase window is a possible
handoff, but sacrifices the requested single-window purchase workflow.

## C. Native-window enhancement

Keeping native Training gives actual engine pricing, caps, gold transfer,
progression dispatch, two-hour rest/effect processing and calendar advancement.
It also preserves native behavior where that behavior falls short of TrainerQoL's
stronger rejection requirements: for example, native selection does not obtain a
success result from progression before charging. A leveling mod veto, or a capped
skill with sufficiently boosted trainer/attribute values, cannot be advertised as
an atomic rejected transaction. See [trainingwindow.cpp:172–207][purchase] and
[playerskillhandlers.lua:70–78][default-progress].

### Controls and presentation that can be retained

OpenMW already implements Tab/Shift-Tab and arrow navigation, with
Enter/keypad Enter/Space activating the focused button. Activation-key autorepeat
is suppressed. If no button has focus, Tab can establish it; arrows alone do not
always establish focus. This follows [keyboardnavigation.cpp:169–220, 286–298][keyboard].
Mouse purchase and cancellation remain native.

A future companion panel could display TrainerQoL's read-only information without
replacing Training, but it must leave native purchase buttons visible and usable.
It cannot synchronize a custom selected row with native focus through a public
API. The current fixed custom layout cannot remain the sole functional purchase
surface. The following expectations would have to change:

- Buy using the focused native button, rather than the custom row or E.
- Accept native window layout and its progress/closing sequence.
- Do not promise retention of the selected skill after reopening. Native `setPtr`
  destroys and recreates skill buttons, and keyboard focus records are cleared
  when their widget is destroyed; see [trainingwindow.cpp:107–147][buttons] and
  [keyboardnavigation.cpp:63–93][focus]. Controller focus also resets to zero.
- Escape returns to dialogue when Training was pushed on the existing Dialogue
  stack. After a successful native purchase that dialogue has been closed;
  reopening Training alone does not restore it.

### Can repeated native purchases avoid manual dialogue reopening?

**Mode reopening is possible; a robust automatic-repeat contract is not exposed.**
Quicktrain demonstrates the first point with `setMode` and a sound/timer
heuristic. Do not confuse that with a native keep-open option. The normal native
completion explicitly removes Training and exits the underlying mode
([trainingwindow.cpp:218–228][purchase]); Lua has no documented cancellation of
that close sequence.

A more promising investigation than sound detection would observe documented
`UiModeChanged` events and a non-mutating `addSkillLevelUpHandler` with source
Trainer. Record the actor only on a legitimate training entry; associate one
progression attempt with that session; wait for the native close sequence before
considering reopening; inspect current actor/mode/skill/gold/game-time state.
Use a one-use session marker, not a timer or a synthetic input sequence.

This is a **candidate experiment, not a verified implementation**. The public
events are documented in [events.rst:173–184][events] and
[skillhandlers.lua:124–142][hooks]. The source shows that rest and time precede
the native closing sequence, but neither event is documented as a training
completion acknowledgement. Ordinary cancellation, another mod's Trainer-source
increase, delayed progression handling, menu interruptions, target loss and save
reload must not be misidentified as completed sessions.

Reopening also bypasses dialogue's normal service selection/refusal checks; the
native click performs those in [dialogue.cpp:443–462][dialogue]. A remembered
service flag is not proof of ongoing permission after two hours or scripted
changes. Native completion ends the conversation; opening Dialogue again can
have its own side effects. Do not quietly rebuild the dialogue stack and claim
the original conversation was preserved.

Under the current strict requirement against fragile sequencing, automatic
native repetition is therefore **not yet a reliable deliverable**. Native manual
purchases are the confirmed fallback. A reduced repeat feature should only be
accepted with a defined compatibility boundary and disposable-save evidence.

## Direct answers and next step

1. **Can Milestone 2 be completed with official builds?** Not in full on official
   0.51.0 with all stated preservation and custom-UI requirements. Basic custom
   purchases or native-window convenience are possible with reduced scope. This
   is a version-specific finding, not a claim about all future official releases.
2. **Does Quicktrain demonstrate a practical solution?** Yes for reduced menu
   friction. Its native path reopens after heuristic detection; its custom path
   implements payment/progression and skips native rest. Neither establishes the
   complete TrainerQoL contract.
3. **Can our custom UI remain intact?** Yes as the existing prototype or as the
   presentation for a deliberately changed Lua gameplay policy. It cannot be the
   sole purchase interface backed by native transactions on 0.51. Native mode
   would be an optional separate path, with native buttons visible.
4. **What is inaccessible through public Lua?** A native training quote/commit,
   activation/focus of a chosen native training button, a dedicated transaction
   result/keep-open control, and the native rest/effect fast-forward primitive.
   The trainer base-versus-modified setting also lacks a public getter. Gold,
   skill progression and calendar advancement individually are accessible.
5. **Smallest reliable next implementation step?** After choosing the reduced
   scope, add an opt-in **native observation mode** that skips window replacement
   and logs legitimate Training entry, Trainer-source progression, mode exits
   and observed before/after state. Leave all purchases to native controls.
   Establish event ordering and native keyboard behavior in a disposable save
   before attempting an event-driven reopen. Do not implement purchases, time
   acceleration or sound-based detection in that step.

For that later experiment, verify an ordinary session and repeated sessions,
insufficient funds, trainer/attribute/maximum limits, fortified/drained stats,
midnight crossing, active timed effects and fatigue, cancel without buying,
Escape after a purchase, another UI opening, trainer loss, reopening, and a
content-mod trainer. Capture gold including the trainer's barter pool, skill and
level/attribute progress, game time and effect durations. Include a progression
veto and a competing UI mod before promising broader compatibility. The existing
[manual verification guide](TESTING.md) supplies state-inspection commands.

The closest confirmed alternative now is **native Training with its existing
keyboard/mouse controls**, optionally accompanied later by read-only information.
The closest potential repetition improvement is a bounded event-driven reopen of
that native window, with the limitations above; it is not full Milestone 2.

If the original workflow remains mandatory, the smallest robust long-term route
is an **upstream public training service in an official release**: query real
offers/prices/eligibility, request one validated session, perform native
rest/time/progression/payment, and report completion without closing the custom
UI. The proposed contract in [TRAINING_BACKEND.md](TRAINING_BACKEND.md) is a future
upstream proposal, not an available API or a plan to maintain a fork. Rest alone
would help A but would not provide the native transaction bridge or success
coordination. No engine work or upstream submission is performed here.

[release]: https://github.com/OpenMW/openmw/releases/tag/openmw-0.51.0
[types]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/lua_api/openmw/types.lua
[remove]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/lua_api/openmw/core.lua#L271-L276
[skill-doc]: https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/interface_skill_progression.html
[world-doc]: https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/openmw_world.html
[ui-doc]: https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/interface_ui.html
[ui-api]: https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/openmw_ui.html
[ui-register]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data/scripts/omw/ui.lua#L19-L29
[ui-modes]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data/scripts/omw/ui.lua#L60-L99
[ui-binding]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/uibindings.cpp#L251-L274
[push]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/windowmanagerimp.cpp#L1398-L1437
[actions]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data/scripts/omw/input/actionbindings.lua#L26-L61
[input-order]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwinput/keyboardmanager.cpp#L47-L64
[queue]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/luamanagerimp.cpp#L574-L577
[purchase]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/trainingwindow.cpp#L163-L235
[buttons]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/trainingwindow.cpp#L107-L147
[default-progress]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data-mw/scripts/omw/playerskillhandlers.lua#L70-L78
[rest]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwmechanics/actors.cpp#L1876-L1918
[duration]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/magicbindings.cpp#L315-L324
[keyboard]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/keyboardnavigation.cpp#L169-L298
[focus]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/keyboardnavigation.cpp#L63-L93
[events]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/docs/source/reference/lua-scripting/events.rst#L173-L184
[hooks]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data/scripts/omw/skillhandlers.lua#L124-L142
[dialogue]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/dialogue.cpp#L443-L462
