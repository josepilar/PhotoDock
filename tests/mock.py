import json
import subprocess
import threading
from email.parser import BytesParser
from email.policy import default
from http.server import BaseHTTPRequestHandler, HTTPServer

ids = ["12345678-1234-4234-b123-123456789abc","12345678-1234-4234-b123-123456789abd"]
results = ["created","duplicate","bad","forbidden","redirect"]
class Handler(BaseHTTPRequestHandler):
    def log_message(self,*args): pass
    def send(self, response, code=200):
        self.send_response(code)
        data=json.dumps(response).encode()
        self.send_header("Content-Length",str(len(data)))
        if code==307: self.send_header("Location","/must-not-follow")
        self.end_headers()
        self.wfile.write(data)
    def do_GET(self):
        assert self.headers['x-api-key']=='test'
        assert self.path in [f"/api/assets/{ids[0]}/thumbnail?size={s}" for s in ('preview','thumbnail')]
        self.send("photo")
    def do_POST(self):
        assert self.headers['x-api-key']=='test'
        data=self.rfile.read(int(self.headers['Content-Length']))
        if self.path=='/api/search/metadata':
            body=json.loads(data)
            assert body["type"]=="IMAGE" and body["withExif"] is True
            first=body.get("page")==1
            assert first or body["cursor"]=="next"
            return self.send({"assets":{"items":[{"id":ids[0 if first else 1],"updatedAt":"2012-09-19T12:00:00Z","thumbhash":"example",
                "isEdited":False,"exifInfo":{"model":"iPhone 4","fileSizeInByte":12345,"iso":100}}],"nextCursor":"next" if first else None}})
        assert self.path=="/api/assets"
        content=b"Content-Type: "+self.headers["Content-Type"].encode()+b"\r\n\r\n"+data
        msg=BytesParser(policy=default).parsebytes(content)
        parts={x.get_param('name',header='content-disposition'):x for x in msg.iter_parts()}
        assert set(parts)=={'fileCreatedAt','fileModifiedAt','assetData'}
        assert all(parts[k].get_content()=='2021-01-01T00:00:00.000Z' for k in ['fileCreatedAt','fileModifiedAt'])
        photo=parts["assetData"]
        assert photo.get_filename()=="IMG_0001.JPG"
        assert photo.get_content_type()=="image/jpeg"
        assert photo.get_payload(decode=True)==bytes(i%251 for i in range(180000))
        result=results.pop(0)
        self.send({"status":result,"id":ids[0]}, {"created":201,"forbidden":403,"redirect":307}.get(result,200))

with HTTPServer(("127.0.0.1",39872),Handler) as server:
    threading.Thread(target=server.serve_forever,daemon=True).start()
    subprocess.run([".build/APIProbe"],check=True)
    assert not results
    server.shutdown()
