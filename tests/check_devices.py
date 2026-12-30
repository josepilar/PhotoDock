"""Exercise USB setup selection without touching a USB device or asking for a key."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from devices import VERSIONS, supports_usb_setup

for product, (first, last) in VERSIONS.items():
    assert 6 <= first <= last <= 10
    for version in range(5, 12):
        assert supports_usb_setup(product, f'{version}.0') == (first <= version <= last)
for product, version in [
    ('iPhone2,1', '6.1.6'), ('iPhone3,2', '6.1.3'), ('iPhone3,3', '7.1.2'),
    ('iPhone4,1', '9.3.6'), ('iPhone5,2', '10.3.4'), ('iPhone5,4', '7.0'),
    ('iPhone6,2', '10.3.3'), ('iPhone7,1', '8.4.1'), ('iPhone8,4', '9.3'),
    ('iPhone9,4', '10.3.3'), ('iPod4,1', '6.1.6'), ('iPod5,1', '9.3.5'),
    ('iPod7,1', '10.3.3')
]:
    assert supports_usb_setup(product, version), (product, version)
for product, version in [
    ('iPhone1,1', '6.0'), ('iPhone1,2', '4.2.1'), ('iPhone4,1', '5.1.1'),
    ('iPhone6,2', '6.1.3'), ('iPhone6,1', '11.0'), ('iPhone10,1', '10.3.3'),
    ('iPod3,1', '6.0'), ('iPad2,1', '6.0'), ('', '6.1.3'), ('iPhone3,2', '6.'),
    ('iPhone3,2', '6.x'), ('iPhone3,2', ''), ('iPhone3,2', '6.1.3.0')
]:
    assert not supports_usb_setup(product, version), (product, version)
print(f'USB selection passed across {len(VERSIONS)} product identifiers and unsupported versions.')
