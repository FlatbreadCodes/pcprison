# Testing items and inventory (Milestone 8)

Everything here runs on one PC. Each window is a separate player connected to the same server,
exactly as if they were on different computers.

## Start it (Windows build)
Unzip `TheYard-0.8.0-windows.zip`, then double-click, in this order:
1. **`1 Server.bat`**: a console window opens; wait for `Server started on port 7777`. Leave it open.
2. **`2 Player - Ann (inmate).bat`**
3. **`4 Player - Cal (inmate).bat`** (a second inmate, for the privacy test)
4. **`3 Player - Bea (officer).bat`** (optional: officers have a backpack but no stash)

Each player window connects by itself. Click in a window to control it (Esc frees the mouse).
Several 3D windows on one PC are heavy: if it struggles, use two players.

## Where things are
- **Test supply shelf:** in the yard by the **east wall**, a few steps from the service-tunnel hatch
  (on your left when you face the basketball hoop from the middle of the yard; the shelf is in the basketball court's corner), with a blue **TEST SUPPLIES** sign.
- **Your cell:** the top-left box on screen says it, e.g. `Your cell: W1 (player wing ...)`. Go into
  the cell block, cross the day room to its **west door** (left as you come in), and walk down the
  player wing corridor: W1–W12 are on the right (north side), W13–W24 on the left, numbered from the
  door. Each cell has a bunk and a green **footlocker** at the foot of the bunk.

## Controls
| Key | |
|---|---|
| **Tab** or **I** | open / close your backpack (the mouse is freed) |
| **E** at the shelf | take a test bundle (wait 3 s between bundles) |
| **E** at your footlocker | open your backpack **and** your cell stash |
| **Click** a stack, then **click** a slot | move it there; onto the same item: combine; onto another item: swap |
| **Right-click** a stack | pick up half (split); mouse wheel or **+ / −** changes how many |
| **Shift+click** a stack | send the whole stack to the other side (backpack ↔ stash) |
| **X** (holding a backpack stack, at the shelf) | hand it back (it's thrown away) |
| **Esc** | put it back / close |

## Checklist
**A. Your backpack**
- [ ] Ann: press **Tab**. A panel shows `BACKPACK · 0 / 12 slots used`, 12 empty slots. Tab closes it.
- [ ] Walk to the shelf: `[E] Take a test supply bundle`. Press **E**: a green message lists what you got.
- [ ] Tab: 2 Bandages, 8 Metal scraps, 3 Electronic components, 4 Fabric, 2 Food supplies, a Basic tool.
      The tool takes **two** slots (the second shows `(Basic tool)`).
- [ ] Take two more bundles (3 s apart). Stacks grow (scraps to 20, then a new stack). The third bundle
      says `No room for ...`: the backpack is full.

**B. Move, split, combine**
- [ ] Click a stack (yellow outline, `HOLDING ...`), click an empty slot: it moves.
- [ ] Right-click a stack of scraps (picks up half), click an empty slot: it splits in two.
- [ ] Pick one of the two halves, click the other: they combine (up to 20; the rest stays behind).
- [ ] Click a stack, then a different item: they swap places.
- [ ] Right-click a stack, then click a different item: refused (`A split part can only go...`).

**C. Your cell stash**
- [ ] Walk to your cell's footlocker: `[E] Open your footlocker (cell stash)`. Press E: the backpack
      and `CELL STASH · your footlocker in cell W1 · 0 / 24 slots used`.
- [ ] Shift+click a stack: it moves to the stash. Shift+click it in the stash: it comes back.
- [ ] Click-to-move works between the two too (click a stack in one, then a slot in the other).
- [ ] Walk out of the cell: the stash part disappears (`Open your stash at the footlocker...`).

**D. Privacy**
- [ ] Cal: walk into **Ann's** cell to her footlocker. No prompt; Tab shows only Cal's backpack, and
      `Open your stash at the footlocker in your cell (W2)`. Cal never sees Ann's stash.
- [ ] Bea (officer): at any footlocker, `Officers don't have a cell stash.` She still has a backpack.

**E. Reconnect and restart**
- [ ] Note what Ann has in her backpack and stash. Click **Leave session** (Esc first), then rejoin
      (close and reopen `2 Player - Ann`). Everything is the same, and her cell is the same.
- [ ] Close the server window (or press Ctrl+C in it), start `1 Server.bat` again, rejoin as Ann:
      backpack and stash are still the same.

**F. One server at a time** (optional)
- [ ] With Ann on `1 Server.bat`, start `1c Second server - port 7778 (testing one server at a time).bat`, then
      `5 Player - Ann on the second server.bat`: refused, `this character is in play on another server`.
- [ ] Close Ann's first window; try the second-server Ann again: she joins, with the same backpack
      (her stash there is separate: it's a different prison).

## If something goes wrong
Note what you did and copy the server console's last lines: it prints every inventory change
(`[Inventory] Ann: transfer bp[2] -> st x9 electronics (backpack save 6, stash save 1)`) and every
refusal with its reason, and every lease taken or released.

## What was tested for you (automatically)
See the Milestone 8 report: 3 real clients (inventory), two real servers (leases), and servers killed
at 9 points inside saves (crash safety), plus all the earlier tests.
