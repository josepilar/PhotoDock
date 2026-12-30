"""Build the small, flat APT repository understood by the iOS 6 Cydia client."""
import bz2, gzip, hashlib, io, plistlib, tarfile, time
from pathlib import Path

project = Path(__file__).resolve().parents[1]
app = project/'.build/Payload/PhotoFerry.app'
repo = project/'dist/cydia'
repo.mkdir(exist_ok=True, parents=True)
info = plistlib.loads((app/'Info.plist').read_bytes())
version = info["CFBundleShortVersionString"] + "-" + info["CFBundleVersion"]
package = info["CFBundleIdentifier"]
name = f"{package}_{version}_iphoneos-arm.deb"
control = f"""Package: {package}
Name: PhotoDock
Version: {version}
Architecture: iphoneos-arm
Maintainer: PhotoDock <local@localhost>
Author: PhotoDock
Section: Multimedia
Depends: firmware (>= 6.0), firmware (<< 11.0)
Description: Back up Camera Roll photos to Immich
 Browse your Immich photos and automatically upload originals over home Wi-Fi.
"""
now = int(time.time())
def archive(files):
    buf=io.BytesIO()
    with tarfile.open(mode='w',fileobj=buf,format=tarfile.GNU_FORMAT) as tar:
        for path,content in files.items():
            entry=tarfile.TarInfo('./'+path)
            entry.mtime=now
            entry.uname=entry.gname='root'
            entry.mode=0o755 if content is None or path.endswith('/PhotoFerry') else 0o644
            if content is None:
                entry.type=tarfile.DIRTYPE
                tar.addfile(entry)
            else:
                entry.size=len(content)
                tar.addfile(entry,io.BytesIO(content))
    return gzip.compress(buf.getvalue(),mtime=0)

def member(filename,data):
    header=f"{filename:<16}{now:<12}{0:<6}{0:<6}{'100644':<8}{len(data):<10}`\n".encode()
    assert len(header)==60
    return header+data+(b'\n' if len(data)%2 else b'')
files = {"Applications/PhotoFerry.app":None}
for path in sorted(app.iterdir()):
    if path.name.startswith('.'): continue
    assert path.is_file() and not path.is_symlink()
    files['Applications/PhotoFerry.app/'+path.name]=path.read_bytes()
deb=(b'!<arch>\n'+member('debian-binary',b'2.0\n')+member('control.tar.gz',archive({'control':control.encode()}))
     +member('data.tar.gz',archive(files)))
(repo/name).write_bytes(deb)
packages=(control+f"Filename: ./{name}\nSize: {len(deb)}\nMD5sum: {hashlib.md5(deb).hexdigest()}\n"
          f"SHA1: {hashlib.sha1(deb).hexdigest()}\nSHA256: {hashlib.sha256(deb).hexdigest()}\n\n").encode()
indexes={'Packages':packages,'Packages.gz':gzip.compress(packages,mtime=0),'Packages.bz2':bz2.compress(packages)}
for filename,data in indexes.items(): (repo/filename).write_bytes(data)
release="""Origin: PhotoDock
Label: PhotoDock
Suite: stable
Version: 1.0
Codename: photoferry
Architectures: iphoneos-arm
Components: main
Description: Local PhotoDock installer
"""
for label,digest in [('MD5Sum',hashlib.md5),('SHA1',hashlib.sha1),('SHA256',hashlib.sha256)]:
    release+=label+':\n'
    for filename,data in indexes.items():
        release+=f" {digest(data).hexdigest()} {len(data)} {filename}\n"
(repo/'Release').write_text(release)
(repo/'CydiaIcon.png').write_bytes((app/'DockIcon.png').read_bytes())
print(repo/name)
