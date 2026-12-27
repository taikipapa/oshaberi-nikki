"""Build the word registration image and the overview. The rest are already in the store.

STORE_QA=<dir with words.png> python3 layout.py
Play takes eight phone images at exactly 9:16, so the page gets wider margins.
"""
import importlib.util
from pathlib import Path
from PIL import Image

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('ios', HERE.parent / 'ios-1.0.6-b40-ja/layout.py')
ios = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ios)

SIDE = 147
WIDTH = 1320 + 2 * SIDE
SIZE = (1440, 2560)


def swap(text, old, new):
    assert text.count(old) == 1, old
    return text.replace(old, new)


CSS = ios.CSS
for old, new in [
    ('body{width:1320px', f'body{{width:{WIDTH}px'),
    ('left:-340px;top:760px;width:2000px', f'left:-340px;top:760px;width:{WIDTH + 680}px'),
    ('body>*{position:absolute}',
     f'#stage{{position:absolute;left:{SIDE}px;top:0;width:1320px;height:2868px}}#stage>*{{position:absolute}}'),
    ('body>.tag,body>h1', '#stage>.tag,#stage>h1'),
    ('.night{inset:0;', f'.night{{inset:0 -{SIDE}px;'),
    # A round camera opening instead of the iPhone cut-out.
    ('left:50%;width:27%;height:0;padding-top:7%;', 'left:50%;width:6.4%;height:0;padding-top:6.4%;'),
    ('.bubble{left:52px;bottom:78px;width:720px', '.bubble{left:-60px;bottom:78px;width:850px'),
]:
    CSS = swap(CSS, old, new)

# Outer characters move with the wider margins: (old left, top) -> new left.
MOVES = {
    '01-cover': {(-110, 660): -110 - SIDE, (-130, 1130): -130 - SIDE,
                 (830, 640): 830 + SIDE, (840, 1130): 840 + SIDE,
                 (-120, 1806): -210, (620, 1806): 710},
    '03-feelings': {(-60, 1832): -130, (610, 1832): 680},
}


def convert(name, html):
    html = swap(html, ios.CSS, CSS)
    html = swap(html, '<body>', '<body><div id="stage">') + '</div>'
    moves = MOVES.get(name, {(710, 2208): 710 + SIDE})
    for (x, y), left in moves.items():
        html = swap(html, f'left:{x}px;top:{y}px', f'left:{left}px;top:{y}px')
    return html


ios.PAGES = {name: convert(name, html) for name, html in ios.PAGES.items()}
ios.W, ios.HERE = WIDTH, HERE

if __name__ == '__main__':
    ios.render()
    for name in ios.PAGES:
        path = HERE / 'screenshots' / (name + '.png')
        Image.open(path).resize(SIZE, Image.LANCZOS).save(path, optimize=True)
    w, h = 450, 800
    sheet = Image.new('RGB', (4 * (w + 20) + 20, 2 * (h + 20) + 20), '#f4eee6')
    for i, path in enumerate(sorted((HERE / 'screenshots').glob('*.png'))):
        image = Image.open(path)
        assert image.size == SIZE, path
        sheet.paste(image.resize((w, h), Image.LANCZOS), (20 + i % 4 * (w + 20), 20 + i // 4 * (h + 20)))
    sheet.save(HERE / 'all.png', optimize=True)
