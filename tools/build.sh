#!/bin/bash
# Usage: tools/build.sh 0.6.0 "what is new"
# Runs tests, bumps the version, exports, zips, and overwrites build/CampusGame.exe (the one the user playtests).
set -e
cd "$(dirname "$0")/.."
V="$1"; NEW="$2"
GD="C:/Users/songy/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.7.2-stable_win64_console.exe"
sed -i "s/VERSION := \"[0-9.]*\"/VERSION := \"$V\"/" scripts/main.gd
sed -i "s/version=\"[0-9.]*\"/version=\"$V\"/" export_presets.cfg
"$GD" --headless --path . --editor --quit >/dev/null 2>&1 || true
OUT=$("$GD" --headless --path . --script res://tests/run_tests.gd 2>&1 | grep "FAIL\|checks\|SCRIPT ERROR" || true)
echo "$OUT"
echo "$OUT" | grep -q " 0 failures" || { echo "TESTS FAILED, not building"; exit 1; }
rm -rf build/next; mkdir -p build/next
"$GD" --headless --path . --export-release "Windows Desktop" build/next/CampusGame.exe >/dev/null 2>&1
[ -f build/next/README.txt ] || true
# README: keep the history of "New in" lines.
touch build/changes.txt
[ -n "$NEW" ] && echo "New in $V: $NEW" >> build/changes.txt
{ sed -e "s/Campus Game v[0-9.]*/Campus Game v$V/" -e '/^New in /,$d' build/README.txt | sed '/^$/N;/^\n$/D'; echo; cat build/changes.txt; } > build/next/README.txt
cp build/next/README.txt build/README.txt
(cd build/next && powershell -NoProfile -Command "Compress-Archive -Force -Path CampusGame.exe,README.txt -DestinationPath ../CampusGame-v$V-windows.zip")
taskkill //F //IM CampusGame.exe >/dev/null 2>&1 || true
sleep 1
cp -f build/next/CampusGame.exe build/CampusGame.exe
echo "BUILT v$V -> build/CampusGame.exe and build/CampusGame-v$V-windows.zip"
