#!/bin/bash
# From the repository root, pass the folder containing A.png … Z.png from Blender.
set -euo pipefail
renders=${1:?Missing render directory}
catalog=iOS/Assets.xcassets
for letter in {A..Z}; do
    if [[ ! -s "$renders/$letter.png" ]]; then
        echo "Missing render $letter.png" >&2
        exit 1
    fi
done
for letter in {A..Z}; do
    source="$renders/$letter.png"
    if [[ "$letter" == J ]]; then
        cp "$source" Design/MetalStud/V4/Hexjot-J-1024.png
        cp "$source" Mac/AppIcon.icon/Assets/Stud.png
        icon="$catalog/AppIcon.appiconset"
    else
        icon="$catalog/Stud-$letter.appiconset"
        mkdir -p "$icon"
        cp "$catalog/AppIcon.appiconset/Contents.json" "$icon/"
    fi
    cp "$source" "$icon/AppIcon.png"

    # Compiled app icons are not public UIImage assets. Keep just a small preview for the picker.
    preview="$catalog/Preview-$letter.imageset"
    mkdir -p "$preview"
    sips -s format jpeg -s formatOptions 91 -z 432 432 "$source" --out "$preview/preview.jpg" >/dev/null
    cat > "$preview/Contents.json" <<'JSON'
{
  "images" : [{ "idiom" : "universal", "filename" : "preview.jpg" }],
  "info" : { "author" : "xcode", "version" : 1 }
}
JSON
done
