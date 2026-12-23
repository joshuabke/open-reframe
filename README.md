# Shotwise

Reframe a finished video for another aspect ratio, shot by shot, on your phone.

Shotwise is a self-hosted web app. It finds every camera cut, suggests a crop for each shot, and lets you move the frame with one finger where the suggestion does not fit. Between two shots the crop always jumps, it never slides. Movement inside a shot happens only if you switch it on.

> **Status:** early development, nothing to install yet. The plan is in [docs/architecture.md](docs/architecture.md), the work in the [issues](https://github.com/joshuabke/shotwise/issues).

## What it will do

- Take any aspect ratio and resolution up to 8K width, including open gate, portrait and anamorphic, in H.264, HEVC and ProRes, 8 and 10 bit
- Export to 9:16, 4:5, 1:1, 16:9 or a ratio of your own
- Frame each shot in one of four modes: Autoframe, Manual, Zoom and Pan
- Run on a small Linux server without a GPU, on amd64 and arm64, with `docker compose up`
- Open through personal links, without accounts

The interface is in German for now.

## License

[AGPL-3.0](LICENSE). If you offer a changed version as a service, you have to publish your changes.
