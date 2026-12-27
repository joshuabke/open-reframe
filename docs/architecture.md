# Architecture

Terms are defined in [CONTEXT.md](../CONTEXT.md).

## Parts

One iPhone app, portrait only, iOS 18 or later, Swift 6. No server, no network access, no third-party code to begin with.

```
OpenReframe.xcodeproj
OpenReframe/           the app: SwiftUI screens, player view, import, share
OpenReframeUITests/
ReframeCore/           Swift package for iOS and macOS, no SwiftUI
  Timeline/            frame index, constant rate, FrameSource
  Crop/                the formula, Key Crops, Zoom Factor, drag and pinch, what the fingers mean
  Cuts/                the search for Cuts and its second check
  Proxy/               the pass over the Source, the pieces and their state
  Suggest/             Autoframe and suggestions for Movement
  Render/              the Metal drawing routine, export
  Preview/             the player of the editor and its picture on the screen
  Projects/            files, autosave, undo
  Pictures/            the small pictures of the Shots, and what the pass has found so far
  Overlay/             where the interfaces of other apps lie over the film
  Import/              picking a part of a video, what errors mean, what the log may say
  reframe-tool         command line for macOS: cuts, suggestions, export and measurements without the app
  Tests/
docs/
```

`ReframeCore` also builds for macOS, so its tests run without a simulator, in CI on GitHub's Mac runners. AVFoundation decodes and encodes, Metal draws, Vision finds faces and people. All three are part of iOS, so the app ships no models and no codecs.

## One Timeline

1. The frame index holds start time and duration of every picture in the Source, 16 bytes each. `AVSampleCursor` reads them without decoding. Its times are those of the media, so they are converted through the track's segments (the edit list). Times of media and edit list are counted in a time base in which both are whole numbers, so that a rounded tick cannot swap two pictures where segments meet. Several segments follow each other as they do in the player; an edit list that changes the speed is refused.
2. One constant rate is chosen once and stored with the Project:
   - Files round their time stamps, so equal durations are no test. A line is fitted through the time stamps of all pictures that are shown, with gaps counted as missing pictures. How many are missing in a gap follows from the mean distance of the pictures without one, as a fraction: a whole number of ticks would miscount long gaps. The times are those of the media: cuts in the edit list do not change the rate.
   - Of the standard rates within 2 % of that line, the closest one is taken with which every time stamp lies within one tick of the file's time base. (Without the 2 %, half of 23.976 would fit into it as well, with every other frame a repeated one.) If none fits but the line itself does, the Source keeps its own rate, as the simplest fraction that fits.
   - Otherwise the Source is variable and gets the standard rate closest to the line. Because gaps count as missing pictures, dropped frames do not pull the line down.
   - Standard rates: 24000/1001, 24, 25, 30000/1001, 30, 48, 50, 60000/1001, 60, 100, 120000/1001, 120.
3. Time zero is the start of the first picture that is shown, even if the edit list cuts into it. Frame 0 is always this picture.
4. Every other frame *n* shows the last picture that starts before *n* + ½, counted in frames. The half absorbs the rounding. With a variable rate a picture may be shown twice or skipped. In a gap the picture before it stays, also where the edit list has a pause and the decoder hands out black.
5. The Timeline ends where the last picture ends: its length is that time times the rate, rounded, and at least 1.
6. Sound keeps its distance to the picture. It is moved by the same amount as time zero.
7. `FrameSource` is the only code that does this. It decodes the Source and hands out pairs of frame number and pixel buffer. The pass over the Source and the export both read from it.
   - A damaged picture does not stop it. The picture before stays, the count goes on, and the frame says that its picture was replaced. If the first pictures are damaged, the first good one stands in for them.
   - The decoder gives up at a damaged picture and has to be started again behind it. It reads ahead, so with the damaged one go the good ones before it that nobody has fetched yet, more of them on a busy phone. From there on every picture is therefore asked for alone, with a reader that ends behind it, until one comes; then the decoder runs on.
   - It takes the pictures in the order they are stored and gives up at a damaged one even if no other needs it. Some that are stored before it are shown after it: the next 16 are tried, more cannot be out of order, then the keyframes. All others up to the next keyframe are lost.
   - Which pictures come out of a damaged group is partly chance. A picture behind a gap therefore counts only if it is a keyframe or the next one comes too. So the same frames are replaced, whether the pass was interrupted or not.
   - On a busy device the decoder now and then leaves out a good picture and goes on with the next one, without an error (seen on a Mac with 40 readers at once, about once in 100,000 pictures). So a picture that is missing is always asked for alone, once more if that fails, and only then replaced, which the log says too. A gap in the time stamps is nothing left out.
   - A decoder that fails for a moment reports the same error as for a damaged picture. So a picture counts as damaged only if it fails twice and the decoder gives a picture that is known to be good in between; behind the next 16 pictures and 64 keyframes one attempt has to do, or long damage would take twice as long. If it does not, the pass stops with an error and can be started again. A good file thus shows its own pictures or an error.
   - If nothing good comes any more and at most one second is missing to the end of the Timeline, the last good picture stays until the end and those frames count as replaced. If more is missing, it stops with an error that names the frame.
   - It also stops if the system took the decoder away. That is no damage, and skipping pictures then would lose good ones. As the error does not always tell, the picture that was decoded when the Source was opened is tried again after 64 failures in a row, and before an end counts as damaged. If it fails too, it is the decoder.
   - Every part of the edit list gets a decoder of its own. One that reads across the border of two parts hangs now and then and never comes back (on a Mac 13 of 2958 times, with one for each part 0 of 8780).
   - Nobody waits for a decoder that hangs all the same. After 20 seconds without a picture (counted one by one, so the time in which iOS suspends the app does not count; more for the first picture, by its distance from the keyframe) it is left behind, and a new one gets the same picture. It is never cancelled from outside: that crashes the app while it waits. If a second one hangs at the same picture, or the third one in a pass, the pass stops with an error and can be started again. Whoever cancels a pass does not wait either.
8. Cuts, Shots and the Range are frame numbers on the Timeline of the whole Source, so they stay valid when the Range changes.

