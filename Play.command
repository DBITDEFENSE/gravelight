#!/bin/sh
# CLAUDE ZOMBIES on macOS: this is the Play.bat of an Apple silicon Mac. Double-click it in Finder, or run
# ./Play.command from a terminal. One Front travel, joined starts and practice shortcuts; the main menu opens
# every regular page. No cutscene plays here: the story cutscenes play in Campaign, and Extras > Cutscenes
# replays every one. The dev launcher (a button for every map, set-piece and test) is DevLauncher.bat, which
# is still Windows only. The game writes its log to logs/game_last.log (and the usual user log folder).
set -u
cd "$(dirname "$0")" || exit 1

. tools/env.sh   # GODOT, per OS, with tools/local_paths.env overriding

if [ ! -x "$GODOT" ]; then
	echo "Godot 4.7.2 was not found. Looked for:"
	echo "  $GODOT"
	echo
	echo "Download Godot_v4.7.2-stable_macos.universal.zip from"
	echo "  https://github.com/godotengine/godot/releases/tag/4.7.2-stable"
	echo "and put the app in /Applications (naming it \"Godot 4.7.2.app\" lets a 4.8 sit beside it),"
	echo "or set GODOT=<path to the binary> in tools/local_paths.env."
	exit 1
fi

# The models, textures and sound live in Git LFS. Without it the checkout holds pointer files and the game
# starts with nothing drawn, which is a confusing way to find out. Check one asset rather than every one.
_lfs_probe=$(git -C . lfs ls-files -n 2>/dev/null | head -1)
if [ -n "${_lfs_probe:-}" ] && [ -f "$_lfs_probe" ] && head -c 40 "$_lfs_probe" 2>/dev/null | grep -q "version https://git-lfs"; then
	echo "The Git LFS assets are still pointer files. Run:"
	echo "  git lfs install && git lfs pull"
	exit 1
fi

mkdir -p logs

# A fresh checkout has no import cache: Godot builds one for every asset, which on this project is about
# 24,000 files and several minutes. Doing it here, once, beats a first launch that looks like a hang.
if [ ! -d .godot ]; then
	echo "First run: importing assets. This takes a few minutes and happens only once."
	"$GODOT" --headless --path . --import || exit 1
fi

# The default safe renderer, as Play.bat does: two map startup crashes occurred with experimental threading on.
exec "$GODOT" --path . --log-file logs/game_last.log res://gravelight/ui/main_menu.tscn -- --one-front
