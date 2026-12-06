# Milestone 4a: ramps, car colours, drift (approved 2026-12-06)

Order of the remaining work: 4a (this), 4b paintball, 4c ramming + scoreboard. Each step ends with a new zip (bump `Main.VERSION` and export_presets.cfg); everyone must run the same version.

## Ramps
- Wedge ramps up to the flat roofs of three low buildings: the Arts building, the lower library block, the Redpath Museum (all ~11 m), plus one near the start.
- Gentle enough for the car to drive up (floor_max_angle default 45 degrees; aim for about 20). Roofs are already solid (trimesh), so you can drive and walk on them. Falling off the edge is allowed.
- Built deterministically from data, so every peer has the same ramps. Tune after playtest.

## Car colours
- Menu: pick 1 of 8 colours; tints the character, later the paint splats, and the car while driving it. Synced in the hello handshake and roster.
- The 3 cars have base colours (red, blue, yellow); a car returns to its base colour when parked. Other players see the driver's colour.

## Drift
- Hold Shift while driving and steering: lower grip, so heading and travel direction diverge. Space stays a full brake. Shift only runs on foot, no clash.
- Tests: drifting makes heading differ from velocity direction; normal driving does not.
- Not yet: skid marks, tyre smoke.

## Then
4b paintball and 4c ramming as in 2026-12-05-milestone-3-4-design.md (host decides every hit and point).
