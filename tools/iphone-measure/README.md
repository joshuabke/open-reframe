# What can an iPhone do?

A small app that answers the questions in [To be measured first](../../docs/architecture.md). It is a tool, not part of
Shotwise, and has its own bundle ID.

## On an iPhone

1. Put the signing team into `Local.xcconfig` next to `Config.xcconfig`: `DEVELOPMENT_TEAM = …`. The file is not checked in.
   The app ID needs the capability "Background GPU Access"; automatic signing should add it. If signing refuses it, add an
   empty `CODE_SIGN_ENTITLEMENTS =` to `Local.xcconfig`. The app then measures without the GPU in the background.
2. `tools/iphone-measure/run.sh <device id>` builds, installs, starts, waits and prints the report. Or build with Xcode and
   tap "Messen".
3. When the app says so, go to the home screen, and come back after three minutes. After that it stays open and does the
   rest by itself. Connect the charger and turn off Low Power Mode.

The report is in the app, with a button to share it, and in the app's Documents as `bericht.txt`. It is written after every
step. If the system ends the app, the step is marked, and "Weiter messen" goes on with the next one.

Any video in the app's folder in Files (`.mov`, `.mp4`, `.m4v`) is decoded too. That is the way to try a file from a real
camera. Its name does not appear in the report. Delete the app when you are done, the copied videos go with it.

## What is measured

| Step | How |
| --- | --- |
| Im Hintergrund | Decoding, encoding and Metal run side by side, none waits for another, while the app is off screen. The report says up to which picture each went on |
| Kodieren | 300 generated pictures with `AVAssetWriter`. The file is checked for size, depth and chroma |
| Dekodieren | The same video with `AVAssetReader`: once as the decoder likes it, once in the planar format the app wants, then five pictures in every other format |
| Langer Lauf | 60,000 pictures in 4K, 10 bit: decode, shrink on the GPU, write the Proxy in pieces of 300. Without the search for Cuts |

Hardware or software is what VideoToolbox answers for a session of the same kind. Memory is what iOS counts against the app;
what the coders use in their own processes is not in it. Speeds of encoding contain the drawing of the test picture, which is
given separately.

## On a Mac

Everything except the background task is in `MeasureKit` and runs on a Mac as well, to check the measurements themselves:

```
swift test --package-path tools/iphone-measure/MeasureKit
swift run --package-path tools/iphone-measure/MeasureKit -c release measure-tool run <folder> --frames 60 --long-frames 3000
```
