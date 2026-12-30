"""Check both deliverables, OS compatibility and the exact contents of the APT index."""
import bz2
import gzip
import hashlib
import io
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tarfile
import zipfile

base=Path(__file__).resolve().parents[1]
sdk=Path(os.getenv('IOS_SDK',base/'.build/iPhoneOS6.1.sdk'))
repo=base/'dist/cydia'
debinfo=(repo/'Packages').read_bytes()
assert bz2.decompress((repo/'Packages.bz2').read_bytes())==debinfo
assert gzip.decompress((repo/'Packages.gz').read_bytes())==debinfo
fields=dict(line.split(': ',1) for line in debinfo.decode().splitlines() if line and not line.startswith(' '))
deb=repo/fields['Filename']
assert int(fields['Size'])==deb.stat().st_size
assert fields['SHA256']==hashlib.sha256(deb.read_bytes()).hexdigest()
def read(*args):
    return subprocess.check_output(args)
assert read('ar','-p',deb,'debian-binary')==b'2.0\n'
with tarfile.open(fileobj=io.BytesIO(read('ar','-p',deb,'control.tar.gz'))) as control:
    assert control.getnames()==['./control']
    assert debinfo.startswith(control.extractfile('./control').read())
app=base/'.build/Payload/PhotoFerry.app'
binary=app/'PhotoFerry'
with zipfile.ZipFile(base/'dist/PhotoDock.ipa') as ipa, tarfile.open(fileobj=io.BytesIO(read('ar','-p',deb,'data.tar.gz'))) as archive:
    files=set()
    for member in archive:
        assert member.name.startswith('./Applications/PhotoFerry.app')
        if member.isdir():continue
        assert member.isfile()
        name=member.name.split('/')[-1]
        assert member.name=='./Applications/PhotoFerry.app/'+name
        files.add(name)
        contents=archive.extractfile(member).read()
        assert contents==(app/name).read_bytes()==ipa.read('Payload/PhotoFerry.app/'+name)
        if name=='PhotoFerry':assert member.mode==0o755
    assert files=={'PhotoFerry','Info.plist','PhotoDock-License.txt','WebP-License.txt','WebP-Patents.txt','DockIcon.png','DockIcon@2x.png','DockIcon-Small.png','DockIcon-Small@2x.png','Default.png','Default@2x.png'}
    assert (app/'PhotoDock-License.txt').read_bytes()==(base/'LICENSE').read_bytes()
    info=plistlib.loads((app/'Info.plist').read_bytes())
    assert info['CFBundleDisplayName']=='PhotoDock'
    assert info['CFBundleVersion']=='9' and info['CFBundleShortVersionString']=='1.6.1'
    assert fields['Version']=='1.6.1-9'
    assert set(info['UISupportedInterfaceOrientations'])=={
        'UIInterfaceOrientationPortrait','UIInterfaceOrientationLandscapeLeft','UIInterfaceOrientationLandscapeRight'}
    for icon, side in zip(info['CFBundleIconFiles'], [57,114,29,58]):
        png=(app/icon).read_bytes()
        assert int.from_bytes(png[16:20],'big')==int.from_bytes(png[20:24],'big')==side
    assert info['MinimumOSVersion']=='6.0' and info['CFBundleIdentifier']==fields['Package']
assert read('lipo','-archs',binary).strip()==b'armv7'
headers=read('otool','-l',binary).decode()
for part in ['LC_VERSION_MIN_IPHONEOS','version 6.0','sdk 6.1','__stub_helper','__la_symbol_ptr','LC_CODE_SIGNATURE']:
    assert part in headers, part
assert 'LC_DYLD_CHAINED_FIXUPS' not in headers
paths=[sdk/l.strip().split(' (')[0].lstrip('/') for l in read('otool','-L',binary).decode().splitlines()[1:]]
paths+=list((sdk/'usr/lib/system').glob('*.dylib'))
symbols=set(read('nm','-arch','armv7','-gjU',*paths).decode().splitlines())
imports={line.split()[-1] for line in read('nm','-u',binary).decode().splitlines() if line.split()}
assert not imports-symbols,imports-symbols
print(f'armv7, iOS 6.0, SDK 6.1, {len(imports)} resolved imports, identical IPA and DEB payloads, APT index OK.')
subprocess.run(['swift',base/'tests/CheckIcon.swift',*[app/icon for icon in info['CFBundleIconFiles']]],check=True)
print('Home screen, Spotlight and Settings masks verified at both densities.')
