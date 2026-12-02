# Save fixtures

Real world saves from earlier milestones, used by `tests/scenarios/m6_saves.sh` to
prove old saves still load (and are migrated, with a backup) after a save-format change.
Never edit the real ones by hand: they're evidence of what older games wrote.

| File | Made by | Notes |
|---|---|---|
| m2_world.json | 0.2.0 (Milestone 2) | NPCs, clock, relationships only; save version 1 (no `save_version` key) |
| m3_world.json | 0.3.0 (Milestone 3) | + NPC memories of players; version 1 |
| m4_world.json | 0.4.0 (Milestone 4) | + `officer` (duty board, counts) and `reports`; version 1 |
| m5_world.json | 0.5.0 (Milestone 5) | + `discipline`; version 1 |
| m7_world.json | 0.7.0 (Milestone 7) | save version 2 (Milestone 6's layout); player cells weren't saved yet |
| newer_world.json | made up | `save_version` 99: must be refused and left untouched |
| damaged_world.json | made up | m5 cut in half (not valid JSON): refused, untouched |
| broken_world.json | made up | valid JSON but `npcs` isn't an object: migration fails, refused, untouched |

When the save layout changes again (a new `SAVE_VERSION`), add a save made by the
last game before the change here, and a line for it in m6_saves.sh.

## Profiles (`tests/fixtures/profiles/`)
| File | Made by | Notes |
|---|---|---|
| m7_profile.json + m7_profile.key | 0.7.0 (Milestone 7) | profile version 1 (no inventory) and the player key that owns it; `m6_profiles.sh` checks it's migrated to version 2 with an empty backpack and a byte-for-byte backup |
