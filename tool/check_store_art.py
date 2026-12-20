"""Verify the store PNG set, launcher dimensions and the handoff archive."""
from pathlib import Path
import json
import struct
import zipfile

repo = Path(__file__).resolve().parent.parent
store = repo / 'store'
ios = repo / 'flutter_app/ios/Runner/Assets.xcassets/AppIcon.appiconset'
res = repo / 'flutter_app/android/app/src/main/res'
targets = ['01-home', '02-score', '03-characters', '04-calendar',
           '05-analysis', '06-week']


def check(path, width, height):
    header = path.read_bytes()[:26]
    assert header[:8] == bytes.fromhex('89504e470d0a1a0a'), path
    assert struct.unpack('>IIBB', header[16:26]) == (width, height, 8, 2), path


expected = {'README.txt', 'preview.png'}
for folder, size, icon in [('app-store', (1320, 2868), 1024),
                           ('google-play', (1080, 1920), 512)]:
    name = f'{folder}/icon-{icon}.png'
    check(store / name, icon, icon)
    expected.add(name)
    for stem in targets:
        name = f'{folder}/{stem}.png'
        check(store / name, *size)
        expected.add(name)
assert (store / 'google-play/icon-512.png').stat().st_size <= 1024 * 1024
assert (store / 'app-store/icon-1024.png').read_bytes() == (
    ios / 'Icon-App-1024x1024@1x.png').read_bytes()
for icon in json.loads((ios / 'Contents.json').read_text())['images']:
    size = round(float(icon['size'].split('x')[0]) * int(icon['scale'][:-1]))
    check(ios / icon['filename'], size, size)
for density, pixels in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96),
                        ('xxhdpi', 144), ('xxxhdpi', 192)]:
    check(res / f'mipmap-{density}/ic_launcher.png', pixels, pixels)
check(res / 'drawable/oshaberi_icon_foreground.png', 432, 432)
with zipfile.ZipFile(store / 'oshaberi-nikki-store.zip') as archive:
    assert len(archive.namelist()) == len(expected)
    assert set(archive.namelist()) == expected
    for name in expected:
        assert archive.read(name) == (store / name).read_bytes(), name
print('12 portrait screenshots, two store icons, iOS/Android launcher sizes and 16 ZIP entries verified.')
