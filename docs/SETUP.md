# Setting up and running The Yard

## What you need
- **Godot 4.5.1**, standard edition (not .NET): https://godotengine.org/download/archive/4.5.1-stable/
  The project is checked against 4.5.1 exactly; other 4.5.x versions should work, but the version
  handshake only compares the *game* version, so every player and server must run the same build of the project.
- **Python 3** (any recent version, no packages) only to run the map generator.
- **bash** to run the test scenarios: Linux or macOS terminal, or on Windows **Git Bash** or WSL.
- Git.

## Get the project
```
git clone <repository URL> the-yard        # or: git clone the-yard.bundle the-yard  (from a backup)
```
Open Godot, **Import**, choose `the-yard/project.godot`, then **Import & Edit**. The first import
takes a minute (it builds the `.godot/` cache, which is not in git).

From a terminal, the same import is:
```
godot --headless --path the-yard --import
```

## Play
- In the editor: press **Run** (F5). Host in one window, Join from another (see the README,
  "Test two players on one PC").
- From a terminal:
```
godot --path . -- --host --name=Alice --player=alice
godot --path . -- --join=127.0.0.1 --name=Bob --player=bob --role=officer
```
Give every window on one PC its own `--player=NAME`: it picks which local player key (and so
which identity) that window uses. Without it, both windows share one key and the second gets a
temporary identity.

## Run a dedicated server
A dedicated server runs the prison with no player of its own (the clock and NPCs keep going while
nobody is connected), and saves every 2 minutes and when it stops.
```
godot --headless --path . -- --server --port=7777 --world=main
```
- `--world=NAME` picks the save (`saves/NAME.json`); a missing save starts a new world.
- `--fresh` starts that world over. The old save is **moved** to `saves/backups/NAME-replaced-<time>.json`, never deleted.
- Players join with `--join=<server address> --port=7777` (UDP 7777 open on the server's firewall).
- Stop it with Ctrl+C or by closing its window; it saves first. (Killing the process skips that
  last save; the 2-minute autosave limits the loss.)
- If the save can't be loaded safely (damaged, from a newer game, or its update failed), the server
  prints `REFUSED to start world`, explains why, exits with code 1 and leaves the file untouched.
  See [SAVES_AND_PROFILES.md](SAVES_AND_PROFILES.md).

All launch options are listed in the README ("Launch options").

## Where the game keeps its files
Godot's user data folder ("user://"):
- Windows: `%APPDATA%\Godot\app_userdata\The Yard\`
- Linux: `~/.local/share/godot/app_userdata/The Yard/`
- macOS: `~/Library/Application Support/Godot/app_userdata/The Yard/`

| Folder | On | Holds |
|---|---|---|
| `saves/` | the server | world saves, and `saves/backups/` (pre-update copies, replaced worlds) |
| `player_profiles/` | the server | one profile per player identity, and `player_profiles/backups/` |
| `profiles/` | each player's PC | that PC's player keys (`<profile>.key`): **who the player is**. Keep it private |
| `logs/` | both | Godot's log files |

Print the exact folder with `godot --headless --path . -s res://tests/driver/userdir.gd`.

## Next
- Development tools (map, navigation mesh, NPC data): [../tools/README.md](../tools/README.md)
- Automated tests: [../tests/README.md](../tests/README.md)
- Backups and restoring: [BACKUP_AND_RESTORE.md](BACKUP_AND_RESTORE.md)
- Save and profile structure: [SAVES_AND_PROFILES.md](SAVES_AND_PROFILES.md)

## Build a Windows .exe
Needs Godot's 4.5.1 export templates (Editor > Manage Export Templates > Download, or put
`windows_release_x86_64.exe` and `windows_release_x86_64_console.exe` from the official
`Godot_v4.5.1-stable_export_templates.tpz` into the export_templates/4.5.1.stable folder).
The preset is in `export_presets.cfg` (one .exe with the game inside, plus a console wrapper;
tools, tests and docs left out; `data/items/*.json` is listed in the preset's "include" filter,
because Godot only packs non-resource files that are listed there: a new kind of data file needs
adding there too):
```
godot --headless --path . --export-release "Windows Desktop" build/windows/TheYard.exe
```
`build/` isn't in git. In the editor: Project > Export > Windows Desktop > Export Project.
