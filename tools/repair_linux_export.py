#!/usr/bin/env python3
"""Repair a Windows EXE whose engine part was cut off during export (embed_pck=true).

Seen in v0.0.26: the Linux VM ran out of disk space while Godot copied the export
template, the copy was cut at ~39 MB without an error, and Godot appended the PCK
after the cut. Windows answers "This app can't run on your PC". Prevention: export
to a disk with free space (>= 400 MB) and check the result:
  python3 -c "import pefile;print(pefile.PE('CHUBZ.exe').sections[-1].PointerToRawData)"
must print 104489984 for Godot 4.8 (the same as v0.0.25).

The PCK itself is fine and position-independent (format 4, PACK_REL_FILEBASE), so
this takes the engine part (with the CHUBZ icon and version resources) from a
previous good build of the same Godot version, appends the new PCK and fixes the
section size.

  python3 tools/repair_linux_export.py <good_previous.exe> <broken_new.exe> <out.exe>
"""Repair a Windows EXE exported by Godot 4.8 on Linux (embed_pck=true).

Godot 4.8 for Linux writes the embedded PCK into the "pck" PE section at a wrong
offset: the engine part of the EXE is cut at ~39 MB and Windows answers
"This app can't run on your PC". The PCK itself is fine and position-independent
(format 4, PACK_REL_FILEBASE), so this takes the engine part (with the CHUBZ icon
and version resources) from a previous good build of the same Godot version,
appends the new PCK and fixes the section size.

  python3 tools/repair_linux_export.py <good_previous.exe> <broken_new.exe> <out.exe>
"""Repair a Windows EXE whose engine part was cut off during export (embed_pck=true).

Seen in v0.0.26: the Linux VM ran out of disk space while Godot copied the export
template, the copy was cut at ~39 MB without an error, and Godot appended the PCK
after the cut. Windows answers "This app can't run on your PC". Prevention: export
to a disk with free space (>= 400 MB) and check the result:
  python3 -c "import pefile;print(pefile.PE('CHUBZ.exe').sections[-1].PointerToRawData)"
must print 104489984 for Godot 4.8 (the same as v0.0.25).

The PCK itself is fine and position-independent (format 4, PACK_REL_FILEBASE), so
this takes the engine part (with the CHUBZ icon and version resources) from a
previous good build of the same Godot version, appends the new PCK and fixes the
section size.

  python3 tools/repair_linux_export.py <good_previous.exe> <broken_new.exe> <out.exe>
"""
import struct, sys


def pck_section(d):
    pe = struct.unpack('<I', d[0x3c:0x40])[0]
    count = struct.unpack('<H', d[pe+6:pe+8])[0]
    optional = struct.unpack('<H', d[pe+20:pe+22])[0]
    table = pe+24+optional
    for i in range(count):
        o = table+40*i
        if d[o:o+8].rstrip(b'\0') == b'pck':
            return o, struct.unpack('<IIII', d[o+8:o+24])
    raise SystemExit('no pck section')


good = open(sys.argv[1], 'rb').read()
bad = open(sys.argv[2], 'rb').read()
og, (_, va_g, _, raw_g) = pck_section(good)
ob, (_, va_b, size_b, raw_b) = pck_section(bad)
if va_g != va_b or good[1024:65536] != bad[1024:65536]:
    raise SystemExit('different Godot templates: export the reference build with the same Godot version')
payload = bad[raw_b:raw_b+size_b]
assert payload[:4] == b'GDPC' and payload[-4:] == b'GDPC', 'no embedded PCK'
assert struct.unpack('<Q', payload[-12:-4])[0] == len(payload)-12, 'PCK trailer size mismatch'
head = bytearray(good[:raw_g])
head[og+16:og+20] = struct.pack('<I', len(payload))   # SizeOfRawData of "pck"
open(sys.argv[3], 'wb').write(bytes(head)+payload)
print('repaired', sys.argv[3], 'pck', len(payload), 'bytes at', raw_g)
