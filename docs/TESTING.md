# Testing Milestone 2 groundwork

## Validation status

- Investigation: OpenMW 0.51.0 release source and official versioned API docs.
- Local checks: **22 tests passed under Lua 5.1 and LuaJIT**; all runtime and test
  files also passed `luac -p`. See `tests/run.lua` for the contract tests. The
  unsupported-version notice and deliberate data/price-error logs in that run are
  expected test cases.
- Price arithmetic: **5,436 cases matched a C++ float reference in each runtime**
  using `python3 tests/check_pricing.py`. This is not an in-game native-price test.
- The user confirmed the **Milestone 1 replacement window works in-game**.
- Milestone 2 in-game checks: **not run**. No actual purchase is implemented because
  native rest/effect processing is unavailable. The earlier SDL attempt failed
  with no available video device. No disposable save has been modified here.
- Local doubles do not emulate MyGUI, engine action ordering, rendering, native
  dialogue refusal or real content mods. Passing them is not an in-game pass.

## Baseline and installation

1. Use OpenMW 0.51.0 with the normal Morrowind scripts enabled. Disable other
   Training replacements. Keep the same content load order for baseline and
   prototype comparisons.
2. Load a disposable save and find an actual NPC whose dialogue contains Training.
   Any native trainer works; no specific NPC ID or console-created actor is needed.
3. Leave `config.lua` disabled. Open native Training. Record the trainer name,
   three skills in displayed order, costs, gold, and the player's base skill values.
   Do not buy a session. Cancel back to dialogue and save a baseline outside menus.
4. Record your current setting for `trainers training skills based on base skill`
   if you have customized it. It influences both native offers and trainer caps.
