#!/usr/bin/env python3
"""The launch window's art out of the player's own copy of a GTA game: its loading screens, splashes and front-end
textures, decoded from the game's RenderWare texture dictionaries (.txd) into PNG.

    gta_txd.py <game> <game folder> <art folder>        (game: gta3, vc or sa)
    gta_txd.py --list <file.txd>                        (what a dictionary holds)
    gta_txd.py --dump <file.txd> <folder>               (every texture in it, as <name>.png)

Written into the art folder: loadsc-<n>.png (the loading screens, as the game shows them: 4:3), splash-<n>.png,
and the front end's textures the window uses. A file that is there already is kept. Nothing from the game is
stored in the project: this runs on the player's Mac, on the player's files.

Decoded: the PC dictionaries of III and Vice City (Direct3D 8 natives: DXT1/DXT3, palettes, 1555/565/4444/8888/888)
and San Andreas (Direct3D 9 natives: DXT1/DXT3/DXT5, A8R8G8B8, X8R8G8B8, palettes). The PNGs are written with
zlib only (no imaging library needed).
"""
import os
import struct
import sys
import zlib

TEXDICT, STRUCT, TEXNATIVE = 0x16, 0x01, 0x15


def chunks(data, off, end):
    while off + 12 <= end:
        kind, size, _ver = struct.unpack_from('<III', data, off)
        yield kind, off + 12, min(end, off + 12 + size)
        off += 12 + size


def rgb565(v):
    return ((v >> 11) & 31) * 255 // 31, ((v >> 5) & 63) * 255 // 63, (v & 31) * 255 // 31


