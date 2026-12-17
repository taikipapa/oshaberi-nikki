from pathlib import Path
import base64
root=Path(__file__).resolve().parent
html=(root/'preview.template.html').read_text()
for filename,token in [('miria-base.png','__BASE__'),('miria-face-atlas.png','__ATLAS__')]:
    html=html.replace(token,'data:image/png;base64,'+base64.b64encode((root/filename).read_bytes()).decode())
(root/'preview.html').write_text(html)
print('Built standalone preview.html')
