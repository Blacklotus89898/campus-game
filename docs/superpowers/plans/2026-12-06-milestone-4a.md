# Milestone 4a Implementation Plan (ramps, car colours, drift)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add roof ramps, 8 player/car colours synced over the network, and Shift-drift, then ship v0.4.0.

**Architecture:** `Ramps` (new, static, deterministic from `data/campus.json`) builds wedge StaticBody3Ds that `World.build()` adds. `Palette` (new) holds the 8 colours. Colour index travels in `_rpc_hello` / `_rpc_snapshot` / `_rpc_joined`; the host stores it in `NetSession.colors`. `Car.step` gets an optional `drifting` argument and a `travel` vector that lags the heading.

**Tech Stack:** Godot 4.7.2, GDScript, headless tests in `tests/`.

**Spec:** `docs/superpowers/specs/2026-12-06-milestone-4a-design.md`

## Global Constraints
- Never use the real university's name or crest; no OSM names in the game.
- Ramps: car must be able to drive up; slope about 20 degrees, never above 30 (`floor_max_angle` is 45).
- 8 colours; the 3 cars have base colours red, blue, yellow and return to them when parked.
- Space stays a full brake. Shift = run on foot, drift in a car. No skid marks or smoke.
- Host owns the roster. Never trust ids from RPC arguments; clamp colour index to 0..7.
- Tests: `"$GD" --headless --path . --script res://tests/run_tests.gd`; after adding a `class_name`, run the import command from CLAUDE.md first.
- Version bump to `0.4.0` in `scripts/main.gd` (`VERSION`) and `export_presets.cfg` (`file_version`, `product_version`).

## Review Focus
- Client sends colour index 99 or -1: host clamps it to a valid colour.
- Player leaves while driving a coloured car: the car goes back to its base colour.
- Ramp footprint overlaps another building or the roads' start area: ramp is moved to another side or skipped, never inside a wall.
- Drifting at low speed (< 6) or while braking: behaves like normal driving, no sliding.
- Solo play (no network): colour from the menu still applies to player and car.

## File structure
- Create `scripts/palette.gd` (`class_name Palette`): the colours.
- Create `scripts/ramps.gd` (`class_name Ramps`): ramp geometry and placement.
- Modify `scripts/car.gd`: `base_color`, `set_color`, drift.
- Modify `scripts/world.gd`: call `Ramps.build_all`.
- Modify `scripts/game.gd`: `local_color`, car base colours, remote colours.
- Modify `scripts/network.gd`: colour in hello/snapshot/joined, `apply_driver` tints car.
- Modify `scripts/main.gd`: colour picker, version.
- Tests: `tests/test_ramps.gd`, `tests/test_palette.gd`, extend `tests/test_car.gd`, `tests/test_net.gd`.

---

### Task 1: Palette and car tint

**Files:** Create `scripts/palette.gd`, `tests/test_palette.gd`; modify `scripts/car.gd`, `scripts/game.gd`.

**Interfaces:**
- Produces: `Palette.COLORS: Array[Color]` (8 entries, first three red, blue, yellow), `Palette.NAMES: Array[String]`, `static Palette.clamp_index(i: int) -> int` (returns 0 if out of 0..7).
- Produces: `Car.base_color: Color`, `Car.set_color(c: Color) -> void` (tints the body mesh material), `Car.reset_color() -> void` (back to `base_color`).
- Produces: `Game.local_color := 0` (palette index of this player).

- [ ] **Step 1: Write `tests/test_palette.gd`** asserting: `Palette.COLORS.size() == 8`, all distinct; `clamp_index(99) == 0`, `clamp_index(-1) == 0`, `clamp_index(5) == 5`; a built `Game` has `cars[0..2]` with base colours `COLORS[0..2]`; `car.set_color(Color.GREEN)` changes the body material albedo; `reset_color()` restores it.
- [ ] **Step 2: Run tests, expect FAIL** (Palette missing).
- [ ] **Step 3: Implement** `Palette`; in `Car._ready` keep a reference to the body mesh's material (`body_material`) and have `set_color` set its `albedo_color`; in `Game._ready` set `c.base_color = Palette.COLORS[i]` and `c.reset_color()` per car (cars are created before `add_child`, so apply in `Car._ready` from `base_color`). Import first (`--editor --quit`).
- [ ] **Step 4: Run tests, expect PASS.**
- [ ] **Step 5: Commit** `feat: palette and car tint`.

