# Extract a single IMG from a DNF NPK file (based on scan_npk_names.py key/entry logic)
# usage: python extract_npk_entry.py <NPK> <substring> <outdir>
import os
import sys

KEY_HEADER = 'puchikon@neople dungeon and fighter '


def generate_key():
    key = bytearray(256)
    hb = KEY_HEADER.encode('utf-8')
    key[:len(hb)] = hb
    dnf = b'DNF'
    for i in range(len(hb), 255):
        key[i] = dnf[i % 3]
    key[255] = 0
    return bytes(key)


def read_path(buf, key):
    data = bytes(b ^ key[i] for i, b in enumerate(buf))
    end = data.find(b'\x00')
    return data[:end].decode('utf-8', 'replace')


def main():
    npk_path, needle, outdir = sys.argv[1], sys.argv[2], sys.argv[3]
    key = generate_key()
    with open(npk_path, 'rb') as f:
        head = f.read(20)
        count = int.from_bytes(head[16:20], 'little')
        hits = []
        for i in range(count):
            f.seek(20 + i * 264)
            entry = f.read(264)
            if len(entry) < 264:
                break
            name = read_path(entry[8:264], key)
            if needle.lower() in name.lower():
                offset = int.from_bytes(entry[0:4], 'little')
                size = int.from_bytes(entry[4:8], 'little')
                hits.append((name, offset, size))
        print(f'matches: {len(hits)}')
        os.makedirs(outdir, exist_ok=True)
        for name, offset, size in hits:
            f.seek(offset)
            data = f.read(size)
            out = os.path.join(outdir, name.replace('/', '_'))
            with open(out, 'wb') as w:
                w.write(data)
            print(f'  {name} ({size}B) -> {out}')


if __name__ == '__main__':
    main()
