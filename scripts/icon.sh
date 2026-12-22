#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/Bottery.iconset
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [[ "$scale" == 2 ]]; then suffix="@2x"; fi
        pixels=$((size*scale))
        magick -background none -size "${pixels}x${pixels}" assets/icon.svg -resize "${pixels}x${pixels}" ".build/Bottery.iconset/icon_${size}x${size}${suffix}.png"
    done
done
iconutil -c icns .build/Bottery.iconset -o .build/Bottery.icns
