---
title: "Joining several files was run on macOS only"
state: open
labels: [test-coverage]
created: 2026-12-26
updated: 2026-12-26
---
Status: open. The README says that the library works on macOS, iOS and Linux.

`Stitcher.join` and its tests were run on macOS only so far. What it uses from the system is Foundation: reading a file, its kind, following links, and the parts of a path. The place where platforms differ most is a link: how `resolvingSymlinksInPath` treats a file that is not there. On macOS a missing file in a folder that is reached through a link is called missing, as it should be (`JoiningTests`, "a file that is not there is called that, also when the folder is reached through a link").

## What to do

Run the tests on Linux and in an iOS simulator, and write here what they said.
