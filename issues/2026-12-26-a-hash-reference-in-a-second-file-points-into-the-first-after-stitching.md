---
title: "A reference that begins with # in a second file points into the first file after stitching"
state: open
labels: [bug]
created: 2026-12-26
updated: 2026-12-26
---
Status: read in the code at 0447886, not run.

## What happens

`Stitcher.stitch` leaves every reference that begins with `#` as it is (`resolveMapping`). In the first file that is right. In a second file `#/Size` means the place `Size` of that second file, and its contents are copied into the first document, where `#/Size` is another place or none.

    openapi.yaml    A: { $ref: './b.yaml#/A' }
    b.yaml          A: { properties: { own: { $ref: '#/Size' } } }
                    Size: { type: string }

The result holds `$ref: '#/Size'`, and the document has no `Size`.

## What there is

`Stitcher.join` reads such a reference in the file it stands in (`JoiningTests`, "a reference inside the second file means the second file"). `stitch` is unchanged: what it gives today stays the same for those who use it.

## To decide

Whether `stitch` gets the same mend in a version of its own, or is described as copying only.
