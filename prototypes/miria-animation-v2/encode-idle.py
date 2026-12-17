from pathlib import Path
from PIL import Image
import json,hashlib,sys
root=Path(__file__).resolve().parent;folder=root/'qa/capture-frames'
files=sorted(folder.glob('frame-*.png'));assert len(files)==96
frames=[Image.open(f).convert('RGBA') for f in files]
assert all(f.size==(540,720) for f in frames)
for i,f in enumerate(frames):
    assert f.getpixel((0,0))[3]==0 and f.getpixel((539,0))[3]==0
# Capture times are uniform 12fps, t0..7.9167s, with an 8-second periodic pose.
path=root/'miria-idle-v2.webp'
frames[0].save(path,save_all=True,append_images=frames[1:],duration=[83,83,84]*32,loop=0,lossless=False,quality=86,alpha_quality=95,method=4,minimize_size=True,background=(0,0,0,0))
im=Image.open(path);alpha=[]
for i in range(im.n_frames):
    im.seek(i);a=im.convert('RGBA').getchannel('A');h=a.histogram();assert h[0]>0 and a.getextrema()[0]==0
    alpha.append({'frame':i,'transparentPixels':h[0],'partialAlphaPixels':sum(h[1:255])})
assert im.n_frames==96
report={'workKey':'miria-idle-parts-v2-20261217','format':'animated WebP RGBA, color quality 86, alpha quality 95','size':[540,720],'frames':96,'durationMs':8000,'fps':12,'alphaByFrame':alpha,'source':'Actual WebGL preview renderer, browser canvas PNG capture; no background color/keying','bytes':path.stat().st_size,'sha256':hashlib.sha256(path.read_bytes()).hexdigest(),'rendererSha256':hashlib.sha256((root/'engine.js').read_bytes()).hexdigest()}
(root/'qa/alpha-validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({k:v for k,v in report.items() if k!='alphaByFrame'},ensure_ascii=False),flush=True)