### Task 2: Colour choice over the network

**Files:** Modify `scripts/network.gd`, `scripts/game.gd`, `scripts/player.gd` (only if colour must be set after `_ready`; prefer setting `p.color` before `add_child` as `add_remote` does), `tests/test_net.gd`.

**Interfaces:**
- Consumes: Task 1 `Palette`, `Car.set_color`, `Car.reset_color`, `Game.local_color`.
- Produces: `NetSession.colors: Dictionary` (id -> palette index); `NetSession.local_color_index` is not needed: use `game.local_color`.
- Changes: `_rpc_hello(player_name: String, color: int)`, `_rpc_snapshot(roster, colors: Dictionary, drivers, transforms)`, `_rpc_joined(id: int, player_name: String, color: int)`; `Game.add_remote(id: int, display_name: String, color_index := -1)` (when -1 falls back to the old id-hash colour).
- `apply_driver(idx, id)`: if `id != 0` tint car with `Palette.COLORS[colors.get(id, 0)]`, else `reset_color()`. For the host's own id use `game.local_color`; `names[1]` and `colors[1]` are set in `host()`.

- [ ] **Step 1: Write failing tests in `tests/test_net.gd`:** host sets `local_color = 3`, client `a.local_color = 5` before joining; after join `host.remotes[a_id]` colour equals `Palette.COLORS[5]` and `a.remotes[1]` equals `COLORS[3]`; when `a` drives car 0, `host.cars[0]` and `a.cars[0]` body colour equals `COLORS[5]`; after `a` exits, both return to `COLORS[0]`. Add a test calling the host-side hello handler with colour 99 and asserting `colors[id] == 0` (extract the host part of `_rpc_hello` into `host_hello(sender: int, name: String, color: int)` like `host_enter`).
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** the signature changes above; `NetSession.join` passes `game.local_color` via `_on_connected`; clamp with `Palette.clamp_index` in `host_hello`; clean `colors` entries in `_on_peer_left` and `leave()`.
- [ ] **Step 4: Run all tests, expect PASS.**
- [ ] **Step 5: Commit** `feat: sync player and car colours`.

### Task 3: Colour picker in the menu

**Files:** Modify `scripts/main.gd`, `tests/test_main.gd`.

**Interfaces:**
- Consumes: `Palette`, `Game.local_color`.
- Produces: `Main.color_index := 0`; menu row of 8 flat colour buttons under the name box; clicking sets `color_index` and highlights the choice. `_begin()` sets `game.local_color = color_index` before `add_child(game)` and `Player.color = Palette.COLORS[local_color]` is applied in `Game._ready`. Command line option `--color=N`.

- [ ] **Step 1: Failing test:** build `Main`, call `main.pick_color(4)`, `main.start_solo()`, assert `main.game.local_color == 4` and `main.game.player.color == Palette.COLORS[4]`; `--color=99` via `_run_command_line` ends up clamped.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** `pick_color(i: int)` and the button row.
- [ ] **Step 4: Run tests, expect PASS.**
- [ ] **Step 5: Commit** `feat: colour picker on the menu`.

### Task 4: Drift

**Files:** Modify `scripts/car.gd`, `tests/test_car.gd`.

**Interfaces:**
- Changes: `Car.step(throttle, steer, braking, delta, drifting := false)`; `_physics_process` passes `Input.is_action_pressed("run")` for a driven car.
- Produces: `Car.travel: Vector3` (planar velocity direction * speed), constants `GRIP := 30.0`, `DRIFT_GRIP := 3.0`, `DRIFT_TURN := 1.2`, `DRIFT_MIN_SPEED := 6.0`.
- Behaviour: drift is active only if `drifting and not braking and absf(speed) >= DRIFT_MIN_SPEED`. Drift multiplies turn rate by `DRIFT_TURN`. Each step `travel = travel.lerp(forward * speed, 1 - exp(-grip * delta))` with `grip = DRIFT_GRIP` when drifting else `GRIP`; on floor `velocity = travel` (planar part), airborne keeps the existing branch; on wall hit or brake-park reset `travel = forward * speed`. Tune constants only to satisfy the tests below.

