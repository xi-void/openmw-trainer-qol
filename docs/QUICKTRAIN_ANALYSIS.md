# Quicktrain source analysis

Investigated 2026-11-18. **Investigation only: no TrainerQoL runtime or test
changes, no Quicktrain code reuse, and no in-game purchase verification.**

Quicktrain demonstrates two useful standalone approaches: reopening the original
training window, and implementing purchases in a replacement Lua window. It does
**not** expose a way for a custom UI to invoke a complete native transaction. Its
replacement deliberately skips native rest processing.

## Evidence and version boundary

Quicktrain references below refer to the user-supplied extraction under
`references/quicktrain/`, with one-based source line numbers. The
[author's page][nexus] identifies Quicktrain 1.2; the extracted scripts contain no
version declaration tying their bytes to that release. These hashes identify the
actual files inspected:

| File relative to `references/quicktrain/` | SHA-256 |
| --- | --- |
| `Quicktrain.omwscripts` | `b44a66b442b107c2f5b450d33942db9aa43644f682a8908a7e8ee59f03a2c066` |
| `scripts/QuickTrain/quicktrain.lua` | `d31a4d94e24b218e990c932a7a530e0dca25fe22c73d140c9898c6c4449e20a6` |
| `scripts/QuickTrain/training_window.lua` | `3fba60a903693a19b1e870189455a234bbc761db2ab713c00e8f97d52c19f474` |
| `scripts/QuickTrain/quicktrain_time.lua` | `a452487928119ec78263271af27649f2f9b9c517cd48af41e292fd2300af0a6a` |
| `scripts/QuickTrain/barterhelp.lua` | `c1df80cfbf0a6d19be89c0e2285eb90963a30fe604b78dc581dbd0079581e36c` |

Engine comparisons use official `openmw-0.51.0`, commit
`f4bec41444214a7903bebd178389ca22ca13f646`, Lua API 129. The official
[release listing][release] still identifies 0.51.0 as the latest stable release
at investigation time. Development documentation is not evidence of a 0.51 API.

## License and reuse

No LICENSE/COPYING file or license header was found in the extraction. The
[Nexus permissions section][nexus] supplies author-specific terms: modifications
and improvements may be released with credit to DaisyHasACat; reuploading the
original file elsewhere and conversion to other games are prohibited. Asset use
is permitted, but commercial asset use is prohibited; donation points are allowed.
These are not an MIT/GPL-style blanket software license.

This report analyzes behavior without copying implementation into TrainerQoL.
Future reuse must retain the applicable permissions and attribution; bundled
reference files should not be treated as freely redistributable project assets.
There is no technical need to reuse Quicktrain's code for the proposed next step.

## Script roles

The [manifest, lines 1–9][manifest], loads both approaches together. The replacement
is conditional, while the reopening script is always loaded.

| Source | Role and exact references |
| --- | --- |
| [quicktrain.lua][main] | Watches Training mode, waits and checks a sound, then reopens Training: lines 7–26. Exposes cancellation flag: 29–33. |
| [training_window.lua][window] | Replacement registration: 451–463; UI construction: 283–449; custom purchase: 110–148; input: 477–542. |
| [quicktrain_time.lua][time] | Global time-scale workaround: 17–57; event registration: 73–75. |
| [barterhelp.lua][barter] | Reimplements fatigue/barter/training-price calculations: 10–19, 101–137. |
| [training_log.lua][log] | Supplies top-three trainer skills to the replacement: 14–16, 62–99. |
| [training_log_global.lua][global] | Removes player gold: 33–37. Also creates the trainer-log book: 16–30. |
| [qt_settings.lua][settings] | Replacement enabled by default: 34–40; API-revision check: 10–18. |

`barterhelp.lua` is required by the player script rather than separately listed
in the manifest. Faction-bank support is optional (`training_window.lua:132–137,
292–294`), not a mandatory external runtime dependency.

## Path 1: native window with automatic reopening

With replacement disabled at script initialization, Quicktrain never registers a
replacement Training window. The player uses the original native buttons, which
call `TrainingWindow::onTrainingSelected`. Native code checks money, trainer skill
and governing attribute, queues progression, removes gold, credits the trainer's
barter pool, and starts its progress sequence. On completion it performs native
rest, advances two hours, and closes Training and the underlying dialogue.
See [trainingwindow.cpp:163–229][native-purchase].

Quicktrain's contribution is the following sequence, from
[quicktrain.lua:5–25][main]:

1. On entry to Training, capture `data.arg`, the trainer reference.
2. Schedule a simulation timer for 0.2 seconds.
3. If `skillraise` is playing, schedule another 0.5-second simulation timer.
4. Unless `skipNext` is set, reopen with `I.UI.setMode('Training', {target = arg})`
   if there is no active UI mode and the same sound is still playing.

These timers do not amount to a purchase API. Simulation timers are processed only
when the world is unpaused; see [luamanagerimp.cpp:251–258][timers]. That explains
why a timer scheduled on entry can run after training closes the menus. The sound
is normally emitted by the default skill progression handler, including for
non-training skill increases: [playerskillhandlers.lua:96–115][progress].

This is a practical convenience heuristic, with limitations:

- Silence, sound replacement/duration, another source of `skillraise`, pauses and
  other menus can affect reopening. The sound supplies no trainer, skill, price
  or completion result.
- The mode actually closes and later reopens. There is a period in game mode;
  this is not a continuously open training interface.
- `setMode` replaces the stack, so the reopened Training mode has no preserved
  Dialogue beneath it. Escape therefore cannot simply reveal the old dialogue.
  See [ui.lua:60–71, 209–217][ui-set].
- Native skill buttons are destroyed and rebuilt on `setPtr`; Lua has no public
  handle for selecting the same native skill afterward. See
  [trainingwindow.cpp:107–147][native-buttons].

Quicktrain uses documented APIs here, but its evidence for transaction completion
is fragile. TrainerQoL should not adopt the timer/sound test as a reliable contract.

## Path 2: replacement UI and Lua purchases

When enabled, [training_window.lua:451–463][window] calls
`I.UI.registerWindow('Training', ...)`. This disables the original window; it
does not wrap its purchase callback. In OpenMW, [ui.lua:19–29][ui-register]
stores replacement callbacks and disables the built-in window.

Quicktrain caches the last non-nil UI target (`training_window.lua:467–470`) and
uses that cached actor in the show callback (`456`), rather than consuming the
callback's target directly. `showWindow` obtains trainer data, builds its snapshot,
and changes the mode to an empty Interface (`283–294`). Its registered hide
callback does nothing (`460–462`).

The actual purchase is entirely in [training_window.lua:110–148][window]:

1. Read cached `skillData` and reject trainer, funds or attribute failures.
2. Start a visual fade.
3. Deduct optional faction-bank funds, or send the `reducePlayerGold` global event.
4. Call `I.SkillProgression.skillLevelUp` with the Trainer source.
5. Send `QT_waitHours` with the number 2.
6. Destroy the custom window and clear the UI mode stack, then play `skillraise`.

The always-loaded reopening script then attempts to open another window. Values
are recalculated when that new window is built. Quicktrain does not keep and
refresh the same visible window after a completed transaction.

### Gold and transaction coordination

[training_log_global.lua:33–37][global] finds a `gold_001` inventory stack and
removes the requested amount only if that stack has enough gold. It returns no
acknowledgement to the player script. No trainer barter-pool credit is performed
by this path, unlike [native lines 200–202][native-purchase].

The player-side affordability check uses a snapshot captured at opening
(`training_window.lua:290–294, 344–354`). Skill progression does not wait for the
global debit to succeed. Consequently an unsuccessful later debit need not undo
the skill increase. Conversely, a progression handler that vetoes an increase
does not cancel the already-requested payment. These are source-derived failure
possibilities, not reproduced in-game results.

There is no transaction identifier or shared in-flight purchase guard in
`clickSkill`. Closing the window prevents later ordinary key handling through
the `trainingWindow` check, but an already-queued mouse callback still calls
`clickSkill` directly (`149–152`). The time helper independently ignores requests
while waiting (`quicktrain_time.lua:18–20`). It therefore does not establish
exactly one debit, one increase and two hours for every overlapping request.

### Skill progression and restrictions

Using the Trainer source is correct for the progression portion. In official
0.51, the default handler increments the skill, level progress, governing-attribute
and specialization counters, and retains fractional skill XP for training. It
also permits other progression handlers to intervene. See
[playerskillhandlers.lua:70–115][progress] and
[skillhandlers.lua:76–83, 124–142][skill-interface]. It does **not** perform payment,
trainer eligibility or rest, and returns no transaction success value.

Quicktrain's surrounding restrictions differ from native behavior:

| Mechanic | Extracted Quicktrain replacement | Official 0.51 comparison |
| --- | --- | --- |
| Offered skills and trainer cap | Live **base** skills, ties in skill-record order; `training_log.lua:14–16, 62–99`, `training_window.lua:309` | Base or modified according to engine setting; [trainingwindow.cpp:76–104, 231–235][native-offers]. |
| Governing attribute | Player **base** attribute; `training_window.lua:312–313` | **Modified** attribute; [native lines 186–191][native-purchase]. Fortification/drain can change the outcome. |
| Maximum skill | Displays “Skill Maxed” at 100; `training_window.lua:364–365` | No corresponding explicit maximum guard in Quicktrain's `clickSkill`. Default progression rejects a positive increase at 100; payment is not linked to that result. |
| Current eligibility | Cached at opening; `training_window.lua:111–123, 344–354` | Native purchase rereads funds and restrictions when clicked. |
| Service access | Initial normal dialogue entry; optional T shortcut checks Training flag, known trainer and expulsion; `training_window.lua:504–541` | Native dialogue performs service-refusal checks before opening; [dialogue.cpp:443–462][dialogue]. The shortcut/reopen is not a repeat of those checks. |

There is no five-sessions-per-level limit in either Quicktrain purchase path.
New NPC trainers are discovered from actual actors/records, not a hardcoded list.
This supports content-added trainers in principle, including Tamriel Rebuilt,
but does not establish complete compatibility with its dialogue conditions,
modified stats or every leveling mod.

### Prices

[barterhelp.lua:101–137][barter] reimplements the merchant equation using derived
disposition, modified Mercantile/Luck/Personality, fatigue and GMSTs. The active
path calls `types.NPC.getDisposition(npc, self)` (`105`). The longer local
`getDerivedDisposition` function (`21–100`) is **unused**, so its additional
modifiers must not be mistaken for the calculation actually applied.

There is no native quote call. In particular, the commented
`types.NPC.barterOffer` at line 135 is not an available API or executable code.
The native formula is in [mechanicsmanagerimp.cpp:574–600][native-price].

Exact parity is not established: Quicktrain does not reproduce binary32
intermediate rounding or the initial integer conversion, and clamps the base
price to at least one. Native purchase can charge zero at base skill zero,
whereas native display also applies that preliminary minimum. Compare
`barterhelp.lua:127–136` with [trainingwindow.cpp:118–121][native-buttons] and
[172–174][native-purchase]. TrainerQoL's existing source-derived pricing work
should not be replaced with this helper.

### Two hours and native rest

The actual event sends only a number, so the unused `simTime` argument is nil.
[quicktrain_time.lua:17–32][time] records a target game time, saves the previous
game-time scale and sets that scale to **35,000**. Its `onUpdate` checks whether
game time is **greater than** the target and restores the scale (`34–57`).
It also stops waiting on save (`66–71`). This is frame-sampled accelerated clock
time, which can overshoot the target. The unused branch changes simulation-time
scale instead; neither branch calls native training/rest.

At an ordinary simulation scale, 7,200 game seconds at scale 35,000 take about
0.206 simulation seconds before frame quantization. Native training instead
processes resting effects for two hours converted using the original game-time
scale: at scale 30, that effect duration is 240 seconds. Fatigue restoration and
effect expiry/damage on managed actors are separately handled by
[Actors::rest, actors.cpp:1876–1918][rest]. Advancing the clock quickly cannot
substitute for this step. Accelerating simulation instead would run general
simulation/AI/physics, not the controlled native rest operation.

The [author's description][nexus] explicitly confirms that the replacement skips
engine rest-based time passing. OpenMW 0.51 now offers
[`world.advanceTime(hours)`][world-doc], which is a better clock-advancement
primitive, but its documentation excludes regeneration. It does not solve the
missing rest/effect step either. See [TRAINING_BACKEND.md](TRAINING_BACKEND.md).

## Official-build and keyboard feasibility

The relevant UI, inventory, progression, timer and time-scale calls exist in the
official 0.51 API. Nothing in these paths requires a modified engine or MWSE.
This is an **API/source compatibility finding**, not an in-game certification
of this extraction. The [MOMW listing][momw] also reports OpenMW compatibility,
but that listing cannot establish vanilla mechanical parity.

The custom window maps 1/2/3 and controller A/X/Y to the same `clickSkill`
function (`training_window.lua:477–535`); mouse clicks call it too (`149–152,
200–203`). It does not implement Up/Down selection plus Enter/E. Those controls
could be implemented in TrainerQoL's own Lua UI, along with release-based input
deduplication and a pending-transaction guard. That would change the input and
window lifecycle, not turn Quicktrain's purchase into a native transaction.

With the native window retained, OpenMW itself supports Tab/arrows to focus
buttons and Enter/keypad Enter/Space to activate, suppressing activation-key
autorepeat: [keyboardnavigation.cpp:169–220, 286–298][keyboard]. No native E-to-buy
binding or public Lua native-button activation method was found.

**Finding:** Quicktrain is a practical example of reduced menu friction on stock
OpenMW. Its custom-purchase path cannot satisfy TrainerQoL's complete preservation
requirements, and its native-reopen path cannot preserve the current custom UI,
selected native skill and original dialogue stack. Architectural choices and a
bounded next investigation are in [NO_FORK_OPTIONS.md](NO_FORK_OPTIONS.md).

[nexus]: https://www.nexusmods.com/morrowind/mods/53771?tab=description
[momw]: https://modding-openmw.com/mods/quicktrain/
[release]: https://github.com/OpenMW/openmw/releases/tag/openmw-0.51.0
[manifest]: ../references/quicktrain/Quicktrain.omwscripts#L1-L9
[main]: ../references/quicktrain/scripts/QuickTrain/quicktrain.lua#L1-L38
[window]: ../references/quicktrain/scripts/QuickTrain/training_window.lua
[time]: ../references/quicktrain/scripts/QuickTrain/quicktrain_time.lua#L17-L75
[barter]: ../references/quicktrain/scripts/QuickTrain/barterhelp.lua
[log]: ../references/quicktrain/scripts/QuickTrain/training_log.lua#L14-L99
[global]: ../references/quicktrain/scripts/QuickTrain/training_log_global.lua#L33-L37
[settings]: ../references/quicktrain/scripts/QuickTrain/qt_settings.lua#L10-L40
[native-purchase]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/trainingwindow.cpp#L163-L235
[native-offers]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/trainingwindow.cpp#L76-L104
[native-buttons]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/trainingwindow.cpp#L107-L147
[native-price]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwmechanics/mechanicsmanagerimp.cpp#L574-L600
[dialogue]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/dialogue.cpp#L443-L462
[ui-register]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data/scripts/omw/ui.lua#L19-L29
[ui-set]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data/scripts/omw/ui.lua#L60-L99
[timers]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwlua/luamanagerimp.cpp#L251-L258
[progress]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data-mw/scripts/omw/playerskillhandlers.lua#L70-L115
[skill-interface]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/files/data/scripts/omw/skillhandlers.lua#L76-L142
[rest]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwmechanics/actors.cpp#L1876-L1918
[world-doc]: https://openmw.readthedocs.io/en/openmw-0.51.0/reference/lua-scripting/openmw_world.html
[keyboard]: https://github.com/OpenMW/openmw/blob/f4bec41444214a7903bebd178389ca22ca13f646/apps/openmw/mwgui/keyboardnavigation.cpp#L169-L298
