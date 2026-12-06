# Milestone 2: campus map, terrain, camera (approved 2026-12-05)

- Area: lower campus, Sherbrooke to Dr. Penfield, McTavish to University.
- Map: OpenStreetMap outlines (credit ODbL) + hand-detailed landmarks: Roddick Gates, Arts Building, Redpath Museum, McLennan library block, lower field.
- Terrain: approximate slope rising toward Mount Royal from a few reference heights; walking and driving follow it.
- Camera: turns with the car, follows on foot, mouse look, scroll zoom; WASD on foot is camera-relative.
- Driving: car tilts with slope and rolls downhill when released.
- No real university name or crest in strings or node names.
- Order: camera, terrain, map, landmarks.

## Approaches
OSM + hand landmarks (chosen); all by hand (slow, drifts); imported 3D city models (licensing, heavy).
