from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import json,os,argparse
root=Path(__file__).resolve().parent
payload=(root/'preview.html').read_bytes()
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path=='/favicon.ico':
            self.send_response(204);self.end_headers();return
        if self.path not in ('/','/preview'):
            self.send_error(404);return
        self.send_response(200)
        self.send_header('Content-Type','text/html; charset=utf-8')
        self.send_header('Content-Length',str(len(payload)))
        self.send_header('Cache-Control','no-store')
        self.send_header('X-Content-Type-Options','nosniff')
        self.end_headers();self.wfile.write(payload)
    def log_message(self,*args):pass
parser=argparse.ArgumentParser();parser.add_argument('--port',type=int,default=0);args=parser.parse_args()
server=HTTPServer(('127.0.0.1',args.port),Handler)
print(json.dumps({'url':'http://127.0.0.1:'+str(server.server_port)+'/preview','pid':os.getpid(),'scope':'Only in-memory prototype HTML, no directory access, GET only, loopback only','stop':'Ctrl-C after browser QA; self-contained page keeps animating without server'},ensure_ascii=False),flush=True)
try:server.serve_forever()
except KeyboardInterrupt:pass
finally:server.server_close()
