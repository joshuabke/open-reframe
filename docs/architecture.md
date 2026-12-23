# Architecture

Terms are defined in [CONTEXT.md](../CONTEXT.md).

## Parts

One Docker image for amd64 and arm64, two containers, one volume.

- **web**: FastAPI. Links, resumable upload, project API, Proxy with range requests, admin. Serves the built frontend.
- **worker**: one process that takes jobs from an SQLite table, one at a time: probe, Proxy, analysis, export, cleanup. No Redis.
- **data volume**: `shotwise.db` (WAL) and one folder per Project with a random id. The user's file name lives only in the database, never in a path or a command.
- **Upload**: the tus protocol. The server side is a small part of the FastAPI app, so access is checked in one place. The browser uses `tus-js-client`.
- **Frontend**: TypeScript and Vite, few dependencies. It draws the Proxy into a canvas per frame (`requestVideoFrameCallback`), so picture and Crop always belong to the same frame.

ffmpeg and ffprobe run as separate programs. No library that links ffmpeg is loaded into our process.

```
server/    Python 3.13 package "shotwise" (uv), tests in server/tests
web/       TypeScript, Vite
testdata/  cases shared by both, such as crop_cases.json
docs/
```

## One Timeline

1. ffprobe reads frame rates, frame durations, rotation, pixel aspect ratio, colour tags and start times.
2. One constant rate is chosen once and stored with the Project. A constant source keeps its own exact rate. A variable one gets the standard rate closest to its *usual* frame duration (24000/1001, 24, 25, 30000/1001, 30, 50, 60000/1001, 60), not to its average, which dropped frames pull down.
3. Frame 0 is the first picture the Source presents. Audio is shifted by the same amount.
4. Proxy and export decode the Source through the **same** filter that makes the rate constant. Everything else reads the Proxy.
5. Cuts are frame numbers.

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
- The formula exists once in Python and once in TypeScript. Both run against `testdata/crop_cases.json`.

## Data model

| Object | Fields |
| --- | --- |
| Link | token, name, fixed or free target ratio, limits, expiry, blocked |
| Project | Link, display name, Source facts, Timeline, target ratio, state, deletion date, revision |
| Shot | `start`, `end`, active Mode, a Path per Mode, Zoom Factor, Confidence, "movement possible", reviewed, changed by hand |
| Job | Project, kind, state, progress, message for the user, log reference |

Automatic suggestions never overwrite a Shot that was changed by hand.

## Rendering

```
Source -> ffmpeg (decode, Timeline) -> zimg (Crop and scale per frame) -> ffmpeg (colour, encode, audio) -> MP4
```

zimg is the scaler behind ffmpeg's `zscale`. Called directly (C API through `ctypes`), it takes the Crop as fractions of a pixel, keeps 10 bit and reads 4:2:0 and 4:2:2. ffmpeg's filter does not expose that. Every frame takes the same way, in a single encode.

Measured with a prototype on an i9-9900K:

| Measurement | Result |
| --- | --- |
| Slow pan, zimg | at most 0.003 px off, 0.006 px from frame to frame |
| Same pan rounded to whole pixels, as `crop` does | 0.9 px off, 1.6 px from frame to frame |
| 5952x3968 HEVC 10 bit 4:2:0 to 1080x1920 H.264, moving | 6.1 frames/s |
| Same in 4:2:2 | 3.6 frames/s |
| Memory | 0.4 GB for Python, up to 5.4 GB for an unlimited decoder |

The decoder's memory is for 16 frames in parallel, so its threads must be limited.

Not used: `crop` (whole pixels), `zoompan` (jitter), `perspective` (output as large as the input), `remap` (no filtering when shrinking), libplacebo (needs Vulkan), PyAV (links ffmpeg).

**Colour:** Rec.709 and log pass through unconverted and keep their tags. HDR (HLG, PQ) becomes Rec.709 for the Proxy and for 8 bit exports, after scaling. A 10 bit HEVC export stays HDR.

**Sizes:** "Social" has a short side of 1080 px, "Maximum" has the pixels of the largest Crop. All Shots have the same size, both sides are even.

## Analysis

- **Cuts:** PySceneDetect on the Proxy at the full rate; anything less is not frame-exact. Every hit gets a second check against the changes around it, because fast hands in front of a still camera look like Cuts to an adaptive detector. A black tail after a fade is not a Shot of its own.
- **Faces and people:** YuNet (MIT) and YOLOX (Apache-2.0) as ONNX on the CPU, at a reduced rate.
- **Movement:** estimate the camera movement from feature points, align the frames, level the brightness, and count what is left.

## Licences of what we ship

Every library and every model must allow commercial use without having to disclose source code. The training data of the models can have stricter terms than the weights; the README lists both.
