#!/bin/sh
# Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md
#
# Tries run.sh against stand-ins for the tools of the Mac. Needs no iPhone and no Mac.
set -u
here=$(cd "$(dirname "$0")" && pwd)
export STUB="$here/.tmp/run-test"
rm -rf "$STUB"
mkdir -p "$STUB/bin" "$STUB/tool"
cp "$here/run.sh" "$STUB/tool/"
failed=0
expect() { # name, command…
	name=$1; shift
	if "$@"; then echo "ok      $name"; else echo "FAILED  $name"; failed=1; fi
}

# What the iPhone answers depends on the file "mode" and on how often the app was launched.
cat >"$STUB/bin/xcrun" <<'EOF'
#!/bin/sh
json= dest= prev=
for a in "$@"; do
	case $prev in --json-output) json=$a ;; --destination) dest=$a ;; esac
	prev=$a
done
count() { echo x >>"$STUB/$1"; wc -l <"$STUB/$1" | tr -d ' '; }
mode=$(cat "$STUB/mode")
case "$*" in
*"process launch"*)
	n=$(count launches)
	echo "$*" >>"$STUB/arguments"
	[ "$mode" = locked ] && [ "$n" -ge 2 ] && [ "$n" -le 16 ] && exit 1
	exit 0 ;;
*"copy from"*)
	[ "$mode" = gone ] && [ -f "$STUB/launches" ] && exit 1
	n=0; [ -f "$STUB/launches" ] && n=$(wc -l <"$STUB/launches")
	state="läuft, 3 von 25"
	case $mode in
	ended) [ "$n" -ge 2 ] && state=fertig ;;
	locked) [ "$n" -ge 17 ] && state=fertig ;;
	esac
	[ "$n" -eq 0 ] && state="alter Bericht"
	printf 'Open Reframe: Messung\nStatus: %s\n' "$state" >"$dest" ;;
*"info processes"*)
	[ "$mode" = gone ] && exit 1
	# Apple's own app for measuring lengths is always running here.
	echo '{"executable":"file:///Applications/Measure.app/Measure"}' >"$json" ;;
esac
EOF
printf '#!/bin/sh\n[ "$(cat "$STUB/mode")" != unsigned ]\n' >"$STUB/bin/xcodebuild"
printf '#!/bin/sh\n[ "$(echo x >>"$STUB/sleeps"; wc -l <"$STUB/sleeps")" -lt 500 ] || kill $PPID\n' >"$STUB/bin/sleep"
chmod +x "$STUB"/bin/*
try() {
	echo "$1" >"$STUB/mode"
	rm -f "$STUB/launches" "$STUB/sleeps" "$STUB/arguments"
	PATH="$STUB/bin:$PATH" sh "$STUB/tool/run.sh" ${2:---no-videos} TEST >"$STUB/out" 2>&1
}
says() { grep -q "$1" "$STUB/out"; }
kept() { grep -rq "$1" "$STUB/tool/.tmp" --include='bericht*'; }

mkdir -p "$STUB/tool/.tmp"
echo "der lange Lauf" >"$STUB/tool/.tmp/bericht.txt"
try unsigned
expect "a failed build ends the script" test $? -ne 0
expect "and leaves the last report alone" kept "der lange Lauf"

try ended
expect "goes on after the system ended the app" test $? -eq 0
expect "with the rest" says "mit dem Rest weiter"
expect "keeps what was on the iPhone before" kept "alter Bericht"

try locked
expect "waits for a locked iPhone without counting restarts" test $? -eq 0
expect "and says so" says "entsperren"

try gone
expect "gives up on an iPhone that is not there" test $? -eq 1
expect "and says so" says "nicht erreichbar"

try ended --search
expect "measures only the search" test $? -eq 0
expect "from the start" grep -q -- "-run search" "$STUB/arguments"
expect "and nobody is sent to the home screen" says "In der App bleiben"

try ended --everything
expect "measures everything" test $? -eq 0
expect "from the start as well" grep -q -- "-run everything" "$STUB/arguments"
expect "and says when to go to the home screen" says "Dynamic Island"

rm -rf "$STUB"
exit $failed