5. Follow the [installation steps](../README.md#install-and-enable), enable the
   prototype in `config.lua`, fully restart, and reload the baseline save.

## Basic window and input checks

1. Talk to the same NPC. Check ordinary dialogue topics and other services first;
   they should behave as before. Select Training using the mouse.
2. Expect one window titled `Training - read-only preview`, the correct trainer,
   your gold, and three selectable rows. With unchanged trainer stats, the skill
   order should match the baseline. Valid prices should be ordinary integers and
   match native charges. Gold such as 1234567890 must never become scientific notation.
3. Check each current value against your base skill. A next value is shown only
   when known restrictions and affordability pass. Skill 100 must show `(blocked)`
   and a maximum-level reason, never 101. Purchases remain unavailable even when
   these mechanical checks pass.
4. Press Down repeatedly, then Up. Selection wraps across the three rows. Hold an
   arrow key: this prototype intentionally moves once until release. Click each row
   and verify selection moves and a request refreshes the data/rejection reason.
5. Press Enter, E and keypad Enter separately. Each refreshes prices/gold/reasons
   and leaves the window open with the same skill selected. Hold each key, then
   rapidly alternate them and click the check/refresh control.
   There must be no training animation, skill notification, gold loss or time jump.
6. Close using the mouse. Reopen with the keyboard and hold the key used to select
   Training. That opening key must not trigger a request until released and pressed
   again. Verify arrows/Enter/E both before and after clicking a row.
7. Press Escape once. Expect Training to close and dialogue to remain. Verify it
   does not also select a dialogue topic, open the game menu or close dialogue.
   Native Escape bindings and Lua mode changes need particular attention here.
8. Repeat open/close ten times and switch between two trainers. There must be one
   window, no stale trainer data, and no lingering input handling outside Training.
9. If another mode can be opened over Training, open and close it. The replacement
   should hide while covered and resume the same trainer/selection when Training returns.
   Exit Training completely, then open another trainer: old targets must not persist.
10. Repeat at your usual resolution, UI scale and font size. Note clipping or
    unusable mouse targets. The initial layout has a fixed logical width of 580.

## Price comparison against native training

1. In a disposable save, record a trainer, selected skill, player base level,
   fatigue, gold and native displayed price. Save before buying.
2. Buy exactly one native session with the replacement disabled. Record the
   actual gold difference. Restore the pre-purchase save; do not reuse post-rest
   stats, because restored fatigue can change the next quote.
3. Restart with the replacement enabled and load the identical pre-purchase save.
   The source-derived cost should match the actual native debit. At zero skill,
   native displayed cost can differ from its zero debit; our quote follows debit.
4. Repeat on separate copies with different derived disposition (including
   persuasion), Mercantile, Luck, Personality, player/trainer fatigue, and an
   overridden `iTrainingMod`. Record engine build and all active mods for mismatches.
5. Use `trainerSkillBasis = 'auto'` first. If offers/caps are indeterminate,
   explicitly match the engine setting using `'base'` or `'modified'`, restart and
   repeat. Do not treat a manually mismatched setting as a native-compatible result.

## Confirm no partial transaction

For an exact comparison, use the player Lua console (`luap`) before opening
Training and again after closing it back to dialogue, with gameplay still paused.
Replace `longblade` below with one of that trainer's offered skill IDs. These are
reads only. OpenMW's player Lua console provides `types`, `core`, `self` and
`print`; each line is a separate command.

```lua
print(types.Actor.inventory(self):countOf('gold_001'))
print(types.NPC.stats.skills.longblade(self).base)
print(types.NPC.stats.skills.longblade(self).progress)
print(types.Actor.stats.level(self).progress)
for _, a in ipairs(core.stats.Attribute.records) do print(a.id, types.Actor.stats.level(self).skillIncreasesForAttribute[a.id]) end
for _, s in ipairs({'combat', 'magic', 'stealth'}) do print(s, types.Actor.stats.level(self).skillIncreasesForSpecialization[s]) end
print(core.getGameTime())
```

Repeat the two skill reads for each offered skill. After many Enter/E/click
attempts, all recorded values must match. If gameplay ran between samples, normal
clock advancement is possible; compare while still paused, without buying a
vanilla session or using a skill. The prototype must never produce the native
two-hour training increment.

## Restrictions, unknown data and content compatibility

Use separate test saves with the following conditions. The expected outcome is
always a read-only preview or a clear unavailable message, with no purchase:

| Case | Expected |
| --- | --- |
| Insufficient gold for a positive quote | `Insufficient gold`, no deduction or increase |
| Player base skill at/above trainer skill | Trainer-limit reason; no next-level arrow |
| Player base skill at/above modified governing attribute | Governing-attribute reason; no next-level arrow |
| Fractional skill XP already accumulated | XP unchanged |
| Player skill at 100 (or fractional value whose +1 exceeds 100) | Maximum-level reason; no 101 preview |
| Skill ties on trainer | Same ordered three as native, using skill-record order |
| Autocalculated trainer | Live stats used, same skills as native when rankings agree |
| Trainer skill damage/fortification changes top three | Offers hidden with the base/modified ambiguity notice |
| Base/modified trainer values differ but ordered top three agree | Same offered IDs shown; both values displayed separately |
| Missing/invalid trainer or data read error | Unavailable message; Close remains usable; no stale offer rows |
| NPC without Training or native service refusal | No new service/topic; native dialogue behavior retained |
| Tamriel Rebuilt trainer | Name and skills read from its records; same comparison procedure as vanilla |
| Otherwise valid request with sufficient gold | `backend_unavailable`; no mutations |
| Missing/nonfinite price inputs | Price unavailable, not insufficient gold or a guessed charge |

For setting-sensitive cases, compare against native Training in separate restarts
with each engine setting, then restore the original setting. The prototype never
reads or changes `settings.cfg`. Creating controlled NPC/stat fixtures in the
editor is preferable to changing your ordinary save.

## Disable and report results

1. Quit, set `enabled = false`, restart and reload the baseline. Native Training
   should return, with its normal prices and purchase behavior. Other dialogue
   must still be unaffected.
2. Repeat with the manifest disabled if testing removal. Do not use `reloadlua`
   for the enable/disable acceptance check.
3. Check `openmw.log` in your OpenMW user configuration directory for `TrainerQoL`
   errors or unused UI property warnings. Report engine build, load order, trainer
   record, engine training-skill setting, input sequence and expected/actual result.

Set `debug = true` and restart for opening/rejection diagnostics. One Enter/E
press should log one request, even when the widget and engine both receive it;
holding should not add requests. Release and press again to get another log entry.
Restore `debug = false` afterward. Errors remain logged in both modes.

## Purchase acceptance gate — blocked, not passed

Do not mark Milestone 2 complete from the local tests or the checks above. Once
the [backend boundary](TRAINING_BACKEND.md#smallest-viable-solution-engine-api-proposal)
is resolved, use disposable copies of the same baseline save to compare native
Training and custom Training. The following must pass **in-game**:

| Test | Required result |
| --- | --- |
| One valid purchase | Exactly +1 selected skill, exact quoted gold debit and NPC trading-pool credit |
| Consecutive purchases | Each succeeds once; same selection/window; fresh price, gold and eligibility |
| Insufficient gold | No skill, gold, progression or time change |
| Trainer / modified-attribute / maximum cap | Distinct rejection; no mutation |
| Disposition/stat/GMST price change | Fresh exact charge; stale quote cannot silently charge another amount |
| Major / minor / miscellaneous skill | Same level progress and attribute/specialization counters as native |
| Existing fractional skill XP | Retained as in native trainer progression |
| Time | Exactly 7200 game seconds per purchase while UI remains paused |
| Rest effects | Same fatigue restoration, temporary-effect processing and item recharge as native |
| Repeated/overlapping input | One physical press commits once; deliberate subsequent presses work |
| Progression veto/error | No gold/time charge for a rejected increase; documented handler-failure contract |
| Escape / target loss | Return to dialogue when appropriate; no uncommitted request applies later |
| Close / reopen / another trainer | Fresh state, no stale request or target reuse |
| Mod-added trainer | Same behavior with a disposable Tamriel Rebuilt save |

Record before/after values with the Lua console reads above, plus the trainer's
barter pool using `types.Actor.getBarterGold(selected)` after selecting the NPC in
the console. Compare rest effects using the same pre-purchase save and game time
scale. Document the build, content order and observed values for each row. These
tests are currently **blocked**; no mocked skill increment is counted as a pass.
