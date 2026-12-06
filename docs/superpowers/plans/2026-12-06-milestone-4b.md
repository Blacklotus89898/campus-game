# Milestone 4b: paintball (plan)

Spec: docs/superpowers/specs/2026-12-05-milestone-3-4-design.md (Milestone 4, shooting part). Host decides every hit and point. Scoreboard (Tab) and ramming are 4c; 4b only shows scores in the roster label.

Decisions: left click fires on foot only; a shot is a host-side raycast from the camera ray (instant paint, drawn as a short tracer); hopper 8 shots, cooldown 0.25 s, +1 shot per 0.5 s; hit = victim slowed to 40% and cannot shoot for 3 s, shooter +1, same victim scores at most once per 3 s; splats on walls are flat discs (cap 200, oldest removed).

## Task 1: `Paint` rules (scripts/paint.gd, tests/test_paint.gd)
Pure, time passed in as seconds. `Paint.Hopper` (`try_fire(now: float) -> bool`, `shots(now) -> int`), constants COOLDOWN, HOPPER_SIZE, REFILL, SLOW_TIME, SLOW_FACTOR, SCORE_GAP, RANGE=80, MAX_ORIGIN_DISTANCE=15. `Paint.ScoreGate.try_score(victim: int, now: float) -> bool`.
Tests: 8 shots then refused; cooldown refuses a second shot at +0.1 s; refill gives 1 shot after 0.5 s; gate allows victim at t=0, refuses at 2.9, allows at 3.0; other victim unaffected.

## Task 2: Player hit state (scripts/player.gd)
`slow_left: float`, `hit_by(color: Color) -> void` (sets slow_left = SLOW_TIME, body tinted shooter colour), `can_shoot() -> bool`, speed factor applied in `step`, tint restored when slow ends.
Tests: planar speed while slowed is 40%; can_shoot false then true after 3 s of steps; colour restored.

## Task 3: firing over the network (scripts/network.gd, game.gd, input_setup.gd)
Input action `fire` = left mouse. `Game.try_fire()` on foot, local hopper check, sends `net.request_fire(from: Vector3, dir: Vector3)`. Host `host_fire(sender, from, dir)`: sender known, on foot, hopper OK, not slowed, origin within 15 m of sender's last position, dir normalised; raycast 80 m (exclude shooter); victim = player collider hit; score gate; broadcast `_rpc_shot(shooter, from, to, normal, victim, score)`. All peers `apply_shot`: tracer, splat disc (cap 200, shooter colour), `hit_by` on victim, update `NetSession.scores`. Roster label shows scores.
Tests (harness): client fires at host player 10 m ahead -> host score 1 for client, host player slowed on both peers; second shot within 3 s no extra point; shot at a wall makes a splat on both peers; stunned shooter refused; bad direction (zero vector) and far origin refused; splat cap 200.

## Task 4: HUD and build
Crosshair, hopper pips, hit flash for the victim; version 0.5.0 (main.gd + export_presets.cfg), CLAUDE.md note, README controls, export to build/next, zip, smoke test.
