"""Build the ten App Store images from the screens test/store_preview.dart writes.

STORE_QA=<dir with the screens> python3 layout.py
"""
import os
from pathlib import Path
import subprocess
import tempfile
from PIL import Image

HERE = Path(__file__).resolve().parent
ART = HERE.parents[1] / 'artwork/portraits'
SHOTS = Path(os.environ['STORE_QA'])
CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
W, H = 1320, 2868

CSS = '''
*{box-sizing:border-box;margin:0;padding:0}
body{width:1320px;height:2868px;overflow:hidden;position:relative;color:#482c28;
 font-family:"Hiragino Sans";font-weight:800;text-align:center;
 background:linear-gradient(#fffaf0 0 18%,var(--bg) 62%)}
body:before{content:"";position:absolute;left:-340px;top:760px;width:2000px;height:2400px;
 border-radius:50%;background:var(--bg)}
body>*{position:absolute}
body>.tag,body>h1{z-index:2}
.tag{top:88px;left:50%;transform:translateX(-50%);padding:15px 46px 17px;border-radius:50px;
 background:var(--c);color:#fff;font-size:42px;font-weight:700;white-space:nowrap}
h1{top:200px;left:0;width:100%;font-size:104px;line-height:1.36;white-space:nowrap;font-weight:800}
h1 b{color:var(--c);font-size:124px;font-weight:800}
.phone{border:20px solid #352929;border-radius:112px;overflow:hidden;background:#fffaf0;
 box-shadow:0 26px 50px #6b43304d}
.phone img{display:block;width:100%}
.phone:after{content:"";position:absolute;top:2%;left:50%;width:27%;height:0;padding-top:7%;
 transform:translateX(-50%);border-radius:99px;background:#1d1717}
.art{filter:drop-shadow(0 10px 18px #6b433040)}
.bubble{left:52px;bottom:78px;width:720px;height:270px;border-radius:78px;background:#fff;
 box-shadow:0 12px 0 #6b433026;font-size:55px;line-height:1.42;padding-top:62px;font-weight:700;
 white-space:nowrap}
.bubble i{position:absolute;top:-38px;left:50%;transform:translateX(-50%);font-style:normal;
 background:var(--c);color:#fff;font-size:42px;line-height:1;padding:17px 48px 19px;border-radius:50px}
.bubble:after{content:"";position:absolute;right:-56px;top:94px;border:34px solid transparent;
 border-left:62px solid #fff;border-right:0}
.pill{left:50%;transform:translateX(-50%);white-space:nowrap;border-radius:90px;background:var(--c);
 color:#fff;box-shadow:0 12px 0 #6b433026}
.night{inset:0;background:linear-gradient(#fffaf000 17%,#aab4ea 34%,#7f8bd0);
 clip-path:polygon(50% 0,100% 0,100% 100%,50% 100%)}

.day-tag{top:572px;width:330px;color:#fff;font-size:58px;padding:16px 0 20px;border-radius:60px;
 border:8px solid #fff;white-space:nowrap}
.rays{left:-900px;top:120px;width:3120px;height:3120px;border-radius:50%;
 background:repeating-conic-gradient(#ffc2d8 0 9deg,#ffe2a8 0 18deg,#bdeedd 0 27deg,#c3dcfb 0 36deg,#dccbff 0 45deg);
 -webkit-mask:radial-gradient(#000 26%,#0000 60%)}
.seal{right:20px;top:1880px;width:300px;height:300px;border-radius:50%;background:#fff0a3;color:#a63765;
 border:10px solid #fff;font-size:50px;line-height:270px;transform:rotate(9deg);white-space:nowrap;
 box-shadow:0 12px 24px #6b433040}
.seal b{font-size:96px;vertical-align:-10px}
.note{font-size:36px;font-weight:600;width:100%;left:0}
'''


def phone(name, x, y, w, turn=0):
    return (f'<div class="phone" style="left:{x}px;top:{y}px;width:{w}px;'
            f'transform:rotate({turn}deg)"><img src="{SHOTS / name}.png"></div>')


def art(name, x, y, w):
    return f'<img class="art" src="{ART / name}.png" style="left:{x}px;top:{y}px;width:{w}px">'


def guide(name, who, one, two, w=640, x=None):
    y = H - 660
    return (art(name, W - w + 30 if x is None else x, y, w)
            + f'<div class="bubble"><i>{who}</i>{one}<br>{two}</div>')


def page(colour, bg, tag, one, two, body):
    return (f'<!doctype html><meta charset="utf-8"><style>:root{{--c:{colour};--bg:{bg}}}{CSS}</style>'
            f'<body><div class="tag">{tag}</div><h1>{one}<br><b>{two}</b></h1>{body}')


def main_phone(name):
    return phone(name, 180, 590, 960)


DAY = [(70, 560, 64), (590, 575, 46), (24, 1290, 56), (610, 1700, 60), (40, 1760, 50)]
NIGHT = [(700, 570, 50), (1230, 555, 64), (1262, 1330, 52), (690, 1690, 44), (1210, 1740, 60)]


def sparkle(points, colour):
    return ''.join(f'<svg style="left:{x}px;top:{y}px" width="{r}" height="{r}" viewBox="-10 -10 20 20">'
                   f'<path fill="{colour}" d="M0-10Q1.5-1.5 10 0Q1.5 1.5 0 10Q-1.5 1.5-10 0Q-1.5-1.5 0-10"/></svg>'
                   for x, y, r in points)


