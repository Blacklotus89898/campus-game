# Milestone 1: walk and drive

## Intent
An open-world indie game, a little like GTA, set in a fictional university inspired by a real campus.
This milestone finds out if walking and driving around one campus-like block is fun.

## Goals
- Low poly 3D, camera high behind the player.
- Flat field, a gate, a few block buildings, one surrounding road.
- Walk, run, get in a car, drive, get out.
- Controls: WASD move/drive, Shift run, E in/out, Space brake.
- Done when: walk to the car, drive a lap without passing through walls, get out.

## Not in this milestone
Missions, people, traffic, security chases, real map data, the hill, sound.

## Constraints
- Godot 4.7, GDScript. Unity is the fallback if the user is not satisfied.
- No real university name or crest. Local git repo only; no remote unless asked.
- Open: mischief vs. violence (assistant proposed mischief; user has not answered).

## Approaches
- Map: hand-placed blocks (chosen, fast) vs. generated from OpenStreetMap (accurate, slower).
- Car: arcade script (chosen, easy to tune) vs. built-in vehicle physics (more realistic, harder to tune).

## Left to the builder
Sizes, speeds, colours, scene structure, tests. Shift to run was added by the assistant.
