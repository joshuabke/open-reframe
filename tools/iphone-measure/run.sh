#!/bin/sh
# Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md
#
# Builds the measuring app, installs it on an iPhone, starts it, and fetches the report.
#   tools/iphone-measure/run.sh [--everything | --search | --no-long] [--no-videos] <device id>
# --everything the search for Cuts, and then what goes on in the background without the GPU. Eight minutes
# --search     only the search for Cuts at 5760x4320, before and now in turn, three minutes. Nobody has to leave the app
# --no-long    leaves out the 40 minutes of 4K
# --no-videos  does not make and copy the test videos that an iPhone may not be able to encode itself (1.2 GB)
#
# The device id is in `xcrun devicectl list devices`. The iPhone has to be unlocked, and somebody has to go to its home
# screen when the app asks for it. Run this in a terminal on the Mac itself: signing needs the unlocked login keychain.
# BUILD_LOCK=<file> holds that lock during each build.
set -eu

usage() { sed -n '4,15s/^# \{0,1\}//p' "$0" >&2; exit 64; }

long=YES
videos=yes
run=all
while [ $# -gt 1 ]; do
	case $1 in
	--no-long) long=NO ;;
	--no-videos) videos=no ;;
	--everything) run=everything videos=no ;;
	--search) run=search videos=no ;;
	*) usage ;;
	esac
	shift
done
case ${1:-} in '' | -*) usage ;; esac
device=$1

here=$(cd "$(dirname "$0")" && pwd)
app=de.joshuaboeke.OpenReframeMeasure
work=$here/.tmp
# A new name for every run: the last report may be from a run of hours.
report=$work/bericht-$(date +%Y-%m-%d-%H%M%S).txt
mkdir -p "$work"

locked() {
	if [ -n "${BUILD_LOCK:-}" ]; then /usr/bin/lockf -k "$BUILD_LOCK" "$@"; else "$@"; fi
}
launch() {
	xcrun devicectl device process launch --quiet --terminate-existing --device "$device" -- \
		"$app" -run "$1" -long "$long"
}
fetch() { # <file>, replaced only by a complete copy
	xcrun devicectl device copy from --quiet --device "$device" --domain-type appDataContainer \
		--domain-identifier "$app" --source Documents/bericht.txt --destination "$work/fetched.tmp" >/dev/null 2>&1 &&
		mv "$work/fetched.tmp" "$1"
}
app_state() {
	if ! xcrun devicectl device info processes --quiet --device "$device" --json-output "$work/processes.json" \
		>/dev/null 2>&1; then
		echo unreachable
	elif grep -q 'OpenReframeMeasure\.app' "$work/processes.json"; then
		echo running
	else
		echo ended
	fi
}

locked xcodebuild -project "$here/Measure.xcodeproj" -scheme Measure -configuration Release \
	-destination 'generic/platform=iOS' -derivedDataPath "$work/build" -allowProvisioningUpdates -quiet build
xcrun devicectl device install app --device "$device" "$work/build/Build/Products/Release-iphoneos/OpenReframeMeasure.app"

if [ $videos = yes ]; then
	kit=$here/MeasureKit
	locked swift build --package-path "$kit" -c release --product measure-tool
	"$(swift build --package-path "$kit" -c release --show-bin-path)/measure-tool" videos "$work/videos"
	for video in "$work"/videos/*.mov; do
		xcrun devicectl device copy to --quiet --device "$device" --domain-type appDataContainer \
			--domain-identifier "$app" --source "$video" --destination "Documents/$(basename "$video")"
	done
fi

# The app starts a new report. What is on the iPhone may be from a run by hand.
fetch "${report%.txt}-vorher.txt" || :
launch $run
if [ $run = search ]; then
	echo "Läuft. In der App bleiben, bis dort „Fertig“ steht."
elif [ $run = everything ]; then
	echo "Läuft. In der App bleiben, bis sie groß dazu auffordert: dann zum Home-Bildschirm, bis die Dynamic Island fertig meldet."
	echo "Verschwindet die Messung dort vorher: App wieder öffnen, sie sagt, wie es weitergeht."
else
	echo "Läuft. Wenn die App es sagt: zum Home-Bildschirm wechseln und nach drei Minuten zurück."
fi
restarts=0
failures=0 # in a row, every 20 s
while [ $failures -lt 90 ]; do
	sleep 20
	if fetch "$report"; then
		sed -n '2p' "$report"
		if grep -q '^Status: fertig$' "$report"; then
			cat "$report"
			echo "Gespeichert: $report"
			exit 0
		fi
	fi
	case $(app_state) in
	running) failures=0 ;;
	unreachable)
		failures=$((failures + 1))
		echo "iPhone nicht erreichbar, Versuch $failures von 90. Die App misst trotzdem weiter." >&2
		;;
	ended)
		# The system ended it, perhaps for memory. The report says where, and the rest is still to be measured.
		if [ $restarts -ge 10 ]; then
			echo "Die App wird immer wieder beendet." >&2
			exit 1
		fi
		if launch rest; then
			restarts=$((restarts + 1))
			failures=0
			echo "Die App wurde beendet, es geht mit dem Rest weiter."
		else
			failures=$((failures + 1))
			echo "Die App wurde beendet und startet nicht. iPhone entsperren, Versuch $failures von 90." >&2
		fi
		;;
	esac
done
echo "Aufgegeben. Der Bericht steht in der App, „Weiter messen“ macht dort weiter, wo sie steht." >&2
exit 1
