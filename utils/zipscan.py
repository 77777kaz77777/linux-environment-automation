#!/usr/bin/python3 -I
# Description: Checks each entry in a zip, even a truncated one, for completeness and CRC errors.
"""Walk a zip's local file headers (no central directory needed) and report each
entry: name, sizes, and whether its data is complete and passes CRC."""
import struct, sys, zlib, os

def scan(path):
    size = os.path.getsize(path)
    with open(path, "rb") as f:
        pos = 0
        while True:
            f.seek(pos)
            hdr = f.read(30)
            if len(hdr) < 30 or hdr[:4] != b"PK\x03\x04":
                tail = "end of file" if len(hdr) < 30 else f"no header at {pos} (sig {hdr[:4]!r})"
                print(f"   -- stop: {tail}; file size {size}")
                return
            (_, ver, flag, meth, _, _, crc, csz, usz, nlen, xlen) = struct.unpack("<IHHHHHIIIHH", hdr)
            name = f.read(nlen).decode("utf-8", "replace")
            extra = f.read(xlen)
            # zip64 sizes
            i = 0
            while i + 4 <= len(extra):
                hid, hl = struct.unpack("<HH", extra[i:i+4])
                if hid == 1:
                    vals = extra[i+4:i+4+hl]
                    if usz == 0xFFFFFFFF and len(vals) >= 8:
                        usz = struct.unpack("<Q", vals[:8])[0]; vals = vals[8:]
                    if csz == 0xFFFFFFFF and len(vals) >= 8:
                        csz = struct.unpack("<Q", vals[:8])[0]
                i += 4 + hl
            data_start = pos + 30 + nlen + xlen
            if flag & 8:
                print(f"   ?? {name}: uses data descriptor, sizes unknown; stopping")
                return
            avail = size - data_start
            if avail < csz:
                print(f"   TRUNCATED {name}: {usz:>12} bytes, only {max(avail,0)}/{csz} compressed bytes present")
                return
            # CRC check
            f.seek(data_start)
            c, left = 0, csz
            d = zlib.decompressobj(-15) if meth == 8 else None
            ok = True
            try:
                while left:
                    buf = f.read(min(left, 16 << 20)); left -= len(buf)
                    c = zlib.crc32(d.decompress(buf) if d else buf, c)
                if d:
                    c = zlib.crc32(d.flush(), c)
            except zlib.error:
                ok = False
            ok = ok and (c & 0xFFFFFFFF) == crc
            print(f"   {'OK ' if ok else 'BAD'} {usz:>12}  {name}")
            pos = data_start + csz

args = sys.argv[1:]
if not args or args[0] in ("-h", "--help"):
    print("Usage: zipscan.py FILE.zip [FILE.zip ...]")
    print("Checks each entry in a zip, even a truncated one, for completeness and CRC errors.")
    sys.exit(0 if args else 2)

for p in args:
    print(f"== {p}")
    scan(p)
