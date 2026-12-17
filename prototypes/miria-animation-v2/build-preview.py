from pathlib import Path
import base64,json,sys
root=Path(__file__).resolve().parent
html=(root/'preview.template.html').read_text().replace('__ENGINE__',(root/'engine.js').read_text()).replace('__MANIFEST__',json.dumps(json.loads((root/'manifest.json').read_text()),ensure_ascii=False))
html=html.replace('__CAPTURE_ENABLED__','true' if '--recording' in sys.argv else 'false')
for name,token in [('miria-parts-atlas.png','__PARTS__'),('miria-face-atlas.png','__FACES__')]:html=html.replace(token,'data:image/png;base64,'+base64.b64encode((root/name).read_bytes()).decode())
(root/'preview.html').write_text(html)
print('Built self-contained v2 preview')
