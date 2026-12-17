import struct, sys, os
src, want, out = sys.argv[1], sys.argv[2], sys.argv[3]
d = open(src, 'rb').read()
assert d[:8] == b'RGSSAD\x00\x01', d[:8]
pos, key = 8, 0xDEADCAFE
def nk(k): return (k * 7 + 3) & 0xFFFFFFFF
names = []
while pos < len(d):
    (n,) = struct.unpack_from('<I', d, pos); pos += 4
    n ^= key; key = nk(key)
    name = bytearray()
    for i in range(n):
        name.append(d[pos + i] ^ (key & 0xFF)); key = nk(key)
    pos += n
    (size,) = struct.unpack_from('<I', d, pos); pos += 4
    size ^= key; key = nk(key)
    nm = name.decode('latin-1').replace('\\', '/')
    names.append(nm)
    if nm.lower() == want.lower():
        k = key; buf = bytearray(d[pos:pos + size])
        for i in range(0, size, 4):
            for j in range(4):
                if i + j < size: buf[i + j] ^= (k >> (8 * j)) & 0xFF
            k = nk(k)
        open(out, 'wb').write(buf); print('extracted', nm, size)
    pos += size
print(len(names), 'entries; Data/ files:', [n for n in names if n.lower().startswith('data/')][:12])
