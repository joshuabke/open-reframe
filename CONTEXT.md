# Glossary

Use these terms verbatim in code, issues and commits. The German term is the one on screen.

| Term | On screen | Meaning |
| --- | --- | --- |
| Source | Original | The uploaded file. Exports always read it, the phone never does. |
| Proxy | Vorschau | Small H.264 copy of the whole Source, on the same Timeline. Analysis and editor use only this. |
| Timeline | | The one constant frame rate chosen for a Source. Frame *n* is the same picture in Proxy, analysis, editor and export. |
| Shot | Shot | Frames `start` (inclusive) to `end` (exclusive) between two Cuts. |
| Cut | Schnitt | The first frame of a new Shot, as a frame number. Never seconds. |
| Crop | Ausschnitt | The part of the Source that is visible in one frame, in the target ratio. |
| Key Crop | Start, Ende | A stored Crop: centre `cx`, `cy` and size `s`, all 0 to 1. `s` is the share of the largest Crop that fits. |
| Path | Bewegung | Start and end Key Crop plus the easing curve. A still Shot has equal ends. |
| Zoom Factor | Zoom | One number per Shot that scales the Path without changing what is stored. |
| Mode | Bildmodus | Autoframe, Manual (Manuell), Zoom, Pan (Schwenk). Each Mode keeps its own Path. |
| Confidence | bitte prüfen | How sure a suggestion is, 0 to 1. Low means a still Crop and a mark. |
| Link | Link | The unguessable address that gives access to its own Projects only. |
| Project | Video | One Source with its Shots, settings and exports. |
