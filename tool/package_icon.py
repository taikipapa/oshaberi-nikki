"""Package the approved edge-to-edge Miria and Leon art. Leave Expo intact."""
import json
import subprocess
from pathlib import Path

repo = Path(__file__).resolve().parent.parent
source = repo / 'store/icons/miria-leon-source.png'
ios = repo / 'flutter_app/ios/Runner/Assets.xcassets/AppIcon.appiconset'
res = repo / 'flutter_app/android/app/src/main/res'


def package(target, pixels):
    subprocess.run(['sips', '-s', 'format', 'png', '-z', str(pixels), str(pixels),
                    str(source), '--out', str(target)], check=True, capture_output=True)
    data = target.read_bytes()
    assert data[:8] == bytes.fromhex('89504e470d0a1a0a')
    assert data[16:24] == pixels.to_bytes(4, 'big') * 2
    assert data[24:26] == bytes([8, 2]), 'Expected opaque RGB'


for item in json.loads((ios / 'Contents.json').read_text())['images']:
    if 'filename' in item:
        size = float(item['size'].split('x')[0])
        package(ios / item['filename'], round(size * int(item['scale'][:-1])))
for density, pixels in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96),
                        ('xxhdpi', 144), ('xxxhdpi', 192)]:
    package(res / f'mipmap-{density}/ic_launcher.png', pixels)
package(res / 'drawable/oshaberi_icon_foreground.png', 432)
package(repo / 'store/app-store/icon-1024.png', 1024)
package(repo / 'store/google-play/icon-512.png', 512)
