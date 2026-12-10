#!/usr/bin/env bash
# Export Play Store + Android launcher PNGs from the SVG sources (CKH-23).
# Needs: rsvg-convert (librsvg) and ImageMagick 7 (`magick`).
# Text uses Roboto (Apache 2.0); the script points fontconfig at Flutter's
# bundled material_fonts so the output does not depend on system fonts.
# Run from anywhere:  mobile/store_assets/render.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
src="$here/src"
play="$here/play"
res="$here/../android/app/src/main/res"
navy='#10172A'

flutter_root="${FLUTTER_ROOT:-$(dirname "$(dirname "$(readlink -f "$(command -v flutter)")")")}"
fonts="$flutter_root/bin/cache/artifacts/material_fonts"
[ -f "$fonts/Roboto-Black.ttf" ] || { echo "Roboto not found in $fonts" >&2; exit 1; }
fc="$(mktemp -d)"
trap 'rm -rf "$fc"' EXIT
cat >"$fc/fonts.conf" <<EOF
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "fonts.dtd">
<fontconfig><dir>$fonts</dir><cachedir>$fc/cache</cachedir></fontconfig>
EOF
export FONTCONFIG_FILE="$fc/fonts.conf"

mkdir -p "$play"

# Play Store: 512x512 icon and 1024x500 feature graphic, both without alpha.
rsvg-convert -w 512 -h 512 "$src/icon.svg" -o "$fc/icon.png"
magick "$fc/icon.png" -background "$navy" -alpha remove -alpha off "PNG24:$play/icon_512x512.png"
rsvg-convert -w 1024 -h 500 "$src/feature_graphic.svg" -o "$fc/fg.png"
magick "$fc/fg.png" -background "$navy" -alpha remove -alpha off "PNG24:$play/feature_graphic_1024x500.png"

# Launcher: adaptive foreground (108dp) + legacy icon (48dp) per density.
for pair in mdpi:1 hdpi:1.5 xhdpi:2 xxhdpi:3 xxxhdpi:4; do
  d="${pair%%:*}"
  k="${pair##*:}"
  fg=$(awk "BEGIN{print int(108*$k)}")
  lg=$(awk "BEGIN{print int(48*$k)}")
  mkdir -p "$res/mipmap-$d"
  rsvg-convert -w "$fg" -h "$fg" "$src/ic_launcher_foreground.svg" -o "$res/mipmap-$d/ic_launcher_foreground.png"
  rsvg-convert -w "$lg" -h "$lg" "$src/ic_launcher_legacy.svg" -o "$res/mipmap-$d/ic_launcher.png"
done

magick identify -format '%f %wx%h %[channels]\n' "$play"/*.png "$res"/mipmap-*/ic_launcher*.png
