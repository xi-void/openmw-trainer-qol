# Testing the training window

Run the model, UI and deferred transaction tests from the repository root.
Each Lua command runs the suite for API 129 and 167. The pricing comparison
uses the same C++ float reference for both runtimes.

```sh
lua5.1 tests/run.lua
luajit tests/run.lua
python3 tests/check_pricing.py
```

## v0.1.2 verification

Lua 5.1.5 and LuaJIT 2.1 each passed 168 tests and 5,436 pricing cases.
The tests include simulated revisions 166, 168, 200 and 999, invalid revisions,
missing modules and functions, overrides during payment, duplicate requests,
compensation failures and saving during a pending transaction. The failure
fixtures intentionally produce warnings and errors.

The Linux builds of OpenMW 0.51.0 (`f4bec41444`, API 129) and 0.52.0
(`6624b6b935`, API 167) ran in isolated profiles with Morrowind, Tribunal and
Bloodmoon. Temporary Lua scripts set starting gold and XP, opened NPC dialogue
and read back state. Training used the dialogue service and keyboard or mouse
input. These scripts and the disposable saves are excluded from the release.

| Check | Observations on both engines |
| --- | --- |
| Native comparison | Ajira offered Enchant, Conjuration and Alchemy in that order at 56 gold each. The replacement matched. Native and custom purchases raised Alchemy from 5 to 6, took 56 gold and changed the XP fraction from 0.95 to about 0.814286. |
| Repeat and reload | Held Enter, E and a row click gave one purchase each. Escape returned to dialogue. After saving, restarting and loading, keypad Enter completed request 4. Charges of 56, 67, 78 and 90 took player gold from 10,000 to 9,709 and raised the trainer pool from 800 to 1,091. Alchemy reached 9 with a 0.57 XP fraction. |
| Time | Each timed session advanced the paused clock by 7,200 seconds within 0.01 seconds. Instant sessions left it unchanged. |
| Rollback | A temporary handler vetoed the first Alchemy increase. The mod restored gold, pool, XP, base and counters. The next click on Train succeeded and Close returned to dialogue. |
| Layout | At 800×600 and 1024×768 the three rows, selection marker, gold, status, arrows and footer fit at normal GUI scale. |
| Tamriel Rebuilt 26.08 with Tamriel_Data 12 | Marcel Artaud in Firewatch taught Alchemy twice for 55 and 66 gold. Player gold fell from 10,000 to 9,879 and his pool rose from 200 to 321. |

Both engines repeated the post-load purchase using the extracted release ZIP.
OpenMW 0.52.0 also loaded the disposable 0.51.0 save, preserved the existing
three purchases and completed request 4 exactly once.

On 0.52.0 a deliberately incomplete SkillProgression override removed
`skillLevelUp`. The mod logged the missing function and left native Training
in place. Future API revisions have only been simulated. Other progression
mods, translated text and extreme GUI scales still need individual checks.

## Verify the redesigned window

1. Install the mod and enable its manifest. In `scripts/TrainerQoL/config.lua`
   set `enabled = true`, `enablePurchases = true` and
   `advanceTrainingTime = false`. Disable competing training UI mods, restart
   OpenMW, and load a disposable save near Ajira in the Balmora Mages Guild.
   Use a character with enough gold and an offered skill that can increase at
   least three times. Save this baseline before buying.
2. Under **Options → Video**, choose **800×600** and use your usual Morrowind
   GUI scale and font size. Reopen Training after changing resolution.
   Talk to Ajira and choose **Training**. Confirm the title, Ajira's name, and
   the three native skills. Check the dark background, border, font and gold
   text against another native service window. All borders, rows and footer
   controls should be visible.
3. Press Down through all three rows, then Up. Confirm that exactly one row is
   marked, selection wraps, and level and price remain aligned. Check long
   names with a translated game or a disposable content fixture. Confirm that
   the text wraps within its own column and leaves the numbers readable.
4. Choose a trainable skill. Buy with Enter, then E after the result. Click an
   available row for a third purchase. Confirm each action gives one level and
   costs the displayed amount. After each result the window should remain open
   with the same selection and refreshed level, next level, price and gold.
   Hold Enter through a result and check that only one purchase occurs.
5. With a capped skill or insufficient gold, select its row by keyboard and then
   by mouse. Confirm the row stays visible and dimmed, shows the current level
   and **Unavailable**, and explains the block without changing skill or gold.
   See the restriction fixtures below for setup.
6. Press Escape and verify that dialogue remains open. Reopen Training and try
   Up/Down and E before clicking anywhere. Verify that the input used to open
   the service cannot accidentally buy training. Close Training, finish the
   conversation, save after the result, restart OpenMW, load, and buy again.
7. Set **1024×768**, reload the baseline, and repeat steps 2–6. Also check at your
   desktop resolution and, if used, your custom GUI scale/font. Check for
   clipping in long names and recovery messages. The name cells reserve two
   lines. Unusually long strings and extreme scales need visual checks.
