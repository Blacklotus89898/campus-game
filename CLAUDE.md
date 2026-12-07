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
- v0.6-0.7: ramming, scoreboard (Tab), rounds, bullets (tracers/holes, visuals only).
- v0.8.0 Strike mode (CS-style): `Strike` (scripts/strike.gd) = pure rules (teams, warm-up/live/over, hp, plant/defuse bomb, 7 wins, side swap). Host menu checkbox / `--strike`; `--team=blue|orange`. Net: `_rpc_strike`, `_rpc_use` (F), `_rpc_team` (T, warm-up), walls (Q, 3/round, cap 24). Space = jump, camera can aim up. Ramps now reach every building (`Ramps.SLOPES`). Sites A/B in `Game._make_sites`.
- v0.9: `Sfx` (sounds made in code), hit marker, kill feed, lag compensation (`NetSession.history`/`pos_at`), drivers exposed in Strike, wall placement limits (`Game.wall_blocked`).
- v0.10: `Weapon` table (pistol/rapid/scatter, spread, pellets), `Strike.money/weapon/buy/heal`, buy keys 1-3 in warm-up, health packs (`Game.pack_spots`, `NetSession.host_check_packs`). Single test file: `ONLY=name "$GD" ... run_tests.gd`.
- v0.11: `Cover.plan` props. v0.12: `RoomCode` (join box takes code or address, `Main.resolve_target`), `NetSmoother` (remote players/cars drawn 0.1 s behind; teleports snap on the next physics step: moving a body outside a physics step does not reach the physics server), ping (`_rpc_ping`).
- v0.13: `Chat` (clean, flood `Gate`, `RADIO`, static `Chat.typing` blocks keys), `NetSession.host_chat` (team chat only to the team), site distances on the HUD.
- v0.14: `Settings` (static, user://settings.cfg, rebinding via `apply_keys`) + `SettingsPanel` (menu + Esc pause in Game); `Minimap` (`to_map`, `Game.minimap_blips`: no enemies in Strike; N big map); `Throwable` (host computes the flight, `_rpc_throw`, every peer animates then `NetSession.detonate`; `Strike.utility`, buy 4/5, G); small area (`Strike.small`, `Game.small_area_of/clamp_to_area`); bots (`Bot` brain + `BotNav` grid A*, host only, `NetSession.bots`, `host_fill_bots`, ids from 1.9e9, sent to clients as normal remotes).
- v0.15: version handshake (raw `CGV:`/`CGX:` packets before hello, `NetSession.verified`), `move_ok` speed/teleport check (`check_moves`, off in NetHarness; test_anticheat turns it on), video settings + saved profile in `Settings` (`Settings.file`: tests use a separate file), icon.png.
- v0.16: `Sfx` footsteps/engine/skid/music; right-mouse aim (`FollowCamera.aiming`, `Paint.AIM_SPREAD`); host refuses shots the shooter's eye cannot see (`host_fire` eye ray); bomb carrier (`Strike.carrier`, `try_pick_up`, `NetSession.host_track_bomb`); `Strike.stats`/`mvp`; first-game tips (`Game.TIPS`, `Settings.tips_done`); bots throw (`Bot.best_lob`) and aim worse with range; `Ramps.plan` picks the least overlap (+ narrow width); `Party` modes (paint/hill/tag, `--mode=`); controller (`InputSetup.add_pad`); rejoin (`NetSession.departed`, `Main.rejoin`). Bot-only match check: `"$GD" --headless --path . --script res://tools/bot_match.gd -- --rounds=4 --bots=3`.
- v0.17: `Weapon.BURST`/`SNIPER` (`burst`/`burst_gap` in `Paint.Hopper`, `aim_spread`, `zoom`; `Weapon.spread_of`/`aim_zoom`), `Strike.BUY_SMOKE/FLASH` now 5/6 (keys 6/7); free modes pick weapons (`NetSession.free_weapons`, `weapon_of`, `_rpc_weapons`). `Player` jumps: coyote/buffer/short hop/air accel; `try_mantle` climbs ledges up to `MANTLE_MAX` 2 m counted from the last floor (Strike walls 2.5 m stay unclimbable). Bot-match after: rounds split 3-2.
- v0.18: headshots (`Player.head_line`, top 22 %; `Paint.HEAD_MULT` x2 in `host_fire`; `head` flag on `_rpc_shot`/`_rpc_kill`, gold X marker, `Sfx` "head"); crouch (hold Ctrl, `Player.set_crouch`, `CROUCH_HEIGHT`, slower, no run/jump, `Paint.CROUCH_SPREAD`; on foot the state `speed` field carries 1.0 when crouching); `ScopeOverlay` (sniper aim) and look sensitivity scaled by zoom.
- v0.19: knife (X, `NetSession.host_melee`, Strike only, 40 dmg, 2.4 m, 0.7 s gap, `_rpc_melee`); map pings (B, `host_mark`, team only in Strike, 1 s gap, `Game.pings`, minimap `!`); kill cam (`Game.on_killed_by`, 3 s on the killer); `Strike.stats` now has damage + headshot kills (index 4, 5; `top_damage`); crouching is silent. `tests/test_bots.gd` "picks up the dropped bomb" is flaky in the full run.
- v0.20: fire grenade (`Strike.FIRE`, buy 8 = `BUY_FIRE`, $400; `NetSession.fires` [centre, ends, thrower], `host_burn` every `Throwable.FIRE_TICK`, `Strike.burn` works after the thrower died, no friendly fire; smoke douses fire, `Throwable.doused`; `Game.add_fire`/`fire_nodes`); bots buy it and walk out of fires. `_host_kill` books kills for knife and fire. Bot match ignores bots holding a site.
- v0.21: gun game (`Party.GUNS`, `LADDER`, `HITS_PER_GUN`, `GUN_WIN`; the gun follows the score: `NetSession.weapon_of` -> `Party.gun_for`, no buying; `_host_gun_level` ends the round). GDScript lambdas copy captured locals: keep a counter a test lambda changes in an array.
- Not done: splitting game.gd / network.gd (pure refactor; do it with a playtest checkpoint). Internet play without Tailscale needs a relay or port forwarding (no NAT punch-through).
- Next: ask the user. Real-exe check: `build/CampusGame.exe --headless -- --host=7781 --strike --report=9` plus a `--join=CODE --report=6` copy. (old line: 0.9 sound/hit feedback, 0.10 weapons/pickups, 0.11 cover, 0.12 easy join/lag, 0.13 chat.

## Windows build
Templates are installed (4.7.2). Export: `"$GD" --headless --path . --export-release "Windows Desktop" build/CampusGame.exe`, then zip with a README (see build/README.txt, not committed). Re-send after every change: versions must match. After every build, also copy build/next/CampusGame.exe over build/CampusGame.exe (the user playtests that one; close running copies first).