- [ ] **Step 1: Failing tests** in `tests/test_car.gd` (flat ground, car at speed 15, steering left, 30 frames): with `drifting=true` the angle between `-basis.z` and `travel` is > 20 degrees; with `drifting=false` it is < 5 degrees; with `drifting=true` but `speed = 3.0` it is < 5 degrees; with `braking=true` and `drifting=true` the car stops (speed 0 within 120 frames); after drifting then 2 s straight with `drifting=false`, angle < 2 degrees.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** as described.
- [ ] **Step 4: Run all tests** (the existing wall and slope tests must still pass), expect PASS.
- [ ] **Step 5: Commit** `feat: drift with Shift`.

### Task 5: Ramps

**Files:** Create `scripts/ramps.gd`, `tests/test_ramps.gd`; modify `scripts/world.gd` (`build()`: `add_child` each ramp from `Ramps.build_all(data, self)`), `scripts/game.gd` HUD text (add "Shift drift").

**Interfaces:**
- Produces: `static Ramps.wedge(base: Vector3, dir: Vector2, length: float, width: float, top_y: float) -> StaticBody3D`: a wedge whose low end is at `base` (ground height), rising along `dir` (unit XZ) to `top_y` at `base + dir * length`; trimesh collider; name `"Ramp..."`.
- Produces: `static Ramps.footprint(base, dir, length, width) -> PackedVector2Array` (4 corners, for overlap checks).
- Produces: `static Ramps.build_all(data: Dictionary, world: World) -> Array[StaticBody3D]`. For kinds `arts`, `museum`, `library_low`: find the building's body (`body.get_meta("top")`), try sides east, west, south, north in that order; the side's start is the outline edge at the bounding-box centre of that side; ramp length `L = (top - World.height(start)) / tan(deg_to_rad(20))` (about 30 m), width 6; take the first side whose footprint does not intersect any other building outline (`Geometry2D.intersect_polygons`) or the portico zone (6 m in front of the south edge for arts and museum); skip with `push_warning` if none fit. Plus one stunt ramp near the start: `base` about 12 m from `Game.SPAWN` on open street, rise 3 m, length 12, name `RampStart`. Pure data in, no randomness.

- [ ] **Step 1: Failing tests:** `Ramps.wedge` slope: height of a ray cast down at the middle of the ramp is `top_y / 2` +- 0.2; `build_all` returns 4 ramps; each ramp's slope angle (atan(rise/length)) <= 30 degrees; no ramp footprint intersects any building outline other than its own; every ramp top is within 0.1 m of its building's `top` meta; in a built `Game`, a car started at a ramp base driving along `dir` with `step(1,0,false,dt)` for 300 frames ends with `position.y > top_y - 1.0` (reaches the roof) for the `ArtsHall` ramp; `RampStart` is within 40 m of `Game.SPAWN`.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** `Ramps` and the `World.build()` hook (ramps added after buildings; keep the building mesh untouched).
- [ ] **Step 4: Run all tests, expect PASS.** If the driving test fails because of the terrain slope, lengthen the ramp rather than loosening the assertion.
- [ ] **Step 5: Commit** `feat: roof ramps`.

### Task 6: Playtest build

**Files:** Modify `scripts/main.gd` (`VERSION := "0.4.0"`), `export_presets.cfg`, `build/README.txt` (not committed) and `CLAUDE.md` (milestone 4a note, drift key, Palette/Ramps one-liners).

- [ ] **Step 1: Bump version** in the three places; run the full test suite, expect `0 failures`.
- [ ] **Step 2: Export** to `build/next/CampusGame.exe` (the main exe may be locked), zip with README as `build/CampusGame-v0.4.0-windows.zip`.
- [ ] **Step 3: Smoke test:** run `build/next/CampusGame.exe -- --host --report=5` and a second copy `--join=127.0.0.1 --color=3 --report=5`; both REPORT lines show 2 players.
- [ ] **Step 4: Commit** `build: version 0.4.0`; tell the user to playtest ramps (reach each roof, tune length/width), colours and drift feel; constants live in `Car` and `Ramps`.
