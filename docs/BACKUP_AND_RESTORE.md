# Backups and restoring

Two things to protect: **the project** (code, scenes, data, tools, tests: all in git) and
**the server's data** (world saves and player profiles, in Godot's user folder; not in git).

## The project
### GitHub (main copy)
The repository is meant to live at `Digital-Hound-Studios/the-yard`, **private**.
After creating that repository (empty: no README, .gitignore or licence):
```
git remote add origin git@github.com:Digital-Hound-Studios/the-yard.git   # or the https URL
git push -u origin --all
git push origin --tags
```
After that, every finished piece of work is committed and pushed.

### A local bundle (works with no GitHub at all)
A bundle is one file holding the whole history:
```
git bundle create the-yard-YYYYMMDD.bundle --all
git bundle verify the-yard-YYYYMMDD.bundle
```
Keep it somewhere other than the project folder (another drive, cloud storage).

Restore from a bundle:
```
git clone the-yard-YYYYMMDD.bundle the-yard
cd the-yard && git remote remove origin      # it points at the bundle file
```
then add the GitHub remote again if there is one.

### Milestone 6 starting backup
Made before Milestone 6 changed anything (commit 50bc90f, Milestone 5):
`the-yard-m5.bundle` (full history), `the-yard-m5.zip` (the files), `scratch-tools.tgz` (the tools
and test scripts as they were before they moved into the repository), the world saves of that time,
and `SHA256SUMS` to check them (`sha256sum -c SHA256SUMS`).

## Server data (world saves and profiles)
Where: see [SETUP.md](SETUP.md) ("Where the game keeps its files"). Back up the server's
`saves/` and `player_profiles/` folders together, **with the server stopped** (it saves when it
stops; a copy taken while it runs can be up to 2 minutes old, which is fine but not exact).
```
# Linux example
tar czf yard-data-YYYYMMDD.tgz -C ~/.local/share/godot/app_userdata/"The Yard" saves player_profiles
```
On Windows, copy the two folders from `%APPDATA%\Godot\app_userdata\The Yard\`.

The game itself also keeps copies, which you never need to manage by hand:
- `saves/<world>.json.bak` exists only for a moment during a save (or after a crash mid-save).
- `saves/backups/<world>-v1-<time>.json`: the original of a save before it was updated to a new version.
- `saves/backups/<world>-replaced-<time>.json`: a world that `--fresh` replaced.
- `player_profiles/backups/`: profiles before a profile-version update.

### Restore a world
1. Stop the server.
2. Copy the backup file to `saves/<world>.json` (for example
   `saves/backups/main-replaced-20261202-131500.json` → `saves/main.json`).
3. Start the server with `--world=<world>` (no `--fresh`). An older save is updated again on load,
   with a new backup copy.

### Restore player profiles
Stop the server, copy the files back into `player_profiles/`. A profile file's name is the
player's identity; don't rename it (the server checks that the file's `identity` matches).

### Player keys
A player's identity is the key in their own PC's `profiles/<profile>.key`. If they lose it, they
come back as a new player (their old profile and records stay on the server under the old identity).
Players should back up that folder themselves.