The tests try the rule on 450 constant combinations of rate, time base (600 to 90000) and length, rounded and cut off: no double or missing frame. They also try 600 pictures with a gap of 1 to 20000 missing ones in the middle, for every standard rate in the same time bases: all get their exact rate. Below 300 pictures the neighbouring rate may fit as well and be taken, 30 instead of 29.97, mostly in a time base of 600 or 1000. Without a gap that makes no difference at that length. With a very long gap in so short a clip the Timeline gets a thousandth longer or shorter. It also holds when time stamps are off by one tick at random, except at 119.88 in a time base of 600.

## One formula for the Crop

Coordinates are normalised to the displayed picture, after rotation and pixel aspect ratio. `A` is its ratio, `Z` the target ratio.

```
W = min(1, Z / A)        H = min(1, A / Z)          largest Crop

effective(K, zoom):
    s  = min(1, K.s / zoom)
    w  = W * s           h  = H * s
    cx = clamp(K.cx, w / 2, 1 - w / 2)
    cy = clamp(K.cy, h / 2, 1 - h / 2)

time(first, last):                                  only in Movement, else the whole Shot
    first = clamp(first or shot.first, shot.first, shot.last)
    last = clamp(last or shot.last, shot.first, shot.last)
    shortest = ceil(0.15 * 1.875 * rate / vmax) + 1
    if last - first + 1 < min(shortest, frames of the Shot): shot.first, shot.last

limit(a, b, n):                                     highest speed, only in Movement
    d = max(|b.cx - a.cx| / min(a.w, b.w),
            |b.cy - a.cy| / min(a.h, b.h),
            |b.w - a.w| / min(a.w, b.w))
    q = min(1, vmax * (n - 1) / rate / (c * d))     (1 when d = 0; c = 1.875, or 1 when linear)
    m = lerp(a, b, 1/2)
    return lerp(m, a, q), lerp(m, b, q)

crop(f):                                            frame f of the Timeline, in its Shot
    first, last = time(...)
    n = last - first + 1
    a, b = limit(effective(start), effective(end), n)
    t = clamp((f - first) / (n - 1), 0, 1)          (0 when n = 1)
    e = t^3 * (t * (6 * t - 15) + 10)               (t when linear)
    lerp(a, b, e)                                   on cx, cy, w, h
```

- The stored Path is never changed by the Zoom Factor, by the edge of the picture or by the highest speed. Zooming there and back gives exactly the old state.
- Only the two ends are limited. The set of allowed Crops is convex, so every Crop in between is inside the picture too, and the movement gets no kink at the edge.
- `vmax` is in widths of the Crop per second, 0.5 to begin with, and stored with the Project. `c` is the steepest point of the curve. A movement that is too fast for its time becomes shorter from both ends; the editor shows the two ends as they will be, and says why in a few words: too fast, cut off at the edge, or a Shot that is shorter than `shortest`.
- **A Movement has a time:** frame `first` still shows the start and frame `last` is the first that shows the end. Before and after that the Crop stands still. Both are numbers on the Timeline like a Cut, and a missing one is the edge of the Shot, wherever that is. The curve is soft, with a gentle start and stop, or linear.
- `shortest` is the time in which a soft Movement can go 0.15 widths of the Crop, a good half second (16 frames at 25 per second). Less is hardly seen. It is the same for both curves, so another curve never changes a time.
- An end can be set to any frame of the Shot. If the other end then lies on the wrong side or closer than `shortest`, it goes to its edge of the Shot. If even that is too close, the end that is set stops as far before the edge as it has to.
- Like the Path, the time is stored as it was set, also where it lies outside of the Shot. What a Cut leaves of it counts, and the whole Shot if that is less than `shortest`. So joining two parts, or undoing a Cut, brings it back.
- Autoframe and Manual are the same case with equal ends.
- After the search for Cuts every Shot is in Manual, with the largest Crop in the centre.
- What the fingers change in Autoframe, position or zoom, goes on in Manual: the Framing is taken over, and the suggestion stays as it was. Changing the Mode only shows the Framing that Mode has kept.
- "All Shots" moves every Crop by the same amount, and with two fingers it sets one Zoom Factor for all, beginning with that of the Shot under the finger, as one step for undo. That Shot leads: its picture stays under the finger, and the others move by as much. If it was changed one by one, another Shot leads. As long as nobody zooms, every Shot keeps its own Zoom Factor. Shots that were changed one by one ("changed by hand") stay as they are. Moving all Shots does not set this mark, so Autoframe for all Shots may still replace the Crop; undo brings it back. A Shot in Autoframe goes to Manual, as when it is changed alone. Going back to the centre removes the mark again. All Shots can go back to the centre too, in one step, by the same rule: those that were changed one by one stay.
- A stored `s` can be above 1 in a Movement, at one end or at both. Sizing one end stores the Zoom Factor divided by the zoom this end is shown with, so with a Zoom Factor of 2 the largest Crop is `s` = 2. The formula caps the result, not the stored value.
- In Movement each end has its own position and size. Two fingers on one end change the size of that end; with no end selected they scale both.
- A Movement the user switches on for the first time begins at the present Crop and ends at a smaller one beside it, where there is more room, so that both can be seen. It goes no further than the highest speed allows. From then on it is his: Autoframe never replaces it, and it waits in its Mode while another one is on.
- What else is done to a Shot treats a Movement like every Framing. Split, both parts go the whole way, each in what is left of the time in it; joined again they are as before, because of two joined Shots the first one decides. Other Shots that get the Crop of this one get both ends, the curve and the time, counted from their own first frame. Turned round, the ends change places and the time stays. What Autoframe suggests is for the whole Shot. "All Shots" leaves it alone, because whoever has chosen the Mode has changed the Shot. Back to the centre means Manual, and the Movement stays in its Mode.

## Project files

One folder per Project with a random id, in Application Support:

| File | Content |
| --- | --- |
| `project.json` | format version, display name, facts about the Source, Timeline, target ratio, highest speed, Shots, state, the part of the Range that has been searched for Cuts |
| `source.<ext>` | the app's copy of the picked video |
| `proxy/0000.mov`, `0000.json` … | the Proxy in pieces of 300 frames, each with the state of the search for Cuts at its end |
| `thumbs/` | one picture per Shot, named after its middle frame, and `cover.jpg` for the Library |
| `export.mp4` | the last finished export |

A Shot has `start`, `end`, the active Mode, a Path and a Zoom Factor per Mode, for a Movement also its time and curve unless they are the default (`timing`), its Group once the user has corrected any (`group`), Confidence with its Doubts, what Autoframe looked at (`attention`) and whether that is a choice for this Shot alone (`ownAttention`), "movement possible", whether the Movement is only a suggestion, and changed by hand. The Shots always cover the whole Range without a gap, so the Range is not stored a second time. What the search for Cuts has not reached yet is stored there too, marked as unsearched.

