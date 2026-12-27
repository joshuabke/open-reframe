# Glossary

Use these terms verbatim in code, issues and commits. The German term is the one on screen.

| Term | On screen | Meaning |
| --- | --- | --- |
| Project | Video | One Source with its Range, Shots, settings and exports. |
| Library | Deine Videos | All Projects on this iPhone. |
| Source | Original | The app's own copy of the video the user picked. It is never changed. Exports always read it. |
| Range | Teil | The frames of the Source the user wants to work on. The whole Source, unless the user picks a part. |
| Proxy | Vorschau | Small copy of the Range, on the same Timeline, without sound. Suggestions and the editor's picture read only this. |
| Timeline | | The one constant frame rate chosen for a Source. Frame *n* is the same picture in Proxy, analysis, editor and export. |
| Shot | Shot | Frames `start` (inclusive) to `end` (exclusive) between two Cuts. |
| Cut | Schnitt | The first frame of a new Shot, as a frame number. Never seconds. |
| Crop | Ausschnitt | The part of the Source that is visible in one frame, in the target ratio. |
| Key Crop | Start, Ende | A stored Crop: centre `cx`, `cy`, 0 to 1, and size `s`. `s` is the share of the largest Crop that fits. In a Movement it can be above 1 at each end, see the formula. |
| Path | | Start and end Key Crop. A still Shot has equal ends. `CropPath` in code, because SwiftUI has a `Path`. |
| Zoom Factor | Zoom | One number per Mode of a Shot that scales the Path without changing what is stored. |
| Framing | | Path and Zoom Factor of one Mode of a Shot. What the fingers change. |
| Mode | Bildmodus | Manual (Manuell), Autoframe or Movement (Bewegung). Each Mode keeps its own Path. A new Shot starts in Manual. |
| Movement | Bewegung | The Mode with two different Key Crops. Moving and zooming are one thing, not two Modes. It has a time, the frames in which it goes from one to the other, and a curve: soft (Weich) or linear (Linear). |
| Confidence | ? | How sure a suggestion is, 0 to 1. Low means a still Crop and a "?": there is probably a better place. |
| Attention | worauf Autoframe achtet | What Autoframe looks at: movement, the default, or people first. One choice for the app, and each Shot remembers what was looked at in it. |
| Subject | Motiv | Who or what a suggestion keeps inside: what moves, or with people first a face, else a person, else what moves. A Shot without one keeps its Mode and its Crop. |
| Doubt | | A reason why the Confidence is not higher, such as "only one of two people fits". |
| Group | Gruppe | Shots that look alike, so probably from the same camera, or that the user has put together. At least two, shown with a letter: A, B, C. |
| Finished View | Fertiges Bild | The editor's default: only the Crop, as large as possible, on black. |
| Whole View | Ganzes Bild | The whole Source picture with the frame on it, dimmed outside. |
| Tutorial | So geht’s | Six cards that show what the app can do. By itself it comes once, before the first video. |
| Overlay | Oberfläche | The interface of TikTok, Instagram, Facebook or YouTube, laid over the Finished View to see what it will cover. Never part of the film. |
