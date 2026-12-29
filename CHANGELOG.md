# Changelog

## v0.1.2 · 2026-12-29

- Added OpenMW 0.52.0 support and verified continued support for 0.51.0.
  Lua API 129 is the minimum and 167 is the latest verified revision.
  Later revisions can run when capability checks pass, with a warning in
  `openmw.log`.
- Both scripts check their required APIs before replacing native Training.
  The purchase window waits for the global script to confirm payment and
  refund support. Preview remains independent of the payment handler.
- The mod rechecks the Trainer progression interface before requesting and
  granting training. It rejects incomplete XP or counter data before payment.
  A missing clock reader leaves a verified purchase successful.
- Preserved pricing, XP normalization, gold and time behavior, save data,
  configuration defaults, window layout and controls.
- Extended the regression suite to cover both supported engines, simulated
  future revisions and missing capabilities. Recorded the
  [API audit](docs/LUA_TRANSACTION_PARITY.md#openmw-052-audit) and
  [in-game results](docs/TESTING.md#v012-verification).
