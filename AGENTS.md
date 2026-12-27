# Open Reframe: agent handover

Native iPhone app (SwiftUI, App Store) that reframes a finished video shot by shot. Everything happens on the phone.

## Read first

1. `CONTEXT.md`: the glossary. Use its terms verbatim.
2. `docs/architecture.md`: Timeline, Crop formula, project files, rendering. Code that contradicts it is a bug; change the document in the same PR if the design has to move.
3. The issue with its comments. "Decided <date> (Joshua)" is binding.

## Rules that are easy to break

- Frames are the anchor. Code that stores or compares Cuts in seconds is wrong.
- One `FrameSource` turns the Source into Timeline frames, for Proxy, analysis and export. Never write a second one.
- One Crop function and one drawing routine serve preview and export. Never write a second one.
- No SwiftUI in `ReframeCore`, no pixel work in the app target, nothing heavy on the main actor.
- No arrays of pictures. Frames go through a queue of a few pixel buffers.
- Automation never overwrites what the user changed by hand.
- A Project that cannot be read is never overwritten.
- Messages for users are German (du), plain and without technical detail. Details go to the log, without the user's file name.
- No network access, no analytics. A new dependency needs a reason in the PR and a licence that allows commercial use without disclosure.
- No real footage in the repo. Test videos are generated. The only exception are stills of the freely licensed film in `docs/mockups` and in the tutorial, credited in both.

## Building

- Swift builds only on a Mac. Who edits on another machine copies the worktree to a build folder on the Mac, builds there and never edits there.
- The Mac is somebody's work machine: one build at a time under the lock your brief names, only the tests of what you changed, own `-derivedDataPath`, deleted at the end. Reuse an existing simulator that nobody else is using; never create, erase or delete one for a run, each new one downloads gigabytes.
- Tests of `ReframeCore` run on macOS, without a simulator. The whole suite runs in CI on GitHub's Mac runners.
- Decoding, encoding, speed and memory count only when measured on a real iPhone. The simulator says nothing about them.

## Working agreements

- Code, comments, issues and commits in English. The interface is German.
- One short branch off `main` per change, in a worktree. PRs are squash-merged: the title becomes the commit on `main` (Conventional Commits, checked by `.github/workflows/pr-title.yml`).
- Every Swift and Metal file starts with `// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md`. `LICENSE` stays word for word.
- No attribution lines of any kind in commits, PRs, issues or files.

## Maintaining this file

Keep only what almost every session needs. Point to files instead of repeating them.