8. Quit, enable `advanceTrainingTime` and `debug`, restart, and reload the
   baseline. Buy twice and verify a two-hour advance per session while paused.
   Check the log and confirm that the clock result still allows another purchase.

OpenMW 0.51 and 0.52 expose shared mouse/keyboard focus events. The window uses a
persistent selection marker and does not apply separate hover styling.

### Footer fit check

1. With purchases enabled, open Ajira's Training window at **800×600**.
   Confirm there are two native arrow icons followed by **Select**, then
   **Enter / E: Train** and **Esc: Close**. All three hints should fit on one
   line at normal GUI scale and font size, with space below the text.
2. Select a blocked row so a status message appears. Confirm the footer and
   bottom border stay clear. Click the Train and Close hints as well as using
   their keys to check both input paths.
3. Repeat at **1024×768**. If you use a larger font or GUI scale, reopen
   Training with that setting. In a narrow layout, Select and Close share the
   first line and Train gets its own line. Each hint stays on a single line.

## Create and measure a baseline

1. Use OpenMW 0.51.0 or 0.52.0 with the usual Morrowind data and scripts. Disable
   competing Training mods. Install the TrainerQoL manifest, leave `enabled = false`,
   and fully restart. [Installation](../README.md#install-and-enable)
2. Find Ajira in the Balmora Mages Guild, or use another ordinary trainer if
   Ajira refuses service or your character cannot train her skills. Save under a
   new name such as **TrainerQoL baseline** before a purchase. Keep that save
   and use separate copies for each comparison.
3. In the console, click the trainer to select them, then enter `luap`.
   Run the reads below with the desired skill ID, such as `alchemy` if offered.
   Capture gold, trainer pool, skill and XP, progression counters, clock and
   fatigue. Close the console, open native Training through dialogue, note all
   offers and prices, and buy the chosen skill once. Repeat the reads on the
   original trainer after the progress window ends. Record the actual debit as
   well as the displayed quote. A zero-base skill can have a nonzero native
   display price and a zero debit.
4. Return to the pre-purchase save for the experimental run. Preserve load order,
   trainer selection and dialogue choices so that disposition and fatigue match.

Each line below is a separate player Lua console command.

```lua
skill = 'alchemy'
print(selected and selected.recordId, selected and types.Actor.getBarterGold(selected))
print(types.Actor.inventory(self):countOf('gold_001'))
print(types.NPC.stats.skills[skill](self).base, types.NPC.stats.skills[skill](self).progress)
print(types.Actor.stats.level(self).progress)
for _, a in ipairs(core.stats.Attribute.records) do print(a.id, types.Actor.stats.level(self).skillIncreasesForAttribute[a.id]) end
for _, s in ipairs({'combat', 'magic', 'stealth'}) do print(s, types.Actor.stats.level(self).skillIncreasesForSpecialization[s]) end
print(core.getGameTime(), types.Actor.stats.dynamic.fatigue(self).current)
```

If the trainer is no longer selected after reopening the console, click them
again when they are visible. Take clock readings inside paused UI where possible,
including before and after a completed purchase while Training stays open.
Unpaused intervals add normal elapsed time. Exit Lua console mode with
`exit()` if you need to use legacy console commands.

## Buy and repeat

1. Quit OpenMW. In [config.lua](../scripts/TrainerQoL/config.lua) set
   `enabled = true`, `enablePurchases = true`, `advanceTrainingTime = false`
   and optionally `debug = true`. Restart and reload the baseline.
2. Open Training through Ajira's dialogue. Check the offers, gold and prices.
   If auto skill-basis detection blocks the offers, match
   `trainerSkillBasis` to the engine setting and restart. Choose the same
   eligible skill as in the native run.
3. Press **Enter** once and wait for the result. Confirm the price matches the
   native debit, the player loses that amount, the NPC pool gains it, and the
   skill gains exactly one. Compare character progress and attribute and
   specialization counters against the native run. Native training preserves
   stored XP. The reported fraction can fall when the skill's XP requirement
   rises. While paused, clock and fatigue should remain unchanged.
4. Check that the window stayed open, the skill remained selected, gold
   refreshed and the new price reflects the higher base skill. Press **E** once
   after the result. Repeat with a mouse click on a skill row. Count each
   completed purchase and compare its applied charge.
5. Hold Enter or E through completion. Expect one purchase. Try two routes
   quickly while the pending message is visible. Expect one purchase until a
   fresh action after the result. Confirm the key used to open Training does
   not immediately buy a session.
6. Press Escape once. Dialogue should remain, with its normal topics and
   services. Reopen Training and buy again. Save after the result, exit and
   load that save, reopen Training, and verify the next request succeeds
   exactly once. Use a separate disposable branch to test closing during a
   pending request. Closing before progression should refund a reserved debit.
   A purchase whose progression already ran may finish after closing.

## Reproduce the Estirdalin progression mismatch

1. Enable TrainerQoL, purchases, and `debug = true`. Leave
   `advanceTrainingTime = false`. Restart OpenMW and make separate disposable
   saves before any purchase or console changes. Keep the original save
   untouched. Use Estirdalin in the Balmora Mages Guild and confirm Illusion is
   offered, affordable and below both governing-attribute and trainer caps.
2. Run one purchase on each fresh branch below. Use the console reads above
   with `skill = 'illusion'` before and after each purchase. Record the exact
   console commands and the measured fraction. A skill at 100 can have zero
   stored XP, so do not treat every lowered skill as a nonzero-XP case.

   | Branch | Setup |
   | --- | --- |
   | Natural low, zero XP | Use a character with naturally low Illusion and no XP accumulated in that skill. Record the actual base and fraction. |
   | Natural low, nonzero XP | Cast Illusion spells on a separate branch until skill XP is near its next level, ideally 0.90–0.99. Avoid reaching the next skill level. If possible, also include a run with character level progress one increase below its threshold. Record both measures separately. |
   | Console reduction, 100 → 10 | Record Illusion base, fraction and counters at 100. Exit Lua console mode with `exit()` and run `player->SetIllusion 10` in the standard console, or use the exact original command if different. Reenter `luap` and record the same fields again before training. |
   | Matched XP control | If the console branch has zero XP, accrue Illusion XP at 10 on a separate copy or set a known fraction with `types.NPC.stats.skills.illusion(self).progress = 0.95` in `luap`. Close and reopen the console to verify the deferred write. Compare against a natural skill with similar base and nonzero XP. Mark any XP set through Lua as a controlled fixture. |

3. Open Training and press Enter once per branch. Record the visible result,
   gold, trainer pool, and Illusion level. Copy the corresponding
   `[TrainerQoL] TRACE` lines from `openmw.log` before the next restart,
   including `global.verify_applied` and any `global.refund_observed`.
   Reload the pre-purchase save after a fault. The corrected verifier leaves
   payment in place if an acknowledged grant may already have applied, and
   it stops further purchases until a pre-purchase save is loaded.
4. Within each request ID, compare `player.pre_grant_cached`,
   `player.post_grant_cached` and `global.verify_applied`. The normalization
   hypothesis predicts a base gain of exactly one, matching applied level-up
   counters, an unchanged cached fraction immediately after the grant, and
   an applied fraction of approximately
   `beforeFraction * (beforeBase + 1) / (appliedBase + 1)`.
   A zero/nonzero difference, a counter mismatch, or any larger discrepancy
   needs separate investigation. With the correction, an expected ratio change
   should produce `global.result` with `code="trained"`. Verify one debit, one
   credit, one skill gain, and a second deliberate purchase on each branch.

## Verify rejection, preview and optional time

Use separate copies of the baseline or controlled NPC/stat fixtures in the
editor. For every blocked purchase, compare gold, trainer pool, skill, counters
and clock before and after.

| Case | Procedure and expected result |
| --- | --- |
| Insufficient gold | Pick a positive-price skill and spend or remove enough gold to fall below its cost. Expect the insufficient-gold reason and no change. |
| Trainer cap | Use a character whose base skill equals or exceeds an offered trainer skill, with governing attribute higher than the skill. Expect the trainer-limit reason. |
| Governing attribute | Use a trainer with higher skill and bring the relevant modified attribute to or below the player's base skill. Expect the attribute reason. Repeat with a fortification that raises it above the threshold. |
| Maximum | Set the offered skill to 100 on a disposable character. Expect the maximum reason and no preview of 101. |
| Refusal or unavailable trainer | Confirm a non-trainer or an NPC refusing service cannot enter Training. If a mod invalidates the target mid-session, expect rejection or a visible transaction failure. |
| Preview | Quit and restart with `enablePurchases = false`. Rows should remain selectable and show **Unavailable**. Enter, E and the Check control should refresh without changing game state. |
| Clock option | Quit and restart with `enablePurchases = true`, `advanceTrainingTime = true` and `debug = true`. Reload the baseline, buy twice, measure a 7,200-second delta for each paused session and confirm no training-rest regeneration. Repeat across midnight on a separate copy. Check `openmw.log` for both clock samples and confirm observation warnings leave the purchase successful and the next purchase available. |
| Content trainer | Repeat the one-purchase and consecutive tests on an actual Tamriel Rebuilt trainer with the same content setup for the native and custom comparisons. |

If you use the legacy console to set up cap fixtures, verify the actual base
skill and modified attribute with the Lua reads before entering Training.
Avoid active effect expiry during price comparisons. To diagnose a failure,
record the trainer ID, skill, settings, before/after values, input sequence and
`TrainerQoL` log lines. Wait for a result before saving. If a transaction stalls
or reports a fault, reload a save from before it. To restore native Training,
set `enabled = false` and fully restart.