- Every change is saved at once, a gesture at its end, in the background, in order and atomically: first a draft, completely on the disk, then it takes the name `project.json`. If the disk is full, the old file stays and the change is kept in memory for the next attempt.
- Fields a version does not know survive reading and writing, at any depth. Those of a Shot move with it through split, join and undo. This works because a field never changes its meaning: a new meaning gets a new name. The higher format version stays in the file. So a version from before format 3 shows a Movement over its whole Shot, with a soft start and stop, and keeps the time and the curve in the file. It may give them to another Shot where they do not fit; that is why a time outside of its Shot is no error.
- A file that cannot be read, or whose values do not fit together, is never overwritten. The Project stays in the Library and can only be deleted.
- A new Project is put together under a name that starts with `.new-`, and a deleted one first gets a name that starts with `.deleted-`. The next start of the app deletes what a crash leaves of them.
- Splitting a Shot gives both parts its Framing. Of two joined Shots the first one decides.
- With another Range the search runs again, because the Proxy has to match. In the part that has been searched before, Shots and Cuts stay as the user left them; the new Cuts count only outside. Undo starts anew. Another target ratio changes nothing that is stored. If the new search meets a Shot from before and there is no Cut, the two become one: with the Framing of the one that was changed by hand, otherwise of the older one. If both were changed, they stay two.
- Undo and redo keep whole Shot lists as values, in memory, until the Project is closed.
- **Shots can be changed while the search is running.** With every finished piece the new Cuts are added:
  - The last Shot found is open and reaches to the end of what has been searched. It can be changed like any other and keeps its Framing when it gets longer or a Cut ends it.
  - Behind it lies the rest. It has no Shots, cannot be changed by itself and is not exported, but "All Shots" changes it too. A new Shot takes its Framing from there: the centre, or where "All Shots" has put the video.
  - The Cuts go into the present Shots, into those a gesture began with and into every step of undo and redo. So undo never removes a Cut that was found, and a Cut never removes a step. Only a step that does nothing any more goes, because the user had split a Shot where the Cut is now.
  - Whether there is a Cut in the last frames of a piece is certain only with the next one, and what is black needs its end. `searched` in `project.json` ends where everything is certain, so a Cut that lies before the end of the open Shot is still added. It splits the Shot there: the part before it keeps the Framing.
  - Before the end of `searched` no Cut is ever added, so what the user has joined stays joined. The state of the pieces and the Project are written one after the other, in this order. If the app is closed in between, the Cuts are added at the next start, and none twice.
  - The index of a Shot can change with a new Cut, the frame it starts with cannot. A gesture finds its Shot by that frame.
- Projects are left out of the iCloud backup: they are large, and Shots without their video are of no use. On a new iPhone the Library is empty.
- The user's file name is only a display name. It is never part of a path.

## Import

- From Photos with the system picker, which needs no permission, asked for the file as it is stored (`current`); from Files with the document picker. iOS still renders slow motion clips before handing them over. A video that is only in iCloud is loaded by the system first, so this step has its own progress and can be cancelled.
- How far a video from iCloud is, Photos says, but not that it comes from there. For Files it is the other way round: iOS tells only apps with an iCloud folder of their own how far it is, so the bar moves without a number.
- A video from Photos waits in a temporary folder until it is copied. Every start of the app deletes what an earlier one left there.
- The video is copied into the Project. A reference would break as soon as the user deletes or moves the original. On the same volume the copy is a clone, which takes no extra space until the original is gone. So the copy is tried first; the free space is checked for what is written afterwards, at least 500 MB.
- What iOS cannot decode is refused right after picking, with a message that says what helps. So is everything but H.264, HEVC and ProRes, even if iOS decodes it, as AV1 on newer iPhones: only for these three the depth of the pictures is known from the file. An alpha channel is ignored.
- Only damage or an unknown format counts as undecodable. If iOS takes the decoder away while a video is opened, as in the background, that says nothing about the video: it is tried again when the app is back on screen, or after a second if it never left, up to three times. What Photos has loaded is kept for that. Nor does it say anything if the app itself breaks off the opening, because the user goes on to the search or comes back to the app.
- After every import the user picks the Range, and the search starts with that. Up to 5 minutes the whole Source is selected and one tap goes on. Of a longer one it is the first minute, and "Ganzes Video" takes all. The screen does not wait until the video is open, and neither does the button that goes on.
- The Range is picked in frames. The shortest is the number of frames closest to a second, or the whole of a Source that has fewer. The screen shows the closest second.
- The Project is in the Library by then, so the app can be closed while a part is picked. A Project with a Range is never asked for one again when it is opened, whether its search is over or not.
- Cancelling before the video is in the Library leaves nothing behind. Cancelling while the first piece of the Proxy is made goes back to picking the Range, with the one from before selected. The Project stays: opened again, it goes on where the search was.
- A search never starts in the background, also if the Project was opened there.
- The screen after the Range is picked lasts only until the first piece is finished (300 frames). Then the editor opens at the first Shot, and the search goes on behind it, see Editor.

## One pass over the Source: Proxy and Cuts

The Range is decoded once at full rate, with the screen kept on. Each frame goes to two places:

- **Proxy:** H.264, 8 bit, long side 1920 px at most, never larger than the Source, square pixels, a keyframe twice a second. It is turned for display like the Source. It is drawn by the same routine as the export, and the values keep their tags. The sound is not copied; the player takes it from the Source.
- **Proxy of a Source in HDR** (HLG, PQ): the same in HEVC with 10 bit, with the values and tags of the Source. Only the player shows it like that. The search for Cuts, Autoframe, similar Shots, the pictures of the Shots and those of the sheet for a Cut get Rec.709 in 8 bit, as from a film in H.264: `PlainPictures` draws it from the picture of the Proxy. So they find what they would find without HDR; another encoding alone moves the Crop of a Shot that Autoframe is unsure about just as much. `isHDR` in the plan of the pieces says which kind they are; it is missing for all others, so pieces from before are not continued in HDR.
- An older Project whose Proxy is in Rec.709 stays like that. Making it anew would take minutes with the app open, only to look better. Another part, or the video imported again, is in HDR.
- **Cuts:** every frame, as 64 by 36 cells of the finished Proxy picture. Anything less than the full rate is not frame-exact. The method is our own code; [PySceneDetect](https://www.scenedetect.com) (BSD-3) is the reference it is compared with.

A Cut is found like this:

1. **Hit:** brightness and colour change by at least 6 of 255 levels per cell, and less than three quarters of the edges of the two pictures lie in the same place. They are compared at every offset of a few cells, so neither light nor movement makes a hit by itself. Rows and columns at the rim that are dark in both pictures are left out: the edges of black bars lie in the same place in every Shot. The change is the mean over what lies between the bars, otherwise a dark Shot in a narrow picture would stay below the limit. Here a bar has to be certain, because a dark scene would become more sensitive: rows or columns of one even black, equally wide on both sides, for the last half second at least. Black on all four sides is no bar but something small on black, such as writing. Without bars the numbers are those of the whole picture.
2. **Second check:** the change has to stand out from those just before and after, by a factor of 1.6 or more: up to 5 if many edges still lie in the same place. It counts for more if the pictures nearby are alike and only these two are not. Without this, fast hands in front of a still camera or a whip pan look like Cuts. "Just before and after" is one frame at 24 frames per second and five at 120, because a Source may store every picture several times. So a Shot has to be longer than that.
3. **Flash:** if a hit makes the picture nearly white, or a black one follows, and the picture from before is back within a quarter of a second, neither end of it is a Cut. Nearly white means that a quarter of it is as bright as it gets and hardly anything became darker. Back means that more than half of the edges lie in the same place again and less than half of the change is left. A short Shot between two pictures of the same camera is no flash.
4. **Something in between:** the pictures on both sides are compared, if
   - the one between them is a mixture of both, as a change of the frame rate with blending leaves it. A mixture is as far from both together as they are from each other (15 % tolerance), and not nearly the later one. The Cut is on the first frame that shows mostly the new Shot. A dissolve over two pictures or more would look the same, only that the change goes on before or after, so the changes nearby count 2.5 times.
   - one or two pictures between them are all black or white. Each may be stored several times, as above. The Cut is on the first frame after them. The longer the gap, the more anything has moved in it, so the changes nearby count half as much again for every frame in the gap. The step out of the gap has to be at least half as large as the change across it. If it is not, the new Shot itself began dark or white, and its Cut stays where it was.

   The rest is as in 1 and 2. If the picture from before a flash is back, 3 comes first.
5. **Black end:** a hit after which everything is black up to the end of the Range is not a Cut.

Dissolves and fades are not hard Cuts and are not found. The sensitivity is one number that scales the limits of 1 and 2.

iOS takes decoder and writer away when the app goes to the background, and the piece in progress is lost. The work goes on after the last finished one. For this each piece keeps next to it:

- what the pass was asked for: version of the method, Range, rate, sensitivity, size of the Source file (if one differs, it starts again from the first piece),
- the number of the next frame, the Cuts and the number of replaced frames so far,
- the last two small pictures, to compare the next one with, and the one from before a gap,
- the changes of the last frames, as many as the second check looks back, and the bars,
- hits whose second check still needs frames that come later, each with the small picture from before it, in case it is a flash.

A piece counts only when its film and its state are both completely written, the state last. Who only needs the film, such as Autoframe, reads nothing of the state but what the pass was asked for, so the films of an older version stay good. The film is written first under a name of its own in every pass, and passes in the same folder run one after the other: one that was cancelled needs a moment to stop. If the disk is full, the finished pieces stay and the pass can go on later.

After every frame the pass reports how many are finished, and after every piece the Cuts that are certain by then. They are also in the state of the last finished piece. The pictures of the Shots come from the films. The last Shot has no end yet, and its middle would be another frame with every piece. So until then its picture comes from its first 300 frames.

The pass can be told to wait. It stops before its next frame and goes on there, and the piece it is working on is not lost. So playing and dragging can come first if an iPhone cannot decode both. Whether that is needed has to be measured; until then `SearchPriority.playerNeedsBrake` in the app is off. It is the only switch. The brake is released while the player waits for the pass.

## Suggestions

They run only when the user asks for them, for all Shots, for picked ones or for one, and can be undone in one step. They read the Proxy, a few frames per second.

- **What it looks at** (`Attention`) is one of two: whatever moves, the default, or people first. The app has one choice, kept in its settings and not in the Project. It counts for a run for all Shots, and for a Shot that Autoframe has not looked at yet. Each Shot remembers what was looked at in it, so one can be another way than the rest and stays so when it is asked for again. Who has switched a Shot alone in the editor has changed it by hand: it keeps this choice and its Crop, and a run for all Shots leaves it out, as moving all Shots does. Undo takes that back too, and back to the centre ends it. If it is picked with others in the overview, that run sets it anew, but with its own choice, while all others get the one of the app (`ShotList.ownAttention`). If nothing was found and the Shot is in another Mode, it is not marked. A suggestion from before there was a choice was for people. A value of a newer version is kept and counts as movement.
- **Pictures:** three a second, at least three per Shot, the first and the last among them. For each but the first also the one a twenty-fifth of a second before, only to see what is fast. Only the two before are kept, small and grey.
- **Faces and people**, only with people first: Vision, each request in a fixed version. Its results may still differ between iOS versions, so tests allow a tolerance. A head is followed from picture to picture, also at walking pace, past a camera that pans and while somebody turns away. Everybody gets the head that is closest to where he should be by now, all heads of a picture at once, so two people who pass each other stay two. Whoever is gone is expected back for five seconds, or for four times as long as he was seen before, so somebody important who is hidden for a while stays one person. Whoever runs is somebody new in every picture; the largest of these heads in each picture are taken together as one person.
- **Movement in the picture:** Vision lays the picture before over this one, first as a plain shift, then with perspective, and gets only the contrast to the surroundings to do so: something bright in front of the camera must not count as the camera. What is left is compared in cells of 10 px (in a picture of 320), by contrast and not by brightness, so light, noise and compression do not count. If hardly anything fits, the two pictures are not compared.
- **Autoframe for movement:** one still Crop, the one that holds most of what moves in the whole Shot. What changes within a twenty-fifth of a second counts eight times as much as what changes within a third of a second, because it is about eight times as fast. So hands on the keys come before the body that sways behind them. A place that holds nearly as much as the best is as good, because movement has no clear edge; then the middle of the movement decides. If it is wider than any Crop, the best one still shows more than the centre does.
- **Autoframe for people first:** one still Crop that keeps faces inside for the whole Shot, else people, else what moves, as above. The largest Subject that is there longest comes first, others count if they fit in as well. Small people in the background are no second Subject. How much somebody counts goes down evenly with his size: a face up to a seventh narrower than the main one counts in full, because that much one and the same face varies from picture to picture, and one half as wide not at all. Somebody without a face counts in full only if he is as large. A head that fits into the Crop is shown whole, as far as it holds still; of a larger one the hair may be cut. There is a little more room where a face looks and less above a head than below.
- It is always the largest Crop, nothing zooms in by itself.
- **No Subject:** hardly anything moves, in less than one of 250 cells, and with people first there is also no face and no person, or only somebody in fewer than one of five pictures, whether he could be followed or not. Such a Shot keeps its Mode and its Crop and gets no "?". One from an earlier run goes away, with its Doubts and a suggested Movement that is not switched on. The result lists these Shots apart from the suggestions, also when the user asks for one Shot, so the app can say how many there are.
- **Confidence** starts at 0.95 for a face and 0.75 for a person or movement, and each Doubt lowers it: a second Subject that does not fit in, a Subject that leaves the Crop or is seldom seen (a head of his size outside of it counts as him, if he is not seen in that picture), a fast camera behind people without a face. For movement these are: more than half as much again in a place the Crop does not touch, movement that goes from place to place, so that each picture alone would have a much better Crop, movement in few of the pictures, and a camera so fast that more than a quarter of the pictures could not be compared. Below 0.5 the Shot gets the "?", which means "look here, there is probably a better place". So cut hair is no Doubt, and neither is a face wider than the Crop, as long as the Crop shows as much of it as it can hold. The less a Crop cuts off, the higher the Confidence is.
- **Movement possible:** the Shot has at least 2 seconds, the camera stands still, the Subject is seen in four of five pictures and goes from one place to another by at least half a Crop, and a Crop that moves by the formula keeps the face inside. The two ends are stored in the Mode Movement, which stays off, with a mark that they are a suggestion. The next suggestion replaces only those. As soon as the user changes them they are his, and his stay, also without the mark "changed by hand".
- **When the user chooses Movement** and the Shot has none yet, the app looks for one right then, for this Shot only, by the same rules and with what is looked at in this Shot. For movement it follows whatever moves in front of the still camera, from where that is at first to where it is at last, if a moving Crop holds at least four fifths of it. What is found takes the place of the values the Movement began with, unless the user has touched the Shot meanwhile. It belongs to the same step for undo. If nothing is found, if Autoframe is running or if the end of the Shot is not known yet, nothing happens and nothing is said. Whatever else needs the Proxy ends the search, and so does leaving the Shot: nothing changes unseen. Whoever chooses the Mode again then gets another search, unless the ends were touched meanwhile.
- **Similar Shots:** Vision's feature print of a Shot's middle picture, up to a distance of 0.55. They make the Groups of the overview, and the other Shots of its Group are what "Mehr" offers for a Shot in the editor, the closest first. Those set by hand are in that list but not selected, and the user decides. In the simulator Vision's feature print cannot tell pictures apart, so there the brightness of the picture takes its place; only the tests of the app see that.
- **Groups** (`ShotList.groups`) are worked out and not stored. In order of time a Shot joins the Group in which it looks like at least half of the Shots, the closest one if there are several, else it begins a new one. So a chain of small differences does not put two cameras together, and a Shot that is found later never changes where the ones before it are. One Shot alone is no Group.
- **Corrections** are stored in the Shots themselves, so they survive every change of the Cuts and undo takes them back: a number for the Group, or 0 for a Shot that belongs to none and gets none by itself. The numbers mean nothing but "the same one". With every correction all Shots that have been looked at get one, also in other Groups, and one that is alone gets one of its own: what the user has seen then is what he has corrected, and no Shot he did not pick may change its Group because of it. Placed Shots come first when the Groups are worked out. Those that are found later go by their looks and may still join them. Of a split Shot both parts keep the number, unless it was alone: then the looks of the second part decide.
- The letters are given by `GroupNumbers` as long as the Project is open: a Group keeps the letter of the one with which it shares the most Shots, and new ones come last.
- A result nobody can see is no step for undo, for example if the Crop is the same as before and only the suggested Movement is new. It is kept all the same.
- A Shot that was changed by hand is never touched, unless the user asks for this one Shot or has picked it. Whatever he changes while Autoframe is at work comes first: the suggestion for that Shot is dropped.
- The search for Cuts may go on behind a suggestion, for example after a larger Range was picked. A Cut in a Shot splits it as the user would, only that the second part looks like every new Shot, without Doubts. A Shot that gets longer keeps its Crop and its "?", but a suggested Movement that is not switched on goes away: its ends belong to the frames Autoframe has seen.
- Suggestions read only a Proxy that was made for the same Range and rate.
- **In the app** there is one run at a time, for all Shots, for picked ones or for one. The user goes on watching and editing meanwhile. The result comes in one step at the end, and not while a finger is on the picture. Cancelling, the background, an export and closing the Project end the run, and then nothing has changed. While Cuts are searched, a run for all Shots waits until all are found, and one for a single Shot or for picked ones until their ends are; the button is dimmed and says so when it is tapped. If a Cut is found in the Shot Autoframe is looking at, the suggestion is dropped and the app says so. Another Mode and back to the centre end a run for this Shot alone, and back to the centre for all Shots ends any run. Every run writes to the log how long it took, and how much of that went into faces and people and into movement.
- **Switching** what it looks at searches at once in the editor, for this Shot only, and is one step for undo together with the new Crop. While it searches the button shows the new choice; a second tap or "Abbrechen" takes it back. In the overview it only switches, because a search would be about all Shots. If nothing moves in a Shot that is not in Autoframe, there is no such button, so the message offers to try people first.
- The "?" is only on a Shot whose active Mode is Autoframe, so it goes as soon as the user changes the Crop.
- Shots are compared only while a sheet or "Ähnliche" in the overview waits for it. One whose end is not found yet is not offered (`Project.comparable`), so the list is another one when the search is over, even if no Shot has changed. What has been seen is kept until the Project is closed. The Shots that get the Crop of another one count as changed by hand.

## Preview

`AVPlayer` plays a composition of all Proxy pieces with the sound of the Source. A video output hands over each picture with its time, the time gives the frame number, and the drawing routine draws `crop(f)` of exactly this picture, in the Shot this frame belongs to. Picture and Crop can never be one frame apart. At the end of a Shot it goes on into the next one. Repeating one Shot is an option that is off at first; then the player jumps back, and the last picture stays until the first one is there. As long as a finger holds a Shot, the video does not run out of it either.

- Where a Shot ends is never told to the item that plays: any change of `forwardPlaybackEndTime`, even to the same time, throws away what is decoded ahead and stops picture and sound for a moment. The end is looked for with every picture that is asked for, a little before it is seen. So nothing happens when a finger takes a Shot or lets go of it, only when the end is reached.
- Every piece lies in the composition at the time of its first frame, so a rounded time never adds up. The frame of a picture is found as in the Timeline, with half a frame to absorb the rounding.
- While the player searches for another frame, the picture before stays, together with its number. So the Crop never belongs to a frame that is not seen, and the mark on the bar moves on at once.
- It draws only when there is another picture, another Crop or another size. Its display link sleeps as long as the player stands still.
- Drawing waits neither for the GPU nor for the main thread: one picture is on its way, and of those that come in the meantime only the last one counts. The frame around the Crop moves in the same transaction as the picture.
- **HDR** goes to the screen with the numbers of the film as red, green and blue in 10 bit, in the colour space of BT.2100 it names. The layer may be brighter than the white of the interface, and says whether it is HLG or PQ. The curve and the fitting to the screen are the system's, as in its own player. The white of the interface stays as it is, light shines above it. How far depends on the screen and its brightness.
- The picture on the screen has the size of its place in pixels, so it is as sharp as the Proxy allows. Pixels that are missing in the Source are not seen here; the editor says so in words.
- The app is heard with the ringer switched off. Music from other apps goes on until something is played here.
- **While the pass is running** the film has the finished pieces and grows with every one. A composition cannot change while it is played. So shortly before the end of what is there, a second player gets the longer film ready and starts at the moment the first one ends, by the same clock. Right after `play` that clock still stands for a moment, so the second player waits for it. If the device cannot play two at once, the longer film is opened when the first one has ended, with a short stop. Picture and sound come from one composition each, so they stay together. While nothing is played, the longer film is taken when a frame from it is asked for.
- If the player catches up with the pass, the last picture stays and it reports that it waits. With the next piece it goes on by itself. `play` on the last picture there is waits too, instead of going back to the start.
- The sound is put into every longer film as a whole, so it has no seam between two pieces.
- If a piece of the Proxy is missing or damaged, the pass makes it again on request. The Shots stay as they are.

## Editor

- `OpenProject` holds the Shots. The editor knows only what is looked at: which picture, which Shot, Finished or Whole View, and what the bar runs over. One Shot at a time; several are changed in the overview.
- What is used all the time is at the bottom, for the thumb: the bar, the strip of Shots, the Modes and the scissors.
- The bar runs over the Shot, or over the whole video after a tap on the button that says where in it the picture is. The choice stays when another Shot is picked. On the bar of the whole video a finger goes through all Shots; the one at the picture is marked, and so are the Cuts, unless they would be closer than 4 points on average.
- The buttons on the picture are at the lower right, right above the bar (`ThumbButtons`). From the bottom, in every Mode: Shot or whole video with the time, Finished or Whole View, back to the centre, at most one that belongs to the Mode (in Autoframe what it looks at, in Movement the curve; its sign shows what is, not what a tap brings), and the interface of another app. What is not always there is at the top, so the others never move. Messages lie to the left of them. While a finger moves the Crop all of them are gone. While the video runs on from one Shot into the next, or a finger on the bar goes there, they stay as they were, and the one of the Mode is dimmed where the Shot has another Mode.
- In the Whole View the picture lies above the middle, so that the buttons are below it. On a screen too low for that they stand in pairs, filled from the corner.
- The row of Modes shows the Mode of the Shot. Choosing Autoframe shows the suggestion the Shot already has, and looks for one only if there is none.
- **Movement** opens in the Whole View, with a green box for the start and a red, dashed one for the end; the other Modes remember a view of their own. A finger on a box picks that end, goes to its frame and moves it alone. In both boxes at once the closer grip counts (`MovementBoxes`, the same places that are drawn). Beside the boxes it moves both. Two fingers size the picked end, or both if none is picked. The picked box is pale, so that nothing lies over what the user looks at. For VoiceOver the picture has actions that pick an end, and the others then move and size that one. Playing begins at the start of the Shot and picks none.
  - "[" and "]" at the ends of the bar set the time of an end to the frame that is seen and pick it, see "One formula for the Crop" for what happens to the other end. On the bar of the Shot both times are marked, and a finger that comes closer than 5 points, and closer than a quarter of a second, goes to the mark. Nothing but these two buttons sets a time.
  - The curve is the button of the Mode in the column. Turning the Movement round is in "Mehr".
  - The view, "[" and "]" stay like the other buttons while the video runs on into another Shot. If that has no Movement they are dimmed.
- **While the search is running**, `OpenProject` takes what every finished piece brings: first the new Shots, then the longer film for the player. This does not depend on the screen that is seen.
  - A Project that is opened again before the search is over opens in the editor and goes on searching, also after a search that has failed.
  - A tile behind the last Shot says how far the search is. In the strip it stands outside of the row, so nothing moves when Shots are added, and the strip does not follow the video while it is pushed. The count is "11+".
  - The bar shows what can be seen as a line and the rest dashed: for the whole video the rest of the Range, for the last Shot a fixed part, because nobody knows its length.
  - A finger keeps its Shot. If a Cut is found in front of the frame that is seen, the picture goes to the last frame of that Shot.
  - Export waits until all Cuts are found. Its button is dimmed, not disabled, and says so when it is tapped.
  - If iOS takes the decoder away, the search starts again after a second, at the last finished piece. After three more tries without a new frame it has failed.
  - If the search fails, the Shots stay and can be edited, and a message offers to go on. It says that the video may be damaged only if neither a decoder that hung nor iOS was the reason. The player does not wait then. Only without a finished piece the problem takes the whole screen.
  - The screen stays on as long as the search is running, because iOS stops it in the background. Back in the app it goes on by itself.
- **Overlay:** the interface of TikTok, Instagram Reels, Facebook Reels or YouTube Shorts can be laid over the Finished View, if the target ratio is 9:16. Which one is kept in the settings of the app, not in the Project. It is a layer of the picture view, between the picture and the small one in the corner: no finger and no VoiceOver meets it, it is drawn once for each app and size, and nothing of it can get into the Proxy, the pictures of the Shots or the export. With it the picture ends above the bar. While the video plays no message about the Crop lies on it.
- A gesture starts from the Shots it began with, see `Framing`. It is one step for undo and is saved at its end, or when the app leaves the screen.
- Undo goes to the Shot it changes if that one is out of sight.
- The pictures of the Shots are read when they come on screen and dropped when they leave it.
- Everything the fingers do can also be done with VoiceOver, in the editor and in the overview: zoom by swiping up and down, moving through the actions of the picture. In the overview they are at the pictures that are picked, or below the list if all move.
- The editor is closed before an export starts, because both need a decoder and memory.

## Overview

`Overview` holds which Shots it is about and what was done last, `Moving` what the fingers do in the pictures. The Shots are only in `OpenProject`, and there is one history for the overview and the editor.

- **"Alle | Ähnliche | Einzeln"** is always in the header. "Alle" and "Einzeln" show the Shots in order of time, "Ähnliche" the same list by Groups. The grid makes only the tiles that are seen, and only those are drawn again while a finger moves. A Shot that goes to another part of the list gets a new tile there: SwiftUI would keep the old one and never draw it again.
- **Picking:** in "Ähnliche" a tap picks the Group without what was changed by hand, but always the Shot that was tapped; from then on taps take single Shots out and put them back. The circle in the heading picks all or none. There is one Group at a time. In "Einzeln", and for Shots without a Group, taps add up. What is picked stays when the user goes from one of the two to the other. While "Einzeln" moves, there is always a Shot in the whole picture. If nobody has picked one, it is the one the editor has shown last, and that is only a suggestion: the first tap on another Shot takes its place, a tap on the same one keeps it, and it is gone in "Ähnliche" (`ShotPicks`). The large button opens the Shot that was tapped or moved last. Moving, Autoframe and the way back to the centre are then for the picked Shots, and what is moved counts as changed by hand.
- **The header:** with nothing picked it has the way back and "Export". With something picked, or while it moves, it has undo, redo and "Fertig", which ends both.
- **Without undo in the header** a message says what was done and offers it. It stays until something else is done, also after "Fertig", and then offers to do it again. "2 unsicher" in it goes to the next Shot with a "?". Why Autoframe has changed nothing stays there too. Everything else that is said goes away by itself (`Notice`).
- **Groups are corrected** in the same place: "Wohin gehört Shot 16?" takes the place of the buttons, so the Shots stay in sight. No Crop changes, so a run of Autoframe goes on and keeps its result.
- **Shots found meanwhile** never move the list under a finger. They wait until it is lifted and the list stands still, and then what was at the top stays there. Nobody has picked them, so they are not picked, also in a Group that is.

Moving:

- **Alle:** after "Verschieben" a finger on any picture moves all of them, two fingers zoom. Those that were changed one by one stay, are dimmed and say so.
- **Ähnliche:** a finger on a picked picture moves the picked ones right away, everywhere else it scrolls the list. `Overview.dragsAtOnce` is the only switch for that; without it "Verschieben" comes first here too.
- **Einzeln:** the whole picture of the Shot that was picked last is below the list, with the frame around its Crop. The frame goes with the finger, and the others move by as much.
- The buttons for what moves are below the list, always in the same place.
- A finger that sets out up or down scrolls the list if the picture under it has no room there, or if there is none under it. This is decided once, in the first 5 points, and then holds until the finger is lifted. The list waits for it.
- While all move, one tap in the list counts only on the tile of a search that has stopped: the search goes on. The words about it above the list, with a button of their own, are gone meanwhile.
- While Autoframe is running its progress and "Abbrechen" are above the buttons at the bottom.
- In the list two taps mean nothing: whoever stops a list that rolls and pushes it on taps twice too.
- Undo shows the Shot it changes for a moment if it is not a picked one.

## Tutorial

Six cards (`TutorialCard`) that move. By itself it comes once, before the first video: seen to the end and skipped are the same (`Settings.hasSeenTutorial`), and whoever has videos already does not get it. "So geht’s" on the first screen always opens it at the first card.

- A drawing is worked out from one `Moment`, the seconds since its round began, as in the mockups. So it can be started, stopped and shown at any moment, and with "Reduce Motion" it is one still picture. Only the card on screen runs, and only while the app is in front.
- The parts of the app in it are the real ones (`BarButtonFace`, `EndButtonFace`, `PlayBar.Line`, `KindChoice`, `GroupHeading`, `OverlayLayer`), so they change with the app. None of it opens a Project or plays a video.
- The drawings are silent for VoiceOver, the words below them say the same.
- Debug builds with the Library of a test never show it by themselves, unless the test asks for it (`TestHooks.showsTutorial`).

## Interfaces of other apps

The places are in `AppOverlay`, in pixels of a film of 1080x1920, and nowhere else. They were measured on 2026-12-25 in pictures the services publish themselves:

| App | Measured in | What the service asks advertisers to keep free (top, bottom, left, right) |
| --- | --- | --- |
| TikTok | App Store, version 48.3.0 of 2026-12-22 | 240, 660, 120, 120, and 300 on the right below 840 ([template](https://ads.tiktok.com/help/article/tiktok-auction-in-feed-ads), June 2026, 720x1280 there) |
| Instagram Reels | App Store, version 460.0.0 of 2026-12-22 | 14 %, 35 %, 6 %, 6 % ([Ads Guide](https://www.facebook.com/business/ads-guide/update/video/instagram-reels)) |
| Facebook Reels | App Store, version 591.0.0 of 2026-12-17 | no page of its own found, taken as for Instagram |
| YouTube Shorts | Google's pictures of the new player, [2026-06-26](https://chromeunboxed.com/youtube-shorts-makeover-adds-2x-speed-and-a-clear-screen-mode-but-removes-the-dislike-button/) | 288, 672, 48, 192 ([template](https://support.google.com/google-ads/answer/13547298)) |

- The free zones are for ads, which have more text and a button at the bottom. So they are a check and not the measure: no part may lie inside of them (`AppOverlayTests`). At the right the buttons of Instagram and Facebook begin higher than 35 %, so there the zone ends at 853.
- In the pictures the video fills the screen down to the row of tabs, which is taller than 9:16. So the height of that area counts as 1920, and what the phone cuts off at the sides (40 to 96 pixels each) is not shown. That is why the buttons are not right at the edge. How much a phone cuts off depends on its screen.
- Instagram shows two forms in the App Store, with the row of tabs below the video and floating on it. The second is drawn: it covers more. The first has its name and text about 150 pixels lower.
- The App Store still shows YouTube's player from before the change of June 2026, with a thumb down.
- The symbols are our own, the texts are made up, and only the names of the services are used.

## Drawing and export

```
FrameSource -> Metal (Crop and scale per frame) -> AVAssetWriter (H.264 or HEVC, sound) -> MP4
```

- One Metal routine for Proxy, preview and export, `PictureDrawing`. It takes the Crop in fractions of a pixel and works directly on the brightness and colour planes, each with its own sample position, which the file names (left if it does not). ProRes is asked for in planes too, which the decoder fills itself: 4:2:2 with 10 bit, 4:4:4 with 12 bit in planes of 16 bit. Whether every value survives that is not measured yet.
- It works in two steps, rows and then columns. The weights of the filter (spline over three samples to each side) are worked out on the CPU in double precision for every column and row of the result, so the GPU only multiplies and adds. The filter gets wider when the picture shrinks, otherwise fine detail flickers. Rotation, mirroring and pixels that are not square are only another place to read from.
- The second step is a function in the shader. What comes after it is the only part that differs: storing the values, turning HDR into Rec.709, and the picture for the screen: there the stored values become red, green and blue in the colour space the file names, and the system does the rest.
- Because nothing is converted to RGB, Rec.709 and log pass through unchanged and keep primaries, transfer, matrix and range, also where the file leaves one out. MP4 has no place for the name of a log curve (Apple Log), so that one is lost. From 10 to 8 bit the values are rounded, without dithering.
- **HDR** (HLG, PQ) becomes Rec.709 in 8 bit exports, and for whoever looks at the Proxy but the player, after scaling. Both are turned into the light of a display, HLG as on one with 1000 cd/m², then into the primaries of Rec.709 and a gamma of 2.4. Light up to half of white on paper (203 cd/m²) stays what it is; above, a curve bends it so that 1000 cd/m² just reaches the end of the range. White on paper becomes 211 of 235 in both. The strongest of red, green and blue decides for all three, so highlights keep their hue. A 10 bit HEVC export stays HDR, with the values and tags of the Source. The data of Dolby Vision, which an iPhone records on top of HLG, are not copied: the film is plain HLG. `SourceFacts.becomesRec709` is the only place that decides this. The drawing routine asks it, and so does the screen for the export, which says for each kind of file what happens to HDR.
- One encode. At most 8 drawn pictures wait for the encoder; a 5952x3968 frame in 10 bit takes 71 MB (4:2:0) or 94 MB (4:2:2).
- **Sizes:** "Social" has a short side of 1080 px, "Maximum" has the pixels of the largest Crop. All Shots have the same size, both sides are even. The formula gets the ratio of the finished film as `Z`, 1214 to 2160 and not 9 to 16, so even sides distort nothing and in "Maximum" a pixel stays a pixel.
- **Files:** MP4 with H.264, 8 bit, by default; HEVC 10 bit as an option, and automatically when the film is beyond level 5.2 of H.264 or has a side of more than 4096 px.
- **Before the first frame** the free space is compared with what the film will need, and one picture is encoded in the wanted size: whether an encoder exists is known only then.
- The film is written next to its place and moved there when it is complete. A cancelled or failed export leaves nothing, and the film before it stays. If its place is the Source, however the path is written, it is refused.
- **Sound:** what a player plays, that is all tracks that are switched on.
  - One track in AAC with one or two channels and without cuts in its edit list is copied. Everything else is encoded to AAC, 96 kbit/s for each channel, 44.1 or 48 kHz.
  - Several tracks are mixed into one with two channels.
  - More than two channels become two. The system mixes channels that have a name (5.1).
  - Channels without a name, as cameras and recorders write them, get one first, in each track by itself: the system would put them on the left side or drop them. One alone is mono and heard on both sides, of several the first two are left and right, and the others are left out. So two tracks with one channel each are both heard on both sides.
  - Without sound in the exported part the film has no sound track.
  - The film starts with the first frame of the Range, and the sound is moved by the same amount. The packets before it that the decoder needs are in the file, and its edit list hides them.
  - If the sound cannot be read on for 20 seconds, the export fails and can be started again.
- Photos gets the film under a second name for the same file. So the next export can take its place, or the user can delete it, while Photos still reads it.
- The app has to stay open during an export, and the screen stays on: without the GPU there is no drawing, and an iPhone does not promise the GPU in the background. If the export is interrupted, the Shots are safe and it starts again.

## To be measured first, on an iPhone 15 Pro

A small app without a real interface ([tools/iphone-measure](../tools/iphone-measure)) answers these before the parts that depend on them are built. It makes its own test videos.

| Question | Matters for |
| --- | --- |
| Which of 5952x3968 HEVC 10 bit (4:2:0 and 4:2:2), 8K and ProRes 422 HQ does it decode, how fast, and into which pixel formats? | which videos are refused, the drawing routine |
| Does it encode 5952x3968 as HEVC, 8 and 10 bit? | the size "Maximum" |
| Speed, memory and heat of a decode with a Proxy over 40 minutes in 4K | the pass over the Source, a warning before a long run |
| Does iOS 26 offer the GPU to a continued processing task (`supportedResources`), and does decoding and encoding go on in the background? | whether the app has to stay open |

On a slow pan a soft spot is off by 0.005 px at most, measured in the tests. That is the rounding to 10 bit; without it the same sum is off by 0.0001 px.

## Privacy and licences

- Nothing leaves the phone. The app asks for one permission: adding a finished video to Photos.
- Every library, font and model we ship must allow commercial use without having to disclose source code. So far that is one font, Instrument Sans (OFL 1.1). The app lists it on its own page.
- The stills in the tutorial are cropped from *Tears of Steel*, (CC) Blender Foundation, [mango.blender.org](https://mango.blender.org), [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). The first card says so. No other pictures of people are in the app.
