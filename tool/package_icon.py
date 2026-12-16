#!/usr/bin/env python3
"""Create native size variants from the unchanged published icon source."""
import json,subprocess
from pathlib import Path
repo=Path(__file__).resolve().parent.parent
source=repo/'assets/icon.png'
icons=repo/'flutter_app/ios/Runner/Assets.xcassets/AppIcon.appiconset'
for item in json.loads((icons/'Contents.json').read_text())['images']:
 if 'filename' not in item: continue
 pixels=round(float(item['size'].split('x')[0])*float(item['scale'].rstrip('x')))
 subprocess.run(['sips','-z',str(pixels),str(pixels),str(source),'--out',str(icons/item['filename'])],check=True,capture_output=True)
for density,pixels in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
 target=repo/f'flutter_app/android/app/src/main/res/mipmap-{density}/ic_launcher.png'
 subprocess.run(['sips','-z',str(pixels),str(pixels),str(source),'--out',str(target)],check=True,capture_output=True)
print('Packaged existing icon for iOS/Android; original unchanged.')
