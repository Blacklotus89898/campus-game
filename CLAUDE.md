# Campus Game

Godot 4.7.2, GDScript. Low poly open-world game in a fictional university. Never use the real university's name or crest.
Design and plan: `docs/superpowers/`. Local repo only.

GD="C:/Users/songy/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.7.2-stable_win64_console.exe"

- Play: `"$GD" --path .`
- Import (after adding a class_name): `"$GD" --headless --path . --editor --quit`
- Test: `"$GD" --headless --path . --script res://tests/run_tests.gd`

Tests drive controllers through `step()`; turn off the node's own physics processing first.

Map: `python -I tools/osm_to_campus.py data/osm_raw.json data/campus.json`. Do not copy OSM names into the game (many contain the real university name). Terrain is `World.height`.
