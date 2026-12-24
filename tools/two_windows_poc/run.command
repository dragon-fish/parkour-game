#!/bin/sh
# macOS: ./run.command [path to the Godot binary]
cd "$(dirname "$0")"
G="${1:-$(ls ../../.engine/Godot_*.app/Contents/MacOS/Godot /Applications/Godot.app/Contents/MacOS/Godot 2>/dev/null | head -1)}"
"$G" --path game
