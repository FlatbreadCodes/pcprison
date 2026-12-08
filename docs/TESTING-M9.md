# Testing the first scavenging raid (Milestone 9)

Everything here runs on one PC. Each window is a separate player connected to the same server,
exactly as if they were on different computers.

## Start it (Windows build)
Unzip `TheYard-0.9.0-windows.zip`, then double-click, in this order:
1. **`1 Server.bat`**: a console window opens; wait for `Server started on port 7777`. Leave it open.
2. **`2 Player - Ann (inmate).bat`**
3. **`4 Player - Cal (inmate).bat`** (a second player in the same run)
4. **`3 Player - Bea (officer).bat`** (optional)

Each player window connects by itself. Click in a window to control it (Esc frees the mouse).
Several 3D windows on one PC are heavy: if it struggles, use two players.

## Where things are
- **Test supply shelf** (to have something in your backpack before you go): in the yard by the east
  wall, next to the service-tunnel hatch, blue **TEST SUPPLIES** sign. **E** takes a bundle.
- **The hatch:** the lit **SERVICE TUNNELS** door on the yard's east wall. **E** opens the run menu:
  **N** starts a run, number keys join one.
- **In the run** you arrive in the start hall at the west end. The banner at the top lists the three
  extraction points with their distance and direction (ahead / left / right / behind):
  - **East gate**: the green-lit door at the far east end of the central corridor.
  - **Loading dock shutter**: the red shutter on the raised loading dock (south-east, up the ramp).
  - **Laundry drain hatch**: in the laundry (north-west, through the door in the start hall's north wall).
- Rooms (signs hang in each): **WORKSHOP** (north, the machine hall), **LAUNDRY** (north-west),
  **MAINTENANCE OFFICE** (north-east), **KITCHEN STORES** (south-west, shelving), **LOADING DOCK** (south-east).

## Controls in a run
| Key | |
|---|---|
| **E** next to a container | search it (1–3 s; moving away stops it). Then it opens beside your backpack |
| **Click** a stack in the container | take it into your backpack |
| **T** (or the **Take all** button) | take everything that fits |
| **E** next to an item on the floor | pick it up |
| **Hold E** in an extraction point | extract (3 s). Let go of E, or step out, to cancel |
| **Tab** or **I** | your backpack (you can rearrange it; nothing is saved until you extract) |

Container tags: **amber** = not searched by you, **green** = searched (still has items), **grey** = empty.

## Checklist
**A. Into a run**
- [ ] Ann: take one bundle at the shelf (Tab shows 6 stacks). At the hatch, E, then N: you're in run #1.
      The banner says `SCAVENGING RUN · The Old Workshops #1 · 1 in this run · no timer`, `Carrying 7 / 12 slots`,
      and the three extraction points.
- [ ] Containers have amber tags; some floor spots have an item with a label.

**B. Search and take**
- [ ] Walk to a workbench in the workshop (north wall): `[E] Search Workbench drawers`. Press E: `Searching ...`
      and a progress bar; after 2 s the backpack screen opens with `WORKBENCH DRAWERS` below it.
- [ ] Click one stack in it: it moves into your backpack (a green message says what you took).
- [ ] Press **T**: the rest comes too (or `Your backpack is full; some are left`). The tag turns grey if it's empty.
- [ ] Start a search on another container and walk away before it finishes: it stops.
- [ ] Walk to a floor item: `[E] Pick up ...`. Press E: it's in your backpack and gone from the floor.

**C. Two players, one run**
- [ ] Cal: take a bundle, go to the hatch, E, then **1** to join run #1 (`2 in this run`).
- [ ] Cal sees the floor item Ann picked up is gone, and Ann's searched bench still has an **amber** tag
      for him (tags are per player). He can search it: it shows what Ann left (maybe nothing).
- [ ] Ann and Cal both stand at the same unsearched container; both search it; both take the same stack
      at about the same moment: one gets it, the other is told `Someone already took that.`

**D. Extraction**
- [ ] Ann: walk to the East gate. `[Hold E] Extract via East gate`. Hold E for 1 s and let go: `Extraction cancelled.`
- [ ] Hold E again and step out of the green area before 3 s: `cancelled: you left the extraction point`.
- [ ] Hold E for 3 s: you're back at the hatch; `Extracted via East gate...`. Tab: what you carried is in your backpack.
- [ ] Cal: extract through the **Loading dock shutter** or the **Laundry drain hatch** instead.
- [ ] When both have left, the server console says `#1 closed (empty)`.

**E. Disconnecting in a run (the 3-minute window)**
- [ ] Ann: start a new run (N), pick something up, then close her window (or Leave session).
      The server says `Ann disconnected in #2: their place and carry are held for 180 s`.
- [ ] Start Ann again within 3 minutes: she's back in the run where she was, with what she carried
      (`Reconnected: you're back in the run...`). Extract: it's all in her backpack.
- [ ] Do it again, but wait more than 3 minutes before starting Ann again (or use
      `1d Server - reconnect window 20 s (testing).bat` and wait 20 s): she's in the prison with the
      backpack she took in, and is told `Your last scavenging run ended before you extracted...`.

**F. Server stops mid-run**
- [ ] Ann in a run with some loot. Close the server window (or Ctrl+C), start `1 Server.bat` again, start Ann:
      she's in the prison with the backpack she took in, and is told the run ended. Nothing was duplicated.

**G. Capacity with a held place** (optional)
- [ ] Use `1b Server - capacity 2 (testing FULL).bat` instead of `1 Server.bat`. Ann and Cal in run #1;
      close Ann's window. Bea (officer) at the hatch: run #1 shows `2/2 FULL` (Ann's place is held), so she can't join.

## If something goes wrong
Note what you did and copy the server console's last lines: it prints every raid event
(`[Raid] Ann took 5 metal_scrap ... from container WsBench1 in #1.`, `[Raid] Ann extracted from #1 via East gate
with 7 stacks`) and every refusal with its reason.
