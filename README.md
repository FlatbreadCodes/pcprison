# The Yard

A modern-day, third-person multiplayer prison sandbox, built in **Godot 4.5** (GDScript, Compatibility renderer).

**Milestone 1 (this):** the multiplayer foundation. You can host or join a session and see the other players move around a small corner of the prison: the yard and one cell block.

## Run it
1. Install **Godot 4.5** (standard edition, not .NET).
2. In the Project Manager, choose **Import**, pick this folder's `project.godot`, then press **Run** (F5).

## Test two players on one PC
**From the editor (easiest)**
1. Open **Debug > Customize Run Instances…**
2. Tick **Enable Multiple Instances** and set the count to **2**. Optionally, give instance 1 the argument `--host` and instance 2 the argument `--join=127.0.0.1`, so they connect by themselves.
3. Press **Run**. Two windows open. If you didn't set the arguments: click **Host** in one window, then **Join** in the other (address `127.0.0.1`).

**From the command line**
```
godot --path . -- --host --name=Alice
godot --path . -- --join=127.0.0.1 --name=Bob
godot --headless --path . -- --server      # dedicated server, no player
```

**Two PCs on the same network:** host on one PC, then join from the other using the host's local IP address (for example `192.168.1.20`). Allow Godot through the host's firewall on **UDP port 7777**. Playing over the internet needs port forwarding on the host's router (or a hosted server later).

## Controls
WASD or the arrow keys move · Shift sprint · Space jump · mouse look · Esc frees the mouse (click to capture it again) · **Leave session** (top right) appears while the mouse is free.

## How it's organised
```
project.godot                 settings: renderer, input map, Network autoload
scripts/network/network.gd    Network autoload: host / join / leave, version handshake, player list
scenes/main/                  Main scene: menu, HUD, and the Level node with its spawner
scenes/ui/                    main menu and in-game HUD
scenes/world/                 the test prison (CSG block-out) and player spawning
scenes/player/                player character, input syncing, third-person camera
```

## How the multiplayer works
- **The server is the authority.** Peer 1 is either the host, who also plays, or a dedicated server. Only the server runs movement physics and decides where every character is.
- **Clients send inputs, not positions.** Each player's `PlayerInput` node (a `MultiplayerSynchronizer` owned by that player) sends the movement keys, sprint and camera direction to the server only. A jump is sent as a reliable RPC. The server clamps whatever it receives.
- **The server sends state back.** Each player's `StateSync` node sends the server's position and facing to everyone about 30 times a second. Every game smooths its copies toward those values.
- **Spawning.** `LevelSpawner` (in Main) copies the world to each client, and `PlayerSpawner` (in the world) copies each character. Late joiners get everything that already exists.
- **Same start everywhere.** Every server loads the same map scene and uses the same fixed, ordered spawn points. On joining, the client sends its game version (Project Settings > Application > Config > Version), and the server refuses anyone whose version doesn't match.

## Known limits (Milestone 1)
- **No client-side prediction yet.** Your own movement shows up one round trip late: unnoticeable on the host and on a LAN, noticeable at 100 ms+ online.
- **The level is a CSG block-out** for layout and testing, not final art.
- **Nothing is saved yet:** no accounts or persistence.
- **No anti-cheat beyond the server owning movement.** Names are cleaned and inputs clamped.
