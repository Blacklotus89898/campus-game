# Campus Game

A low-poly, open-world multiplayer game set on a fictional university campus. Walk, drive and climb across a campus built from real map data, then play team shooters, party modes and zombie waves with friends or with bots.

Built with **Godot 4.7** and GDScript. Current version: **0.34.1** (playable prototype, Windows 64-bit).

## Features

- **The whole campus.** About 160 buildings generated from OpenStreetMap data. Three of them (a museum, a library and an arts hall) have floors, stairs, doors, windows and furniture you can walk through. Roof ramps, cover props and drivable cars are placed across the map.
- **Online multiplayer.** The host is authoritative. Players join with a room code. The game has lag compensation, interpolation for remote players, a version handshake, basic anti-cheat move checks and rejoin after a drop.
- **Bots in every mode.** They find paths across the campus, climb stairs, hold upstairs windows, throw grenades and play each party mode by its own rules.
- **Game feel.** Animated characters holding their weapons, hit-direction arrows, camera shake, headshots, a kill cam, multi-kill callouts, and sound effects and music generated in code.
- **Progression.** XP and levels across sessions, with hats unlocked by level.
- **Settings.** Rebindable keys, controller support, mouse and field-of-view options, and video options (fullscreen, vsync, shadows, FPS cap, 3D resolution).

## Game modes

| Mode | Summary |
|---|---|
| **Strike** | Two teams, round-based, with a bomb. Earn money, buy weapons and grenades (smoke, flash, fire, decoy), place walls, plant or defuse the bomb. First to 7 rounds wins and the teams swap sides at half time. |
| **Zombie waves** | Players and bot teammates survive growing waves of zombies: walkers, runners, brutes, and a boss every fifth wave. |
| **Paintball** | Free for all. Every hit scores. |
| **King of the Hill** | The player nearest the centre of the ring scores, at double rate when alone in it. Hits shove opponents away. |
| **Tag** | Whoever is "it" passes it on with a hit. Everyone else scores while they stay free. |
| **Gun game** | Every hit moves you to the next weapon. A hit with the last one wins the round. |
| **Magic** | Lightning bolts, fireballs, delayed blasts, stone walls, dashes and power-up runes. |

## Getting started

### Play a build

1. Download the Windows zip from the [Releases](https://github.com/Blacklotus89898/campus-game/releases) page, unzip it, then run `CampusGame.exe`. If Windows SmartScreen warns you, choose **More info → Run anyway**.
2. Enter a name, then choose one of:
   - **Solo** to play on your own, with bots if you pick a bot count.
   - **Host** to start a game, then share the room code shown on the menu.
   - **Join** to enter a room code or the host's address.
3. Everyone in the game must run the same version.

**Internet play:** the game has no built-in relay server. Players on the same network connect directly. Over the internet, either the host forwards the UDP port (7777 by default), or everyone joins the same [Tailscale](https://tailscale.com) or ZeroTier network.

### Run from source

Requirements: [Godot 4.7.2](https://godotengine.org/download) (standard build).

```sh
git clone https://github.com/Blacklotus89898/campus-game.git
cd campus-game
godot --path .                       # play
godot --headless --path . --editor --quit   # re-import after adding a class_name
```

### Build for Windows

Install the Godot 4.7.2 export templates, then run:

```sh
tools/build.sh <version> "<release notes>"
```

The script runs the test suite, sets the version, exports `build/CampusGame.exe` and packages a zip with a README for players.

## Controls

| Action | Keyboard / mouse | Controller |
|---|---|---|
| Move / look | WASD / mouse | Left stick / right stick |
| Run (drift in a car) | Shift | |
| Jump (brake in a car) | Space | A |
| Shoot / aim | Left click / right click | RT / LT |
| Crouch | Ctrl | |
| Dash | C | |
| Enter or exit a car | E | Y |
| Use (plant, defuse) | F | X |
| Throw grenade | G | LB |
| Place wall | Q | RB |
| Knife | X | |
| Map ping | B | |
| Buy (Strike warm-up) | 1–9 | D-pad |
| Big map / scoreboard | N / Tab | D-pad / Back |
| Chat / team chat / radio | Enter / Shift+Enter / V | |
| Menu / fullscreen | Esc / F11 | Start |

You can rebind every key from the in-game settings menu.

## Development

### Tests

```sh
godot --headless --path . --script res://tests/run_tests.gd
ONLY=zombies,boss_doors godot --headless --path . --script res://tests/run_tests.gd   # a subset
```

The suite has about 4,300 checks, from pure rules up to multi-peer network games run in one process (`tests/net_harness.gd`).

To watch a bot-only match with no players:

```sh
godot --headless --path . --script res://tools/bot_match.gd -- --rounds=4 --bots=3 [--zombies | --mode=paint|hill|tag|guns|magic]
```

### Project layout

```
scripts/     game code
  main.gd          menu and lifecycle
  game.gd          the world in play: HUD, effects, spawns
  network.gd       NetSession: host-authoritative session; RPC modules in net_*.gd
  strike.gd        Strike and zombie rules (pure)
  party.gd         party mode rules (pure)
  bot.gd           bot behaviour; bot_nav.gd for grid pathfinding
  interior.gd      walk-in buildings
  world.gd         terrain and buildings from data/campus.json
tests/       test suite and network harness
tools/       build script, map converter, bot match, screenshot tools
data/        campus map data generated from OpenStreetMap
docs/        design specs and milestone plans
```

Rules live in pure classes that the tests call directly. Every RPC lives in `NetSession` or one of its fixed-name child modules, so the RPC paths exist on every peer. `CLAUDE.md` holds detailed architecture notes and a changelog for each version.

### Regenerating the map

```sh
python -I tools/osm_to_campus.py data/osm_raw.json data/campus.json
```

## Credits

Map data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors, available under the ODbL. The university in the game is fictional.

## License

The code is released under the [MIT License](LICENSE). The map data in `data/` is derived from OpenStreetMap and stays under the [ODbL](https://opendatacommons.org/licenses/odbl/).
