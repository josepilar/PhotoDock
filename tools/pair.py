"""Send a key once to the Cydia build on a paired iPhone via USB AFC."""
import ctypes as C
import getpass
from devices import supports_usb_setup
from pathlib import Path
import subprocess
import sys
import time

def check(status):
    if status: raise RuntimeError(f"USB operation failed ({status})")

afc=C.CDLL(subprocess.check_output(['brew','--prefix','libimobiledevice'],text=True).strip()+'/lib/libimobiledevice-1.0.dylib')
devices = subprocess.check_output(['idevice_id','-l'],text=True).splitlines()
if len(devices)!=1: sys.exit("Connect exactly one paired iPhone or iPod touch.")
udid=devices[0]
def device_info(key):
    return subprocess.check_output(['ideviceinfo','-u',udid,'-k',key],text=True).strip()
product, version = device_info('ProductType'), device_info('ProductVersion')
if not supports_usb_setup(product,version):
    sys.exit("Expected a supported iPhone or iPod touch running iOS 6 through 10.")
print(f"Connected to {product} on iOS {version}.")
client=C.c_void_p()
dev=C.c_void_p()
check(afc.idevice_new(C.byref(dev),udid.encode()))
check(afc.afc_client_start_service(dev,C.byref(client),b'PhotoFerry'))
path=b'/PhotoFerry-pair'
stage=path+b'.tmp'
def read(name=path):
    handle=C.c_uint64()
    err=afc.afc_file_open(client,name,1,C.byref(handle))
    if err==8:return None
    check(err)
    try:
        buf=C.create_string_buffer(1024)
        size=C.c_uint32()
        check(afc.afc_file_read(client,handle,buf,1024,C.byref(size)))
        return buf.raw[:size.value]
    finally: afc.afc_file_close(client,handle)
def send(msg):
    handle=C.c_uint64()
    check(afc.afc_file_open(client,stage,3,C.byref(handle)))
    try:
        length=C.c_uint32()
        check(afc.afc_file_write(client,handle,msg,len(msg),C.byref(length)))
        if length.value!=len(msg):raise RuntimeError('Short write over USB')
    finally:afc.afc_file_close(client,handle)
    if read() in (b'request',b'ready'):check(afc.afc_remove_path(client,path))
    check(afc.afc_rename_path(client,stage,path))

try:
    if read() not in (None,b'request',b'ready') or read(stage) is not None:
        sys.exit('An existing setup file is present. Check the phone.')
    print('Waiting for PhotoDock to open on the iPhone…',flush=True)
    send(b'request')
    try:
        for _ in range(1200):
            if read()==b'ready': break
            time.sleep(1)
        else:sys.exit('Timed out. Reopen PhotoDock and try again.')
        print('The setup screen is open.',flush=True)
        key=Path(sys.argv[1]).read_bytes().strip() if len(sys.argv)==2 else getpass.getpass('Immich API key: ').encode().strip()
        if not key or len(key)>900 or any(chr(n).isspace() for n in key):sys.exit('Invalid key')
        send(b'key '+key)
        for _ in range(40):
            if read() is None:
                print('The app picked up the key. USB setup file removed.',flush=True)
                break
            time.sleep(0.25)
        else:sys.exit('The app did not take the key. Reopen setup and retry.')
    finally:
        for name in [path,stage]:
            rc=afc.afc_remove_path(client,name)
            if rc not in (0,8):print('Check USB setup cleanup. AFC status',rc)
finally:
    afc.afc_client_free(client)
    afc.idevice_free(dev)
