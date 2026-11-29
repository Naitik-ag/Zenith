#!/bin/zsh
# Screenshot one of Zenith's windows with transparency (no desktop behind it).
#   Tools/dev/shot_window.sh <out.png> <min-height> <delay-s> [app launch args…]
# min-height picks the window: 300 for Settings/welcome (layer 0 windows), 100 for the island stage.
# Examples:
#   Tools/dev/shot_window.sh /tmp/settings.png 300 4 -ZenithOpenSettings YES -ZenithSettingsTab utilities
#   Tools/dev/shot_window.sh /tmp/panel.png 100 5 -ZenithPreviewExpanded YES -ZenithAllowCapture YES -islandMaterial black
#   Tools/dev/shot_window.sh /tmp/hud.png 100 2.6 -ZenithPreviewLevel 0.62 -ZenithAllowCapture YES -islandMaterial black
# The island hides from capture unless -ZenithAllowCapture YES. Peeks and previews are short-lived:
# tune the delay, or take a burst. Crop with: sips -c <h> <w> --cropOffset <y> <x> (an offset of "0 0" is ignored).
cd "$(dirname "$0")/../.."
out=$1; minh=$2; delay=$3; shift 3
pkill -x Zenith; sleep 1
open -n build/dd/Build/Products/Debug/Zenith.app --args "$@"
sleep $delay
WID=$(swift -e "import CoreGraphics; let l = CGWindowListCopyWindowInfo(.optionOnScreenOnly, 0) as! [[String:Any]]; for w in l where (w[\"kCGWindowOwnerName\"] as? String) == \"Zenith\" { let b = w[\"kCGWindowBounds\"] as! [String:Any]; if (b[\"Height\"] as! Double) > $minh { print(w[\"kCGWindowNumber\"]!) } }" 2>/dev/null | head -1)
[[ -z $WID ]] && { echo "no Zenith window taller than $minh pt (screen locked, or the delay missed it)"; exit 1; }
screencapture -x -o -l $WID "$out" && echo "$out"
