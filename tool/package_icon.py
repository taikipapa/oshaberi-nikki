#!/usr/bin/env python3
"""Create native size variants from the unchanged published icon source."""
import json,subprocess,shutil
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

config=json.loads((repo/'app.json').read_text())['expo']['android']['adaptiveIcon']
res=repo/'flutter_app/android/app/src/main/res'
(res/'mipmap-anydpi-v26').mkdir(exist_ok=True)
(res/'drawable').mkdir(exist_ok=True)
shutil.copyfile(repo/config['foregroundImage'],res/'drawable/oshaberi_icon_foreground.png')
(res/'mipmap-anydpi-v26/ic_launcher.xml').write_text('<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"><background android:drawable="@color/oshaberi_icon_background"/><foreground android:drawable="@drawable/oshaberi_icon_foreground"/></adaptive-icon>\n')
(res/'values/colors.xml').write_text('<?xml version="1.0" encoding="utf-8"?>\n<resources><color name="oshaberi_icon_background">'+config['backgroundColor']+'</color></resources>\n')
print('Preserved original Android adaptive foreground and background.')
