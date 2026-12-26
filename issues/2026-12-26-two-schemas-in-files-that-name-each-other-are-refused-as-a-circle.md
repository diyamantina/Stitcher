---
title: "Two schemas in files that name each other are refused as a circle"
state: open
labels: [bug]
created: 2026-12-26
updated: 2026-12-26
---
Status: read in the code at 0447886.

## What happens

`Stitcher.stitch` copies every file, so a file that leads back to itself could never be finished, and `resolveExternalRef` refuses it with `circularReference`. But a schema may contain itself: a tree has branches that are trees. That is valid in OpenAPI and common.

It also counts files and not places: a file that refers to another place of a file it came from is refused, although nothing goes round.

## What there is

`Stitcher.join` gives such a schema a name and refers to it (`JoiningTests`, "a schema that contains itself without a name anywhere gets one"). What has no contents at all is still refused. `stitch` is unchanged.

## To decide

Copying cannot express it, so `stitch` can only say more clearly what to do: use `join`.
