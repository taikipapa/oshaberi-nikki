"""Rebuild Flutter portraits from the approved PNGs, never from WebP."""
import argparse
import ctypes as c
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MASTER = ROOT / 'artwork/portraits'
OUTPUT = ROOT / 'tool/flutter_portraits.json'
LIB = Path.home() / 'Library/Python/3.9/lib/python/site-packages/PIL/.dylibs'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def require(ok, context):
    if not ok:
        raise ValueError(context)


class PngImage(c.Structure):
    _fields_ = [('opaque', c.c_void_p), ('version', c.c_uint32),
                ('width', c.c_uint32), ('height', c.c_uint32),
                ('format', c.c_uint32), ('flags', c.c_uint32),
                ('colormap_entries', c.c_uint32), ('warning', c.c_uint32),
                ('message', c.c_char * 64)]


def convert(raw, quality):
    image = PngImage(version=1)
    try:
        require(png.png_image_begin_read_from_memory(c.byref(image), raw, c.c_size_t(len(raw))), image.message)
        w, h = image.width, image.height
        require((w, h) == (1086, 1448) and image.format & 1, 'Expected alpha and 1086x1448')
        image.format = 3  # PNG_FORMAT_RGBA
        pixels = c.create_string_buffer(w * h * 4)
        require(png.png_image_finish_read(c.byref(image), None, pixels, 0, None), image.message)
    finally:
        png.png_image_free(c.byref(image))
    ptr = c.c_void_p()
    size = webp.WebPEncodeRGBA(pixels, w, h, w * 4, c.c_float(quality), c.byref(ptr))
    require(size and ptr.value, 'WebP encoding failed')
    try:
        data = c.string_at(ptr, size)
    finally:
        webp.WebPFree(ptr)
    x, y = c.c_int(), c.c_int()
    decoded = webp.WebPDecodeRGBA(data, c.c_size_t(size), c.byref(x), c.byref(y))
    require(decoded, 'WebP decoding failed')
    try:
        require((x.value, y.value) == (w, h), 'Dimensions changed')
        alpha = pixels.raw[3::4]
        require(0 in alpha and 255 in alpha and alpha == c.string_at(decoded, w*h*4)[3::4], 'Alpha changed')
    finally:
        webp.WebPFree(c.c_void_p(decoded))
    return data


def main(args):
    source = json.loads((MASTER / 'manifest.json').read_text())
    result = dict(source, version=2, quality=args.quality, encoder='WebPEncodeRGBA', characters={})
    total = count = 0
    for name, entries in source['characters'].items():
        target = result['characters'][name] = {}
        for face, original in entries.items():
            folder = 'miria-approved' if name == 'miria' else 'portraits'
            path = Path('assets/characters') / folder / f'{name}_{face}.png'
            require(original['path'] == str(path), path)
            raw = (MASTER / path.name).read_bytes()
            require(digest(raw) == original['sha256'] and len(raw) == original['bytes'], path)
            data = convert(raw, args.quality)
            path = path.with_suffix('.webp')
            output = ROOT / 'flutter_app' / path
            if args.check:
                require(output.read_bytes() == data, path)
            else:
                output.parent.mkdir(parents=True, exist_ok=True)
                output.write_bytes(data)
            target[face] = dict(original, path=str(path), sha256=digest(data), bytes=len(data))
            count += 1
            total += len(data)
    text = json.dumps(result, ensure_ascii=False, indent=2) + '\n'
    if args.check:
        require(OUTPUT.read_text() == text, OUTPUT)
    else:
        OUTPUT.write_text(text)
    print(f'{count} WebP Q{args.quality}, {total} bytes, all dimensions and alpha planes identical')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lib-dir', type=Path, default=LIB)
    parser.add_argument('--quality', type=int, default=80, choices=range(101), metavar='0..100')
    parser.add_argument('--check', action='store_true')
    options = parser.parse_args()
    png = c.CDLL(str(options.lib_dir / 'libpng16.16.dylib'))
    webp = c.CDLL(str(options.lib_dir / 'libwebp.7.dylib'))
    webp.WebPEncodeRGBA.restype = c.c_size_t
    webp.WebPDecodeRGBA.restype = c.c_void_p
    main(options)
