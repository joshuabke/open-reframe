# What can an iPhone do?

A small app that answers the questions in [To be measured first](../../docs/architecture.md). It is a tool, not part of
Open Reframe, and has its own bundle ID.

## On an iPhone

1. Put the signing team into `Local.xcconfig` next to `Config.xcconfig`: `DEVELOPMENT_TEAM = …`. The file is not checked in.
   The app ID needs the capability "Background GPU Access"; automatic signing should add it. If signing refuses it, add an
   empty `CODE_SIGN_ENTITLEMENTS =` to `Local.xcconfig`. The app then measures without the GPU in the background.
2. `tools/iphone-measure/run.sh <device id>` builds, installs, starts, waits and prints the report. Or build with Xcode and
   tap "Messen".
3. Stay in the app until it says "Jetzt zum Home-Bildschirm wechseln", and come back after three minutes. iOS grants the
   time in the background only to an app on screen; whoever leaves before gets "Zu früh verlassen" and has to start over.
   After that the app stays open and does the rest by itself. Connect the charger and turn off Low Power Mode.

Only the search for Cuts, which is quicker and needs nobody at the phone: `run.sh --search <device id>`, or "Nur die Suche nach
Schnitten, 3 Minuten" in the app. Stay in the app until it says "Fertig".

The search and then everything the app would have to do in the background without the GPU: `run.sh --everything <device id>`, or
"Alles für den Hintergrund, 8 Minuten". The app asks for the home screen in large letters when the search is done. Stay there until
the Dynamic Island says "Fertig". Whoever comes back earlier is asked to leave again; if iOS ends the task, the app asks up to two
more times. What ran in the foreground after all is called "Vorn" in the report, what ran in the background "Hinten".

The report is in the app, with a button to share it, and in the app's Documents as `bericht.txt`. It is written after every
step. If the system ends the app, the step is marked, and "Weiter messen" goes on with the next one. `run.sh` keeps its copies
in `.tmp/` next to it, one per run, and puts what was on the iPhone before into `…-vorher.txt`.

Any video in the app's folder in Files (`.mov`, `.mp4`, `.m4v`) is decoded too. That is the way to try a file from a real
camera. Its name does not appear in the report. Delete the app when you are done, the copied videos go with it.

## What is measured

| Step | How |
| --- | --- |
| Im Hintergrund | Decoding, encoding and Metal run side by side, none waits for another, while the app is off screen. The report says up to which picture each went on. "Kodieren" counts pictures handed to the encoder; the last few of them may not be finished yet |
| Kodieren | 300 generated pictures with `AVAssetWriter`. The file is checked for size, depth and chroma |
| Dekodieren | The same video with `AVAssetReader`: once as the decoder likes it, once in the planar format the app wants. Each has its own peak of memory |
| Weitere Pixelformate | Five pictures in every other format. A step of its own, because some take several times the memory |
| Suche nach Schnitten | A run of its own, on 340 pictures of 5760x4320 HEVC in 10 bit that have four Cuts, and on every video in the app's folder. The pass of the app as it was until December 2026 and as it is now, four times each in the order before, now, now, before, with the time of every step. Twice each, in the first and in the second half: the decoder alone, two decoders on a half each, a decoder that shrinks the pictures itself, the pass without halving, the pass without writing the Proxy, and writing the Proxy alone. The first run does not count. The report has every value and says when they are too far apart to prove anything. Every pass has to find the same Cuts |
| Ohne GPU | 4K and 5760x4320, HEVC in 10 bit, about ten seconds for each way, in a continued processing task. For the Proxy (H.264): scaled by the decoder itself, by `VTPixelTransferSession`, by vImage, and on the CPU with the weights of the Metal routine. For a film of 1080x1920 (H.264, and HEVC in 10 bit) with a Crop that moves slowly and lies between the pixels: `VTPixelTransferSession` with a clean aperture, and the CPU. Decoding alone for comparison. For each: pictures per second, where the time goes, how much CPU, heat, errors with their code, and how far the first three pictures are from those of Metal, in steps of 8 bit. At 5760x4320 the app halves the picture before it filters it for the Proxy, so there the CPU, which does not, is a little off as well. In the foreground before that: how long each way draws by itself, and whether VideoToolbox can cut between two pixels |
| Langer Lauf | 60,000 pictures in 4K, 10 bit: decode, shrink on the GPU, write the Proxy in pieces of 300. Without the search for Cuts. Ends early when the iPhone gets critically hot, and says at which picture |

Hardware or software is what VideoToolbox answers for a session of the same kind. Memory is what iOS counts against the app,
from the start of the measurement to its peak; what the coders use in their own processes is not in it. A high start is left
over from the measurement before. Speeds of encoding contain the drawing of the test picture, which is
given separately.

## On a Mac

Everything except the background task is in `MeasureKit`, which uses `ReframeCore` for the search for Cuts, and runs on a Mac as well, to check the measurements themselves:

```
swift test --package-path tools/iphone-measure/MeasureKit
tools/iphone-measure/run-test.sh
swift run --package-path tools/iphone-measure/MeasureKit -c release measure-tool run <folder> --frames 60 --long-frames 3000
swift run --package-path tools/iphone-measure/MeasureKit -c release measure-tool search <folder>
swift run --package-path tools/iphone-measure/MeasureKit -c release measure-tool away <folder>
```
