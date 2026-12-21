#!/bin/bash
set -eu
cd "$(dirname "$0")/../flutter_app"
ios=ios/Runner/Assets.xcassets/LaunchImage.imageset
android=android/app/src/main/res
size_icon() {
  sips -z "$1" "$1" ../store/app-store/icon-1024.png --out "$2" >/dev/null
}
for scale in 1 2 3; do
  suffix="@${scale}x"
  if [ "$scale" = 1 ]; then suffix=""; fi
  size_icon "$((scale*168))" "$ios/LaunchImage$suffix.png"
done
size_icon 672 assets/launch.png
for spec in mdpi:168 hdpi:252 xhdpi:336 xxhdpi:504 xxxhdpi:672; do
  path="$android/drawable-${spec%:*}"
  mkdir -p "$path"
  size_icon "${spec#*:}" "$path/launch_mark.png"
done
