# Shotwise: agent handover

Self-hosted web app that reframes a finished video shot by shot on a phone.

## Read first

1. `CONTEXT.md`: the glossary. Use its terms verbatim.
2. `docs/architecture.md`: Timeline, Crop formula, data model, rendering. Code that contradicts it is a bug; change the document in the same PR if the design has to move.
3. The issue with its comments. "Decided <date> (Joshua)" is binding.

## Rules that are easy to break

- Frames are the anchor. Code that stores or compares Cuts in seconds is wrong.
- Proxy and export share one function that builds the decode filters. Never write a second one.
- The Crop formula changes in Python, TypeScript and `testdata/crop_cases.json` together, or not at all.
- The user's file name never reaches a path, a command line or a log line that a command is built from. Run programs with argument lists, never through a shell.
- No frame lists in memory. Video goes through pipes with a bounded queue.
- Everything must run on arm64 as well as amd64, without a GPU.
- Messages for users are German, plain and without technical detail. Details go to the log.
- New dependencies and models: only licences that allow commercial use without disclosure. Say which in the PR.
- No real footage in the repo. Test videos are generated.

## Working agreements

- Code, comments, issues and commits in English. The interface is German (du).
- One short branch off `main` per change, in a worktree. PRs are squash-merged: the title becomes the commit on `main` (Conventional Commits, checked by `.github/workflows/pr-title.yml`).
- Run the tests your change touches while working. The whole suite runs in CI.
- No attribution lines of any kind in commits, PRs, issues or files.

## Maintaining this file

Keep only what almost every session needs. Point to files instead of repeating them.
