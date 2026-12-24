# Architecture

Terms are defined in [CONTEXT.md](../CONTEXT.md).

## Parts

One iPhone app, portrait only, iOS 18 or later, Swift 6. No server, no network access, no third-party code to begin with.

```
Shotwise.xcodeproj
Shotwise/              the app: SwiftUI screens, player view, import, share
ShotwiseUITests/
ShotwiseCore/          Swift package for iOS and macOS, no SwiftUI
  Timeline/            frame index, constant rate, FrameSource
  Crop/                the formula, Key Crops, Zoom Factor, drag and pinch
  Cuts/                detection and second check
  Suggest/             Autoframe and suggestions for Movement
  Render/              the Metal drawing routine, export
  Projects/            files, autosave, undo
  shotwise-tool        command line for macOS: cuts, export and measurements without the app
  Tests/
docs/
```

`ShotwiseCore` also builds for macOS, so its tests run without a simulator, in CI on GitHub's Mac runners. AVFoundation decodes and encodes, Metal draws, Vision finds faces and people. All three are part of iOS, so the app ships no models and no codecs.

## One Timeline

1. The frame index holds the presentation time of every picture in the Source. It is read from the sample tables, without decoding: 8 bytes per frame.
2. One constant rate is chosen once and stored with the Project. A constant Source keeps its own exact rate. A variable one gets the standard rate closest to its *usual* frame duration (24000/1001, 24, 25, 30000/1001, 30, 50, 60000/1001, 60), not to its average, which dropped frames pull down.
3. Frame 0 is the first picture the Source presents, after its edit list. Sound is shifted by the same amount.
4. Timeline frame *n* shows the last picture that starts before *n* + ½, counted in frames. The half absorbs rounded time stamps. A picture may be shown twice or skipped when the rate varies.
5. `FrameSource` is the only code that does this. It decodes the Source and hands out pairs of frame number and pixel buffer. Proxy and export both read from it.
6. Cuts, Shots and the Range are frame numbers on the Timeline of the whole Source, so they stay valid when the Range changes.

## One formula for the Crop

Coordinates are normalised to the displayed picture, after rotation and pixel aspect ratio. `A` is its ratio, `Z` the target ratio.

```
W = min(1, Z / A)        H = min(1, A / Z)          largest Crop

effective(K, zoom):
    s  = min(1, K.s / zoom)
    w  = W * s           h  = H * s
    cx = clamp(K.cx, w / 2, 1 - w / 2)
    cy = clamp(K.cy, h / 2, 1 - h / 2)

crop(k, n):                                         frame k of n in the Shot
    t = k / (n - 1)      (0 when n = 1)
    e = t^3 * (t * (6 * t - 15) + 10)
    lerp(effective(start), effective(end), e)       on cx, cy, w, h
```

- The stored Path is never changed by the Zoom Factor or by the edge of the picture. Moving the slider there and back gives exactly the old state.
- Only the two ends are limited. The set of allowed Crops is convex, so every Crop in between is inside the picture too, and the movement gets no kink at the edge.
- Autoframe and Manual are the same case with equal ends.
- In Movement each end has its own position and size. With one end selected, the slider changes the size of that end; otherwise it scales both.

## Project files

One folder per Project with a random id, in Application Support:

| File | Content |
| --- | --- |
| `project.json` | format version, display name, facts about the Source, Timeline, Range, target ratio, Shots, state |
| `source.<ext>` | the app's copy of the picked video |
| `proxy/0000.mov` … | the Proxy in pieces of about 10 seconds |
| `thumbs/` | one picture per Shot |
| `export.mp4` | the last finished export |

A Shot has `start`, `end`, the active Mode, a Path and a Zoom Factor per Mode, Confidence, "movement possible", reviewed and changed by hand.

- Every change is saved at once, atomically. Fields a version does not know survive reading and writing. A file that cannot be read is never overwritten.
- Undo and redo keep whole Shot lists as values, in memory, until the Project is closed.
- Everything except `project.json` is left out of the iCloud backup.
- The user's file name is only a display name. It is never part of a path.

## Import

