# Milestones 3 and 4: multiplayer, then paintball + ramming (approved 2026-12-05)

Decision: mischief direction. Cartoon only: paint, stun, points. No deaths, gore or real weapons. Private friends prototype; no real names or logos.

## Milestone 3: multiplayer base
- Main menu: Host, Join + address box, name field. UDP 7777, 2 to 6 players, host plays too. Godot ENet.
- Each player moves their own character; the host owns the world and the roster.
- Synced: position, facing, name, in-car state. Cars: host spawns a few; first to press E drives; in-use cars cannot be taken; no passengers.
- Disconnect frees the car. Host quits: everyone returns to the menu with a message.
- Tests: two peers in one process over 127.0.0.1.
- Not yet: voice/text chat, passengers, cheat protection, dedicated server.

## Milestone 4: paintball and ramming
- Left click fires a marker at the crosshair, on foot. Cooldown, small hopper that refills.
- Hit: splat (screen splash, 3 s slowed, no shooting), shooter +1. Splats stay as capped (~200) decals.
- Ram: car over 6 m/s hits a player on foot: knocked a few metres, 2 s stun, driver +1. Slower: small nudge only. Cars take no damage.
- A player can be scored on once per 3 s. Tab shows scores. Host decides every hit and point.
- Not yet: rounds, respawn spots, pickups, car-to-car crashes, sound.
