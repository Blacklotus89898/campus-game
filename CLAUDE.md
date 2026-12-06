# Campus Game

Godot 4.7.2, GDScript. Low poly open-world game in a fictional university. Never use the real university's name or crest.
Design and plan: `docs/superpowers/`. Local repo only.

GD="C:/Users/songy/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.7.2-stable_win64_console.exe"

- Play: `"$GD" --path .`
- Import (after adding a class_name): `"$GD" --headless --path . --editor --quit`
- Test: `"$GD" --headless --path . --script res://tests/run_tests.gd`

Tests drive controllers through `step()`; turn off the node's own physics processing first.

Map: `python -I tools/osm_to_campus.py data/osm_raw.json data/campus.json`. Do not copy OSM names into the game (many contain the real university name). Terrain is `World.height`.

## Multiplayer (milestone 3)
- `Main` (main.tscn) = menu: Host / Join / Solo. `Game` is the world; tests build `Game` directly.
- Every `@rpc` is in `scripts/network.gd` (`NetSession`, node `Game/Net`). Host owns roster and car drivers; clients send state to the host at 20 Hz; the host sends snapshots. Client joins by `hello`, then gets a snapshot.
- Host logic is plain functions with `sender` as an argument (`host_enter`, `host_exit`, `handle_state`); never trust ids from RPC arguments.
- Remote players and non-driven cars are puppets (`puppet`, `net_pos`, `net_yaw`). Always use the node's own `multiplayer`, not `get_tree().get_multiplayer()`.
- Tests run several peers in one process: `tests/net_harness.gd` (SubViewport per peer with its own world and `set_multiplayer`). Ports 17777+ on 127.0.0.1.
- Milestone 4a (v0.4.0): `Palette` = 8 colours (index synced in hello/snapshot/joined, host clamps; `NetSession.colors`); `Ramps` builds roof ramps from map data (slope/length constants at the top); drift = Shift in `Car.step(..., drifting)` (`GRIP`, `DRIFT_GRIP`, `DRIFT_TURN`).
- Milestone 4b (v0.5.0): paintball. Left click fires from the camera ray; `NetSession.host_fire(sender, from, dir, at)` validates and decides (raycast, `Paint.Hopper`, `Paint.ScoreGate`), then `_rpc_shot` -> `apply_shot` on every peer (tracer, splat cap 200, `Player.hit_by` slows 3 s). Rules/constants in `scripts/paint.gd`. Scores in `NetSession.scores` (roster label; Tab scoreboard is 4c).
- Next: milestone 4c (ramming + scoreboard), see docs/superpowers/specs/2026-12-05-milestone-3-4-design.md. Host decides every hit and point.

## Windows build
Templates are installed (4.7.2). Export: `"$GD" --headless --path . --export-release "Windows Desktop" build/CampusGame.exe`, then zip with a README (see build/README.txt, not committed). Re-send after every change: versions must match. After every build, also copy build/next/CampusGame.exe over build/CampusGame.exe (the user playtests that one; close running copies first).
