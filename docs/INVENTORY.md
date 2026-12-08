# Items and inventory (Milestone 8)

Players carry a **backpack** and, as inmates, keep a **cell stash** in a footlocker in their own
cell. The server decides everything; a player's game only asks and shows what the server says.

| | Backpack | Cell stash |
|---|---|---|
| Belongs to | the player, everywhere | the player, in one prison (world) |
| Saved in | their player profile (`user://player_profiles/<identity>.json`) | `user://saves/<world>.stashes/<identity>.json` |
| Size | `backpack_slots` in `data/items/items.json` (12) | `stash_slots` (24) |
| Used | anywhere (in the prison or a run) | only by an inmate at the footlocker in **their own** cell, in the prison |

**In a scavenging run (Milestone 9)** your backpack is the **carry**: an in-memory copy the server makes when
you deploy. Loot goes into it and you can rearrange it, but nothing is saved until you **extract**; then it
becomes your saved backpack in one write. If the run is abandoned (you don't reconnect within 3 minutes,
or the server stops) you keep the backpack you took in. See [INSTANCES.md](INSTANCES.md#raids-milestone-9).

## Code
| File | What it does |
|---|---|
| `data/items/items.json` | The item definitions, the backpack and stash sizes, the test bundle |
| `scripts/items/item_db.gd` | Reads the definitions; makes stack ids (`new_uid`) |
| `scripts/items/inventory.gd` | The rules for one container: add, move, split, combine, swap, quick transfer, checks (pure functions, no network or files) |
| `scripts/items/inventory_service.gd` | `Simulation/Inventory`: the RPCs, the checks (who, lease, where, slots, quantities), saving, the views sent to players |
| `scripts/items/supply_shelf.gd` | The test supply shelf in the yard |
| `scripts/persistence/stash_store.gd` | Reading and writing stash files |
| `scripts/persistence/leases.gd` | Player leases (one server at a time changes a player's data) |
| `scripts/persistence/inventory_journal.gd` | Makes a backpack↔stash move all-or-nothing across two files |
| `scripts/persistence/crash_points.gd` | Testing only: lets the crash test stop the server dead mid-save |
| `scenes/ui/inventory_panel.gd` | The inventory screen |

## Definitions and stacks
A **definition** (in `items.json`) is what an item *is*:

```json
{ "id": "metal_scrap", "name": "Metal scraps", "description": "...", "category": "material",
  "icon": {"glyph": "MS", "color": "#8a9096"}, "max_stack": 20, "slots": 1,
  "stashable": true, "tradeable": true }
```
- `id` is permanent: saves store it. Never rename or reuse one.
- `icon`: a two-letter placeholder on a coloured square. Add `"path": "res://..."` for a texture later.
- `slots`: how many backpack slots one stack takes (the basic tool takes 2, next to each other).
- `stashable`: may it go in a stash. `tradeable`: for trading later (nothing uses it yet).

A **stack** is what a player *has*: `{"uid": "it-<time>-<n>-<random>", "def": "metal_scrap", "qty": 12}`.
- Every stack's `uid` is made by the server (`ItemDB.new_uid`: milliseconds, a counter and 48 random
  bits). A split-off part always gets a new one. Clients never choose or change uids.
- The file is part of the data fingerprint (`game_data.gd`): a client with different item data can't join.

To add an item: add an entry to `items.json` (with a new id) and bump the game version.

## Containers
`{"size": 12, "slots": [null, {stack}, ...]}`: a stack sits in its first slot; a 2-slot item also
covers the next slot (worked out, not stored). Stacks of the same item combine up to `max_stack`;
different items never share a stack. No weight.

What a player can do (`inventory.gd`):
- **move**: a stack (or part of it) to a slot. Empty slot: placed (a part is a split, with a new uid).
  Same item: combined up to the stack limit; whatever doesn't fit stays where it was (a partial move).
  Different item: the two whole stacks swap.
- **quick transfer** (Shift+click): the whole stack to the other container, onto stacks of the same
  item first, then into free space; what doesn't fit stays (partial).
- **test bundle** (at the shelf): what fits is added; the rest is refused, named in the message.
- **hand back** (X at the shelf): the stack is thrown away. The only way items disappear.

## What the server checks (every request)
1. The sender is a registered player with a character, and the request number is higher than the
   last one from them (a repeated or replayed request is refused).
2. At most 12 requests a second per player.
3. Their identity is persistent, their profile loaded and their lease still theirs (`Profiles.inventory_problem`).
4. No unfinished transfer journal is waiting for them.
5. The arguments have the right types, the containers exist (`bp`, `st`), the slots exist, the
   quantity is 1..the stack's size, and the named stack (`uid`) really is in that slot.
6. For the stash: an inmate, in the prison, with a cell, inside it and within 1.7 m of its footlocker.
7. The result is checked again before it's saved: every container valid, no stack over its limit,
   no uid twice across backpack and stash, and the item totals unchanged (except the shelf).
   A change that fails this is blocked and logged.

A repeated request can't move anything twice: it names a stack by uid and slot, and after the
first one that stack isn't there any more.

## Saving
- A change inside the backpack: one crash-safe write of the profile (`Profiles.commit_backpack`).
- A change inside the stash: one crash-safe write of the stash file.
- A move between them: the **journal** (below).
- Every write runs inside `Leases.guard`: only while this server holds the player's lease.
- Nothing becomes live (or shown) until it's written. If a write fails, nothing changed.

### The transfer journal (crash safety)
Backpack and stash are in two files, which can't be written in one step. So a transfer is written:
1. `user://player_profiles/journal/<identity>.json`: the complete new backpack and stash, and the
   `rev` (save counter) each file will have. Its crash-safe rename is the moment the transfer happens.
2. the profile (new backpack, `rev + 1`), 3. the stash file (new stash, `rev + 1`), 4. the journal is deleted.

If the server stops anywhere in 2–4, the journal is still there. The next time that player's data is
loaded (on joining, after taking their lease), `InventoryJournal.recover` writes each part whose file
has a lower `rev`, then deletes the journal. Writing complete contents is safe to repeat, so recovery
can itself be interrupted. A journal that never finished being written (only its `.tmp`) didn't happen.
If a journal can't be read, that player's inventory is paused for the session and nothing is touched.

Tested by killing a real server at every step (`tests/scenarios/m8_crash.sh`): each time the items are
in exactly one place, once.

### Leases
See [SAVES_AND_PROFILES.md](SAVES_AND_PROFILES.md#leases-milestone-8).

## Cells
Each inmate player has their own single cell in the **player wing** (W1–W24), through the day room's
west door. The cell is kept for them in the world save (`player_cells`), so it's the same cell every
time. If all 24 are taken, the cell of the player away longest is given to the newcomer; their stash
belongs to them, not the cell, so they get it back in the cell they're given next. Officers have no cell
and no stash (they do have a backpack).

## Controls
| Key | |
|---|---|
| Tab or I | open / close the backpack (frees the mouse) |
| E at your footlocker | open the backpack with your stash |
| E at the test supply shelf | take a test bundle (3 s between bundles) |
| Click a stack, then a slot | move it there (combine / swap) |
| Right-click a stack | pick up half (split); wheel or +/- for how many |
| Shift+click | send the whole stack to the other side |
| X | hand the picked-up backpack stack back (at the shelf) |
| Esc | put it back / close |

## Not built yet
Putting things into raid containers or dropping them, weapons, armour, medical effects, death drops, trading,
gangs, economy, confiscation, stash break-ins, bigger backpacks.
