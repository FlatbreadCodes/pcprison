# Testing the scavenging prototype (Milestone 7)

Everything here runs on one PC. Each window is a separate player connected to the same server,
exactly as if they were on different computers.

## Start it (Windows build)
Unzip `TheYard-0.7.0-windows.zip`, then double-click, in this order:
1. **`1 Server.bat`**: a console window opens and the server starts (it says `Server started on port 7777`).
   Leave it open. It runs the prison and the runs.
2. **`2 Player - Ann (inmate).bat`**
3. **`3 Player - Bea (officer).bat`**
4. **`4 Player - Cal (inmate).bat`**: only needed for the separate-runs and "full" tests.

Each player window connects by itself. Click in a window to control it (Esc frees the mouse).
Several 3D windows on one PC are heavy: if it struggles, use two players.

To test **"full"** without 20 computers, use **`1b Server - capacity 2 (testing FULL).bat`** instead of
`1 Server.bat` (close the other server first). Runs then hold only 2 players, so the third is refused.
This is a testing switch: the real limit is 20, and that was tested with 21 real game clients
(see "What was tested for you" below).

## Find the hatch
In the prison yard, go to the **east wall** (the wall on your right when you face the basketball
hoop from the middle of the yard), near the hoop corner. There's a lit metal hatch with a yellow sign,
**SERVICE TUNNELS / scavenging runs**, and yellow stripes on the ground. Stand on the stripes:
`[E] Service tunnels: scavenging runs` appears.

## Checklist
Tick each one. Nothing here needs the code.

**A. Start a run and leave it (one player)**
- [ ] Ann: at the hatch press **E**. A menu opens: "No runs active right now", and "N Start a new run".
- [ ] Press **N**. Ann appears in a large dim industrial building (the Old Workshops) at its west end,
      with a yellow banner at the top: `SCAVENGING RUN · The Old Workshops #1 · 1 in this run`.
- [ ] Walk around: corridor, machine hall (north), shelves and crates (south), a ramp up onto the
      loading dock. You can't see the prison or anyone in it.
- [ ] Walk to the **green-lit door at the far east end**. `[E] Leave through the exit` appears. Press **E**.
- [ ] Ann is back in the prison, in front of the hatch. The banner is gone and the NPCs are there.
- [ ] The server console says `#1 closed (empty)`.

**B. Two players in the same run**
- [ ] Ann starts a run (**E**, **N**).
- [ ] Bea: at the hatch, **E**. The menu lists `1  The Old Workshops #2 · 1/20 players`. Press **1**.
- [ ] Ann and Bea see each other in the run, and the banner says `2 in this run`.
- [ ] Bea leaves through the exit. Ann is still in the run and can keep exploring. The banner says `1 in this run`.

**C. Different runs can't see each other**
- [ ] Ann starts a run. Cal goes to the hatch, presses **E**, then **N** (a *new* run, not 1).
- [ ] Ann and Cal are each alone; walk to the same spots (the start, the dock): they never see each other.
- [ ] The menu (at the hatch, from Bea) shows two runs, 1/20 each.

**D. The prison can't see or reach the run**
- [ ] Ann is in a run; Bea stays in the prison. Bea can't see Ann anywhere in the prison.
- [ ] Bea (officer) looks around the yard: no trace of Ann.
- [ ] Ann (in the run) sees no prison NPCs and no prison players.

**E. Join a run that's already going (late join)**
- [ ] Ann starts a run and walks somewhere. Bea opens the menu later and presses **1**. Bea arrives at
      the start and sees Ann wherever she is.

**F. Full** (with `1b Server - capacity 2`)
- [ ] Ann starts a run, Bea joins it: the menu shows `2/2 players · FULL`.
- [ ] Cal presses **1**: a message says `Instance #1 is full (2/2)`. Cal stays in the prison.
- [ ] Cal can press **N** to start a separate run instead.

**G. Closing and starting again**
- [ ] Everyone leaves a run: the server says `closed (empty)`, and the run disappears from the menu.
- [ ] Press **N** again: a fresh run starts (new number).

**H. The prison still works**
- [ ] Talk to an NPC (E), watch the clock and schedule, and as Bea try a count at the desk (C) and the cell-block door (E).

## If something goes wrong
Note what you did, the time on the server console, and copy the server console's last lines. The
server prints every run event: `created`, `entered`, `returned`, `refused`, `closed`.

## What was tested for you (automatically)
- 5 real game clients on one server: shared run, separate runs, a prison player, a late joiner,
  cheating requests across runs (refused), returns, closing, a fresh run afterwards (`tests/scenarios/m7_instances.sh`).
- **21 real game clients** (21 separate game processes on one machine): 20 got into one run, the 21st
  was refused as full, the run closed when all left, the 21st started a fresh one (`tests/scenarios/m7_capacity.sh`).
- The server's CPU with 21 clients: 15% of one core with everyone in the prison, 13% with 20 in one
  run, 11% with three runs of 7 (`tests/perf/m7_perf.sh`).
- All the earlier tests (prison, officers, discipline, saves, profiles) still pass.
