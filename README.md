# Open Reframe

Reframe a finished video for another aspect ratio, shot by shot, on your iPhone.

Open Reframe is a native iPhone app. It finds every camera cut and starts with the crop in the centre of each shot. You move it with one finger where it does not fit, or let Autoframe set it. Between two shots the crop always jumps, it never slides. Movement inside a shot happens only if you switch it on.

Everything runs on the phone. There is no account, no server and no upload.

> **Status:** early development, nothing to install yet. The plan is in [docs/architecture.md](docs/architecture.md), the work in the [issues](https://github.com/joshuabke/open-reframe/issues).

## What it will do

- Open videos from Photos and Files in any aspect ratio, including open gate, portrait and anamorphic: everything the iPhone itself can decode in H.264, HEVC and ProRes, 8 and 10 bit
- Export to 9:16, 4:5, 1:1, 16:9 or a ratio of your own
- Frame each shot in one of three modes: Manual, Autoframe and Movement
- Move the crop in all shots at once
- Split or join shots where a cut was missed or is wrong
- Remember your videos and crops, so you can go on later
- Ask which part you need before it starts on a long video

The screens are drawn in [docs/mockups](docs/mockups/iphone-app/notes.md).

It needs iOS 18 or later. The interface is in German for now.

## Development

The logic is in the Swift package `ReframeCore`, which also builds for macOS 15 or later:

```sh
cd ReframeCore
swift test                                  # generates its own test videos
swift run reframe-tool info <video>        # facts, frame rate and number of frames as JSON
swift run -c release reframe-tool cuts <video>             # the cuts as frame numbers, as JSON
swift run -c release reframe-tool proxy <video> <folder>   # the same, and keeps the small copy for the editor
swift run -c release reframe-tool export <video> <shots.json> <mp4>   # the finished film. Without arguments the tool shows what shots.json holds
```

The app is `OpenReframe.xcodeproj`; open it with Xcode 26 or later and run it in a simulator. For your own iPhone, create a file `Local.xcconfig` next to it, which git ignores:

```
DEVELOPMENT_TEAM = <your team id>
APP_IDENTIFIER = <an identifier of your own>
```

The UI tests make their own videos too. Only the one for the Photos picker needs a video there: `xcrun simctl addmedia booted <video>`. In CI they leave pictures of every screen in the artifact `screens`.

## License

[AGPL-3.0](LICENSE), with an [additional permission for app stores](APP-STORE-PERMISSION.md): you may change and pass on Open Reframe, in app stores too, as long as you publish the source code of your version under the same terms. [Contributions](CONTRIBUTING.md) are accepted under the same terms.

Copyright © 2026 Joshua Böke and contributors