APP = 'おしゃべり日記'
PAGES = {
    '01-cover': page('#bc4935', '#ffd6ac', APP, '好きなキャラクターと', '毎日続く日記',
        art('reina_joy', -110, 660, 560) + art('jun_normal', 830, 640, 560)
        + art('serina_joy', -130, 1130, 620) + art('souta_joy', 840, 1130, 620)
        + phone('home', 290, 690, 740)
        + art('nagisa_joy', -120, 1806, 800) + art('leon_joy', 620, 1806, 800)
        + '<div class="pill" style="bottom:176px;font-size:92px;padding:22px 74px 28px">'
          '<span style="color:#fff0a3;font-size:124px">全82人</span>の話し相手</div>'
        + '<div class="note" style="bottom:66px;width:1130px;left:95px;padding:12px 0 14px;border-radius:40px;background:#fffaf0">一部のキャラクターは広告視聴またはプレミアム加入で解放</div>'),
    '02-score': page('#24678a', '#bde3ed', APP, '忙しい日は', '点数だけでもいい',
        main_phone('score') + guide('himari_joy', 'ひまり', '文章は書かなくても', '大丈夫ですよ！')),
    '03-feelings': page('#b03f60', '#ffc6d2', APP, 'うれしい日も 疲れた日も', '気持ちに寄り添う',
        '<div class="night"></div>' + sparkle(DAY, '#ffffff') + sparkle(NIGHT, '#fff3b8')
        + phone('joy', 36, 670, 610) + phone('low', 674, 670, 610)
        + '<div class="day-tag" style="left:176px;background:#d9552f">92点の日</div>'
        + '<div class="day-tag" style="left:814px;background:#4c5596">30点の日</div>'
        + art('momoka_joy', -60, 1832, 780) + art('seojin_content', 610, 1832, 780)
        + '<div class="pill" style="bottom:120px;font-size:66px;padding:34px 74px 38px">'
          '点数に合わせて 表情と言葉が変わる</div>'),
    '04-voice': page('#a84a14', '#ffda82', APP, '話すだけで', '言葉が文字に',
        main_phone('voice') + guide('kaito_joy', 'カイト', '君の話なら', '俺がゆっくり聞くよ')),
    '05-characters': page('#68458f', '#dccbff', '一部は広告や加入で解放', '今日は誰と話そう？', '全82人から選べる',
        main_phone('characters') + guide('riku_joy', 'リク', '気になる人を長押しして', 'いろんな表情を見てね')),
    '06-morning': page('#236e69', '#ade5d6', APP, '寝てしまった夜も', '朝に昨日の日記を',
        main_phone('morning') + guide('crow_normal', 'クロウ', '昨日の出来事を', '朝にゆっくり聞こう')),
    '07-calendar': page('#8c4932', '#ffcaa1', APP, '重ねた毎日を', 'いつでも振り返る',
        main_phone('calendar') + guide('shion_content', 'シオン', '日付をひとつ選んでね', 'あの日をたどりましょう')),
    '08-analysis': page('#286175', '#bbe2e5', 'プレミアム限定', '点数で見えてくる', '心のうつりかわり',
        main_phone('analysis-2') + guide('yui_content', 'ユイ先生', 'ひと月の心の動きを', '一緒に見てみましょう')),
    '09-colours': page('#a63765', '#ffcedf', '一部プレミアム限定', '好きな色で', '自分だけの日記に',
        '<div class="rays"></div>' + sparkle(DAY + NIGHT, '#ffffff')
        + phone('theme-navy', 690, 660, 600, 7) + phone('theme-mint', 30, 660, 600, -7)
        + phone('theme-pink', 300, 800, 720)
        + '<div class="seal">全<b>30</b>色</div>'
        + guide('lilith_joy', 'リリス', 'どの色にする？', '私ならピンクにするわ')),
    '10-backup': page('#496734', '#d2e8aa', APP, '新しいスマホにも', '思い出をそのまま',
        main_phone('backup') + guide('sakura_joy', 'さくら', '機種変更の前に', '残しておくと安心だねぇ')),
}


def render():
    with tempfile.TemporaryDirectory() as tmp:
        jobs = []
        for name, html in PAGES.items():
            source = Path(tmp, name + '.html')
            source.write_text(html)
            jobs.append(subprocess.Popen(
                [CHROME, '--headless=new', '--disable-gpu', '--hide-scrollbars', '--no-first-run',
                 '--allow-file-access-from-files', f'--user-data-dir={tmp}/{name}',
                 '--virtual-time-budget=5000', '--force-device-scale-factor=1',
                 f'--window-size={W},{H}', f'--screenshot={tmp}/{name}.png', source.as_uri()],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
        for job in jobs:
            job.wait(timeout=60)
        for name in PAGES:
            image = Image.open(Path(tmp, name + '.png')).convert('RGB')
            assert image.size == (W, H), image.size
            image.save(HERE / 'screenshots' / (name + '.png'), optimize=True)


def sheet():
    w, h = 440, 956
    out = Image.new('RGB', (5 * (w + 20) + 20, 2 * (h + 20) + 20), '#f4eee6')
    for i, name in enumerate(PAGES):
        image = Image.open(HERE / 'screenshots' / (name + '.png')).resize((w, h), Image.LANCZOS)
        out.paste(image, (20 + i % 5 * (w + 20), 20 + i // 5 * (h + 20)))
    out.save(HERE / 'all.png', optimize=True)


if __name__ == '__main__':
    render()
    sheet()
