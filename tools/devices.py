"""Phone and iPod touch models supported by the optional USB helper."""

# ProductType identifiers and the part of each model's OS range that can run
# PhotoDock. The app itself uses capabilities, not a hardware allowlist.
VERSIONS = {
    'iPhone2,1': (6, 6),  # 3GS
    'iPhone3,1': (6, 7), 'iPhone3,2': (6, 7), 'iPhone3,3': (6, 7),  # 4
    'iPhone4,1': (6, 9),  # 4S
    'iPhone5,1': (6, 10), 'iPhone5,2': (6, 10),  # 5
    'iPhone5,3': (7, 10), 'iPhone5,4': (7, 10),  # 5c
    'iPhone6,1': (7, 10), 'iPhone6,2': (7, 10),  # 5s
    'iPhone7,1': (8, 10), 'iPhone7,2': (8, 10),  # 6 and 6 Plus
    'iPhone8,1': (9, 10), 'iPhone8,2': (9, 10), 'iPhone8,4': (9, 10),  # 6s, 6s Plus, SE
    'iPhone9,1': (10, 10), 'iPhone9,2': (10, 10),  # 7 and 7 Plus
    'iPhone9,3': (10, 10), 'iPhone9,4': (10, 10),
    'iPod4,1': (6, 6), 'iPod5,1': (6, 9), 'iPod7,1': (8, 10),
}


def supports_usb_setup(product, version):
    parts = version.split('.')
    if product not in VERSIONS or not 2 <= len(parts) <= 3:
        return False
    if not all(p.isascii() and p.isdecimal() and len(p) <= 2 for p in parts):
        return False
    first, last = VERSIONS[product]
    return first <= int(parts[0]) <= last