- From Photos with the system picker, which needs no permission, asked for the file as it is stored (`current`); from Files with the document picker. iOS still renders slow motion clips before handing them over.
- The video is copied into the Project. A reference would break as soon as the user deletes or moves the original. On the same volume the copy is a clone and takes no extra space. Free space is checked before.
- What iOS cannot decode is refused right after picking, with a message that says what helps.
- Up to 5 minutes the work starts by itself. For a longer Source the user picks the Range first and starts it.

## One pass over the Source: Proxy and Cuts

The Range is decoded once at full rate. Each frame goes to two places:

- **Proxy:** 8 bit, Rec.709, long side 1920 px at most, a keyframe twice a second. The sound is not copied; the player takes it from the Source.
- **Cuts:** every frame, much smaller. Anything less than the full rate is not frame-exact. A difference in brightness and colour finds candidates. Each one gets a second check against the changes around it, because fast hands in front of a still camera look like Cuts to a detector that adapts. A black tail after a fade is not a Shot of its own. The method is our own code; [PySceneDetect](https://www.scenedetect.com) (BSD-3) is the reference it is compared with.

iOS takes the decoder away when the app goes to the background. The finished pieces of the Proxy and the detector's state at the end of each are kept, so the work goes on at the last piece. Finished Shots can be opened while the rest is still running.

## Suggestions

They read the Proxy, a few frames per second.

- **Faces and people:** Vision. Its results may differ between iOS versions, so tests allow a tolerance.
- **Movement in the picture:** estimate the camera's own movement (Vision's image registration), align the frames, level the brightness, and count what is left.
- **Autoframe:** one still Crop that keeps faces first, then people, then moving areas inside for the whole Shot. No clear subject means the centre and a low Confidence.
- A Shot that was changed by hand is never touched.

## Preview

`AVPlayer` loops the Shot on a composition of the Proxy pieces with the sound of the Source. A video output hands over each picture with its time, the time gives the frame number, and the drawing routine draws `crop(k, n)` of exactly this picture. Picture and Crop can never be one frame apart.

## Drawing and export

```
FrameSource -> Metal (Crop and scale per frame) -> AVAssetWriter (H.264 or HEVC, sound) -> MP4
```

- One Metal routine for preview and export. It takes the Crop in fractions of a pixel and works directly on the brightness and colour planes, each with its own sample position. The filter gets wider when the picture shrinks, otherwise fine detail flickers.
- Because nothing is converted to RGB, Rec.709 and log pass through unchanged and keep their tags. HDR (HLG, PQ) becomes Rec.709 for the Proxy and for 8 bit exports, after scaling. A 10 bit HEVC export stays HDR.
- One encode. At most a few pixel buffers are in flight; a 5952x3968 frame in 10 bit takes 71 MB (4:2:0) or 94 MB (4:2:2).
- **Sizes:** "Social" has a short side of 1080 px, "Maximum" has the pixels of the largest Crop. All Shots have the same size, both sides are even.
- **Files:** H.264, 8 bit, AAC by default; HEVC 10 bit as an option, and automatically when the size is beyond what H.264 allows.
- AAC sound is copied, everything else is encoded to AAC.
- The app has to stay open during an export, and the screen stays on. Without the GPU there is no drawing, and iOS does not give apps the GPU in the background on every device. If the export is interrupted, the Shots are safe and it starts again.

## To be measured on an iPhone 15 Pro

These decide details, so each is measured before the part that depends on it is finished:

| Question | Matters for |
| --- | --- |
| Which of 5952x3968 HEVC 10 bit (4:2:0 and 4:2:2), 8K, ProRes 422 HQ does it decode, and how fast? | which videos are refused |
| How far does the drawing routine deviate on a slow pan? A prototype with another scaler reached 0.003 px. | whether movement looks smooth |
| Speed, memory and heat of the pass over 40 minutes in 4K | pieces of the Proxy, warning before a long run |
| Does an export survive in the background with a continued processing task (iOS 26)? | whether the app has to stay open |

## Privacy and licences

- Nothing leaves the phone. The app asks for one permission: adding a finished video to Photos.
- Every library, font and model we ship must allow commercial use without having to disclose source code. So far that is one font, Instrument Sans (OFL 1.1). The app lists it on its own page.