def dxt(data, off, w, h, kind):
    """DXT1/3/5 blocks to RGBA rows."""
    out = bytearray(w * h * 4)
    bs = 8 if kind == 1 else 16
    for by in range(0, h, 4):
        for bx in range(0, w, 4):
            alpha = None
            if kind == 3:
                a64 = int.from_bytes(data[off:off + 8], 'little'); alpha = [((a64 >> (4 * i)) & 15) * 17 for i in range(16)]; off += 8
            elif kind == 5:
                a0, a1 = data[off], data[off + 1]; bits = int.from_bytes(data[off + 2:off + 8], 'little'); off += 8
                pal = [a0, a1] + ([((6 - i) * a0 + (i + 1) * a1) // 7 for i in range(6)] if a0 > a1 else [((4 - i) * a0 + (i + 1) * a1) // 5 for i in range(4)] + [0, 255])
                alpha = [pal[(bits >> (3 * i)) & 7] for i in range(16)]
            c0, c1, idx = struct.unpack_from('<HHI', data, off); off += 8
            p0, p1 = rgb565(c0), rgb565(c1)
            if c0 > c1 or kind != 1:
                cols = [p0 + (255,), p1 + (255,), tuple((2 * a + b) // 3 for a, b in zip(p0, p1)) + (255,), tuple((a + 2 * b) // 3 for a, b in zip(p0, p1)) + (255,)]
            else:
                cols = [p0 + (255,), p1 + (255,), tuple((a + b) // 2 for a, b in zip(p0, p1)) + (255,), (0, 0, 0, 0)]
            for i in range(16):
                x, y = bx + (i & 3), by + (i >> 2)
                if x >= w or y >= h: continue
                c = cols[(idx >> (2 * i)) & 3]; o = (y * w + x) * 4
                out[o:o + 4] = bytes((c[0], c[1], c[2], alpha[i] if alpha else c[3]))
    return bytes(out)


def plain(data, off, w, h, fmt, pal):
    out = bytearray(w * h * 4)
    for i in range(w * h):
        o = i * 4
        if pal is not None:
            idx = data[off + i] if len(pal) == 256 else (data[off + i // 2] >> (4 * (i & 1))) & 15
            out[o:o + 4] = pal[idx]
        elif fmt == 0x500 or fmt == 0x600:                        # 8888 / 888 (stored B, G, R, A)
            b, g, r, a = data[off + 4 * i:off + 4 * i + 4]; out[o:o + 4] = bytes((r, g, b, a if fmt == 0x500 else 255))
        elif fmt in (0x100, 0x200, 0x300, 0xA00):
            v = struct.unpack_from('<H', data, off + 2 * i)[0]
            if fmt == 0x200: r, g, b = rgb565(v); a = 255
            elif fmt == 0x300: a, r, g, b = ((v >> 12) & 15) * 17, ((v >> 8) & 15) * 17, ((v >> 4) & 15) * 17, (v & 15) * 17
            else: a = 255 if (fmt == 0xA00 or v >> 15) else 0; r, g, b = ((v >> 10) & 31) * 255 // 31, ((v >> 5) & 31) * 255 // 31, (v & 31) * 255 // 31
            out[o:o + 4] = bytes((r, g, b, a))
        elif fmt == 0x400:
            l = data[off + i]; out[o:o + 4] = bytes((l, l, l, 255))
    return bytes(out)


def textures(path):
    """(name, width, height, rgba) for each texture's top level in a .txd."""
    data = open(path, 'rb').read()
    for kind, a, b in chunks(data, 0, len(data)):
        if kind != TEXDICT: continue
        for k2, a2, b2 in chunks(data, a, b):
            if k2 != TEXNATIVE: continue
            for k3, s, e in chunks(data, a2, b2):
                if k3 != STRUCT: continue
                plat, = struct.unpack_from('<I', data, s)
                name = data[s + 8:s + 40].split(b'\0')[0].decode('latin-1')
                rf, = struct.unpack_from('<I', data, s + 72)
                fmt = rf & 0xF00
                if plat == 8:
                    _alpha, w, h, _depth, _levels, _rtype, comp = struct.unpack_from('<IHHBBBB', data, s + 76); p = s + 88; kind4 = comp
                elif plat == 9:
                    d3d, w, h, _depth, _levels, _rtype, flags = struct.unpack_from('<IHHBBBB', data, s + 76); p = s + 88
                    four = struct.pack('<I', d3d); kind4 = {b'DXT1': 1, b'DXT3': 3, b'DXT5': 5}.get(four, 0)
                else:
                    continue
                pal = None
                if rf & 0x2000 or rf & 0x4000:                       # PAL8 / PAL4: the palette first
                    n = 256 if rf & 0x2000 else 16
                    raw = data[p:p + 4 * n]; p += 4 * n
                    pal = [bytes((raw[4 * i], raw[4 * i + 1], raw[4 * i + 2], raw[4 * i + 3])) for i in range(n)]
                size, = struct.unpack_from('<I', data, p); p += 4
                try:
                    rgba = dxt(data, p, w, h, kind4) if kind4 in (1, 3, 5) else plain(data, p, w, h, fmt, pal)
                except Exception:
                    continue
                yield name, w, h, rgba
                break


def png(path, w, h, rgba):
    rows = b''.join(b'\0' + rgba[y * w * 4:(y + 1) * w * 4] for y in range(h))
    def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    blob = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(rows, 6)) + chunk(b'IEND', b'')
    tmp = path + '.part'
    with open(tmp, 'wb') as f: f.write(blob)
    os.replace(tmp, path)


def find_ci(folder, *parts):
    for part in parts:
        if not os.path.isdir(folder): return None
        hit = next((n for n in os.listdir(folder) if n.lower() == part.lower()), None)
        if hit is None: return None
        folder = os.path.join(folder, hit)
    return folder


def main(argv):
    if len(argv) == 3 and argv[1] == '--list':
        for name, w, h, _ in textures(argv[2]): print(name, w, h)
        return 0
    if len(argv) == 4 and argv[1] == '--dump':
        os.makedirs(argv[3], exist_ok=True)
        for name, w, h, rgba in textures(argv[2]): png(os.path.join(argv[3], name + '.png'), w, h, rgba)
        return 0
    if len(argv) != 4: print(__doc__); return 2
    game, root, art = argv[1:]
    os.makedirs(art, exist_ok=True)
    txd = find_ci(root, 'models', 'txd') if game == 'sa' else find_ci(root, 'txd')
    made = 0
    for stem, label in (('loadsc', 'loadsc'), ('splash', 'splash')):
        for n in range(0, 16):
            out = os.path.join(art, '%s-%d.png' % (label, n))
            if os.path.exists(out): made += 1; continue
            f = txd and find_ci(txd, '%s%d.txd' % (stem, n))
            if not f: continue
            for name, w, h, rgba in textures(f):
                png(out, w, h, rgba); made += 1; break
    print('%d pictures in %s' % (made, art))
    return 0 if made else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
