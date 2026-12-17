from http.server import BaseHTTPRequestHandler,HTTPServer
from pathlib import Path
import json,os,base64,struct,argparse
root=Path(__file__).resolve().parent
class Handler(BaseHTTPRequestHandler):
 def do_GET(self):
  if self.path=='/favicon.ico':self.send_response(204);self.end_headers();return
  if self.path not in ('/','/preview'):self.send_error(404);return
  payload=(root/'preview.html').read_bytes();self.send_response(200);self.send_header('Content-Type','text/html; charset=utf-8');self.send_header('Content-Length',str(len(payload)));self.send_header('Cache-Control','no-store');self.end_headers();self.wfile.write(payload)
 def do_POST(self):
  if not getattr(self.server,'allow_capture',False) or self.path!='/capture' or self.headers.get('Origin')!='http://127.0.0.1:'+str(self.server.server_port):self.send_error(403);return
  length=int(self.headers.get('Content-Length','0'))
  if not 0<length<100_000_000:self.send_error(413);return
  try:
   data=json.loads(self.rfile.read(length));frames=data['frames'];assert len(frames)==96
   decoded=[]
   for i,frame in enumerate(frames):
    assert frame['png'].startswith('data:image/png;base64,');raw=base64.b64decode(frame['png'].split(',',1)[1],validate=True);assert raw[:8]==b'\x89PNG\r\n\x1a\n' and struct.unpack('>II',raw[16:24])==(540,720);decoded.append(raw)
   folder=root/'qa/capture-frames';folder.mkdir(exist_ok=False)
   for i,raw in enumerate(decoded):(folder/f'frame-{i:03}.png').write_bytes(raw)
   (root/'qa/capture-times.json').write_text(json.dumps([f['time'] for f in frames]))
   self.send_response(200);self.end_headers();self.wfile.write(b'ok')
  except Exception:self.send_error(400)
 def log_message(self,*args):pass
parser=argparse.ArgumentParser();parser.add_argument('--port',type=int,default=0);parser.add_argument('--allow-capture',action='store_true');args=parser.parse_args()
server=HTTPServer(('127.0.0.1',args.port),Handler);server.allow_capture=args.allow_capture
print(json.dumps({'url':f'http://127.0.0.1:{server.server_port}/preview','pid':os.getpid(),'scope':('v2 HTML only; capture disabled' if not args.allow_capture else 'v2 HTML with same-origin fixed capture')}),flush=True)
try:server.serve_forever()
except KeyboardInterrupt:pass
finally:server.server_close()
