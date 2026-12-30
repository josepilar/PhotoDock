"""Serve only the flat Cydia indexes and package on this Mac's LAN address."""
import argparse, ipaddress, signal, subprocess
from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from urllib.parse import urlsplit

repo=Path(__file__).resolve().parents[1]/'dist/cydia'
parser=argparse.ArgumentParser()
parser.add_argument('--ip')
parser.add_argument('--port',type=int,default=8086)
parser.add_argument('--minutes',type=int,default=30)
args=parser.parse_args()
ip=args.ip or subprocess.check_output(['ipconfig','getifaddr','en0'],text=True).strip()
if not ipaddress.ip_address(ip).is_private: raise SystemExit('Expected a private LAN address')
class Source(BaseHTTPRequestHandler):
    def log_message(self, *args): pass  # Never record headers or device identifiers.
    def do_HEAD(self): self.get(False)
    def do_GET(self): self.get(True)
    def get(self,body):
        name=urlsplit(self.path).path.lstrip('/')
        if name.startswith('./'): name=name[2:]
        if name=='':
            self.send_response(200)
            data=b'PhotoDock - add this URL in Cydia Sources.'
        elif name in ('Packages','Packages.bz2','Packages.gz','Release','CydiaIcon.png') or (name.startswith('local.photoferry.legacy_') and name.endswith('_iphoneos-arm.deb') and '/' not in name):
            path=repo/name
            if not path.is_file() or path.is_symlink(): self.send_error(404); return
            data=path.read_bytes()
            self.send_response(200)
            print(self.command,name,len(data),flush=True)
        else:
            self.send_error(404); return
        self.send_header('Content-Length',str(len(data)))
        self.send_header('Content-Type','application/octet-stream' if name else 'text/plain')
        self.send_header('Cache-Control','no-store')
        self.end_headers()
        if body:self.wfile.write(data)
with ThreadingHTTPServer((ip,args.port),Source) as httpd:
    signal.alarm(args.minutes*60)
    print(f'Add http://{ip}:{args.port}/ in Cydia. Stops in {args.minutes} minutes.',flush=True)
    httpd.serve_forever()
