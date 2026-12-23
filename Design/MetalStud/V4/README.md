# Hexjot single-letter icons

The polished V2 scene carries a 2.59 mm capital in [Courier Prime Regular](https://fonts.google.com/specimen/Courier+Prime). The center is 1.625 mm below the center of the crown. The recess is 0.115 mm deep. In the 4K J scene, the Impression shape key controls both the depth and the cavity shading. The hidden text master holds the embedded font.

## Rebuild from the repository root

Use Bash on macOS with Blender 5.3. The default J uses the included 4K master. The other 25 icons are rendered directly at 1024 px. The final command replaces the app artwork and picker previews.

```bash
set -eu
studio=Design/MetalStud
out=build/letters
mkdir -p "$out"
for letter in {A..Z}; do
    if [[ "$letter" == J ]]; then
        sips -z 1024 1024 "$studio/V4/Hexjot-J-4096.png" --out "$out/J.png"
    else
        /Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \
            "$studio/V2/Hexjot-Liquid.blend" --python-exit-code 1 \
            --python "$studio/V4/stamp.py" -- "$letter" 1024 64 "$out/$letter"
    fi
done
bash "$studio/V4/package.sh" "$out"
```

To create a new editable master, use the same Blender command with arguments such as `J 4096 128 build/letters/Hexjot-J-4096`. The script saves a scene alongside the 16-bit PNG for sizes of 4096 px or larger. Use a fresh output path to keep the previous version.

## Packaging

J maps to the primary AppIcon on both platforms. Each other letter maps to a Stud-A through Stud-Z alternate in the iOS catalog, omitting Stud-J. The alternate names in project.yml drive the iPhone and iPad icon declarations. The Preview images are 432 px JPEGs used only inside the picker. The models, typography files and 4K master stay in Design.
