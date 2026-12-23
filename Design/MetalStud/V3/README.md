# Hexjot stamped stud

Archived Bold study. The app now uses the [V4 single-letter renders](../V4/README.md). The export commands below reproduce the earlier version.

The J render is the default artwork. MF is a layout proof only. Both use [Courier Prime Bold](https://fonts.google.com/specimen/Courier+Prime) and the polished V2 scene. The font and its OFL license are included here. Neither the font nor the Blender files go into the app.

In the J scene, select the crown and adjust the **Impression / J** shape key to vary depth and cavity shading together. The hidden text object preserves the source lettering. To stamp another name, run the generator on the blank V2 scene from the repository root.

```sh
studio=Design/MetalStud
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \
  "$studio/V2/Hexjot-Liquid.blend" --python-exit-code 1 \
  --python "$studio/V3/stamp.py" -- MF 1024 112 build/HexStudio/MF
```

Arguments are initials (A–Z, one or two), square resolution, Cycles sample count and an output path without an extension. Optional overrides are height, vertical center, impression depth in millimeters, then cavity brightness. At 4096 pixels or above, Blender also saves the editable scene. Use a fresh output path to preserve earlier versions.

For the shipped artwork, render J at 4096 with 128 samples. Downsample the RGB master to 1024 and copy that same PNG to both targets.

```sh
sips -z 1024 1024 Design/MetalStud/V3/Hexjot-J-4096.png --out Design/MetalStud/V3/Hexjot-J-1024.png
cp Design/MetalStud/V3/Hexjot-J-1024.png iOS/Assets.xcassets/AppIcon.appiconset/AppIcon.png
cp Design/MetalStud/V3/Hexjot-J-1024.png Mac/AppIcon.icon/Assets/Stud.png
```
