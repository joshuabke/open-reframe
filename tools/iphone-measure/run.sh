#!/bin/sh
# Shotwise. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md
#
# Builds the measuring app, installs it on an iPhone, starts it, and fetches the report.
#   tools/iphone-measure/run.sh [--no-long] [--no-videos] <device id>
# --no-long    leaves out the 40 minutes of 4K
# --no-videos  does not make and copy the test videos that an iPhone may not be able to encode itself (1.2 GB)
#
# The device id is in `xcrun devicectl list devices`. The iPhone has to be unlocked, and somebody has to go to its home
# screen when the app asks for it. Run this in a terminal on the Mac itself: signing needs the unlocked login keychain.
# BUILD_LOCK=<file> holds that lock during each build.
set -eu

usage() { sed -n '4,13s/^# \{0,1\}//p' "$0" >&2; exit 64; }

long=YES
videos=yes
while [ $# -gt 1 ]; do
	case $1 in
	--no-long) long=NO ;;
	--no-videos) videos=no ;;
	*) usage ;;
	esac
	shift
done
case ${1:-} in '' | -*) usage ;; esac
device=$1

here=$(cd "$(dirname "$0")" && pwd)
app=de.joshuaboeke.ShotwiseMeasure
work=$here/.tmp
report=$work/bericht.txt
mkdir -p "$work"
rm -f "$report"

locked() {
	if [ -n "${BUILD_LOCK:-}" ]; then /usr/bin/lockf -k "$BUILD_LOCK" "$@"; else "$@"; fi
}
launch() {
	xcrun devicectl device process launch --quiet --terminate-existing --device "$device" -- \
		"$app" -run "$1" -long "$long"
}
fetch() {
	xcrun devicectl device copy from --quiet --device "$device" --domain-type appDataContainer \
		--domain-identifier "$app" --source Documents/bericht.txt --destination "$report" >/dev/null 2>&1
}
is_running() {
	xcrun devicectl device info processes --quiet --device "$device" --json-output "$work/processes.json" \
		>/dev/null 2>&1 || return 0 # not reachable is not ended
	grep -q 'Measure.app' "$work/processes.json"
}

locked xcodebuild -project "$here/Measure.xcodeproj" -scheme Measure -configuration Release \
	-destination 'generic/platform=iOS' -derivedDataPath "$work/build" -allowProvisioningUpdates -quiet build
xcrun devicectl device install app --device "$device" "$work/build/Build/Products/Release-iphoneos/Measure.app"

if [ $videos = yes ]; then
	kit=$here/MeasureKit
	locked swift build --package-path "$kit" -c release --product measure-tool
	"$(swift build --package-path "$kit" -c release --show-bin-path)/measure-tool" videos "$work/videos"
	for video in "$work"/videos/*.mov; do
		xcrun devicectl device copy to --quiet --device "$device" --domain-type appDataContainer \
			--domain-identifier "$app" --source "$video" --destination "Documents/$(basename "$video")"
	done
fi

launch all
echo "Läuft. Wenn die App es sagt: zum Home-Bildschirm wechseln und nach drei Minuten zurück."
restarts=0
while :; do
	sleep 20
	if fetch; then
		sed -n '2p' "$report"
		if grep -q '^Status: fertig$' "$report"; then break; fi
	fi
	if ! is_running; then
		# The system ended it, perhaps for memory. The report says where, and the rest is still to be measured.
		restarts=$((restarts + 1))
		[ $restarts -le 10 ] || { echo "Die App wird immer wieder beendet." >&2; exit 1; }
		echo "Die App wurde beendet, es geht mit dem Rest weiter."
		launch rest || echo "Start ging nicht, iPhone entsperren." >&2
	fi
done
cat "$report"
echo "Gespeichert: $report"
