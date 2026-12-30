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
assert fields['Architecture']=='iphoneos-arm'
assert fields['Depends']=='firmware (>= 6.0), firmware (<< 11.0)'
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
    icons = {
        'DockIcon.png':57, 'DockIcon@2x.png':114,
        'DockIcon-Small.png':29, 'DockIcon-Small@2x.png':58, 'DockIcon-Small@3x.png':87,
        'DockIcon-40@2x.png':80, 'DockIcon-40@3x.png':120,
        'DockIcon-60@2x.png':120, 'DockIcon-60@3x.png':180
    }
    screens = [('Default',320,480,2,7), ('Default-568h',320,568,2,7),
               ('Default-667h',375,667,2,8), ('Default-736h',414,736,3,8)]
    images = {'Default.png':(320,480), 'DockBar@2x.png':(8,88), 'DockBar@3x.png':(12,132),
              'DockStripes.png':(7,1)}
    for name,w,h,scale,minimum in screens:
        images[f'{name}@{scale}x.png']=(w*scale,h*scale)
    assert files=={'PhotoFerry','Info.plist','PhotoDock-License.txt','WebP-License.txt','WebP-Patents.txt'} | set(icons) | set(images)
    assert {p for p in ipa.namelist() if not p.endswith('/')}=={'Payload/PhotoFerry.app/'+n for n in files}
    assert (app/'PhotoDock-License.txt').read_bytes()==(base/'LICENSE').read_bytes()
    info=plistlib.loads((app/'Info.plist').read_bytes())
    assert info['CFBundleDisplayName']=='PhotoDock'
    assert info==plistlib.loads((base/'App/Info.plist').read_bytes())
    assert fields['Version']==info['CFBundleShortVersionString']+'-'+info['CFBundleVersion']
    assert set(info['UISupportedInterfaceOrientations'])=={
        'UIInterfaceOrientationPortrait','UIInterfaceOrientationLandscapeLeft','UIInterfaceOrientationLandscapeRight'}
    assert set(info['CFBundleIconFiles'])==set(icons)
    assert info['UIDeviceFamily']==[1] and info['UIRequiredDeviceCapabilities']==['armv7']
    assert info['NSPhotoLibraryUsageDescription'] and info['UIViewControllerBasedStatusBarAppearance'] is False
    assert info['UILaunchImages']==[
        dict(UILaunchImageName=name, UILaunchImageSize=f'{{{w}, {h}}}',
             UILaunchImageOrientation='Portrait', UILaunchImageMinimumOSVersion=f'{minimum}.0')
        for name,w,h,_,minimum in screens]
    for name,side in icons.items():
        images[name]=(side,side)
    for name,(width,height) in images.items():
        png=(app/name).read_bytes()
        assert int.from_bytes(png[16:20],'big')==width and int.from_bytes(png[20:24],'big')==height, name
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
print('iOS 6–10 package bounds, five launch images and nine icon masks verified.')
