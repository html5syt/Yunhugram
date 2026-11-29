"""把 Telegram 的 EPK3 表情包转换为分页的无损图集。"""
import io
import json
import re
import struct
import sys
import zlib
from functools import cache
from pathlib import Path

from PIL import Image, ImageOps

SIDE = 64
PIXELS = SIDE * SIDE
COLUMNS = 8
PAGE_SIZE = COLUMNS * COLUMNS


def webp(data):
    padding = bytes(len(data) & 1)
    return Image.open(io.BytesIO(struct.pack('<4sI4s4sI', b'RIFF',
                      12 + len(data) + len(padding), b'WEBP', b'VP8L', len(data))
                      + data + padding)).convert('RGBA')


@cache
def coordinates(transform):
    def source(pixel):
        y, x = divmod(pixel, SIDE)
        if transform & 1:
            x = SIDE - 1 - x
        if transform & 2:
            y = SIDE - 1 - y
        return x * SIDE + y if transform & 4 else y * SIDE + x
    return tuple(map(source, range(PIXELS)))


class Pack:
    def __init__(self, data):
        self.data = data
        magic, version, entry, w, h, count, emoji, size, _ = struct.unpack_from('<4sHH6I', data)
        if (magic, version, entry, w, h, size) != (b'EPK3', 3, 20, SIDE, SIDE, len(data)):
            raise ValueError('Unsupported emoji pack')
        self.records = list(struct.iter_unpack('<HHIHHHHBBBB', data[32:32 + count * entry]))
        self.ids = {r[0]: i for i, r in enumerate(self.records[:emoji])}
        self.masks = {r[0]: i for i, r in enumerate(self.records[emoji:], emoji)}

    def payload(self, record):
        _, _, offset, length, _, _, colors, _, _, channels, flags = self.records[record]
        data = self.data[offset:offset + length]
        count = colors * (channels & 127)
        if channels & 128:
            length, = struct.unpack_from('<H', data)
            palette = zlib.decompress(data[2:2 + length], -15)
            rest = data[2 + length:]
        else:
            length = (count * 7 + 7) // 8 if flags & 1 else count
            palette, rest = data[:length], data[length:]
        if flags & 1:
            bits = int.from_bytes(palette, 'little')
            values = [(bits >> (i * 7)) & 127 for i in range(count)]
            palette = bytes((v << 1) | (v >> 6) for v in values)
        return palette, rest

    @cache
    def indices(self, record):
        _, _, _, _, a, b, colors, codec, prediction, _, flags = self.records[record]
        ta = coordinates((flags >> 1) & 7)
        tb = coordinates((flags >> 4) & 7)
        if prediction == 4:
            root = self.indices(a)
            return bytes(root[i] for i in ta)
        cut = 32
        _, data = self.payload(record)
        if prediction in (5, 6):
            cut, data = data[0], data[1:]
        ac = self.records[a][6] if prediction else 0
        split = prediction in (3, 5, 6)
        lut_size = ac + (self.records[b][6] if split else 0)
        if codec == 0:
            raw = zlib.decompress(data, -15)
            lut, result = raw[:lut_size], bytearray(raw[lut_size:])
        elif codec == 1:
            lut, result = data[:lut_size], bytearray(webp(data[lut_size:]).getchannel('B').tobytes())
        else:
            raise ValueError(f'Unexpected indexed codec {codec}')
        if prediction:
            ra = self.indices(a)
            if split:
                rb = self.indices(b)
            for i, value in enumerate(result):
                left = not split or (i // SIDE if prediction == 6 else i % SIDE) < cut
                base = lut[ra[ta[i]]] if left else lut[ac + rb[tb[i]]]
                result[i] = value ^ base if prediction == 1 else (value + base) & 255
        assert len(result) == PIXELS and max(result) < colors
        return bytes(result)

    def image(self, record):
        _, _, offset, length, _, _, colors, codec, _, channels, _ = self.records[record]
        if codec == 2:
            return webp(self.data[offset:offset + length])
        if codec == 3:
            return Image.open(io.BytesIO(self.data[offset:offset + length])).convert('RGBA')
        channels &= 127
        flat, _ = self.payload(record)
        if channels < 2:
            palette = [bytes((v, v, v, 255)) for v in (flat if channels else range(colors))]
        else:
            palette = [flat[i:i + channels] + (b'\xff' if channels == 3 else b'')
                       for i in range(0, len(flat), channels)]
        return Image.frombytes('RGBA', (SIDE, SIDE), b''.join(palette[i] for i in self.indices(record)))

    def emoji(self, record):
        image = self.image(record)
        mask = self.records[record][1]
        if mask != 65535:
            value = self.image(self.masks[mask]).getchannel('B').tobytes()
            alpha = image.getchannel('A').tobytes()
            image.putalpha(Image.frombytes('L', (SIDE, SIDE),
                bytes((a * b + 127) // 255 for a, b in zip(alpha, value))))
        return image


def groups(java, name):
    source = java.split(f'String[][] {name} = {{', 1)[1].split('\n    };', 1)[0]
    return [re.findall(r'"([^"]*)"', value) if value != 'null' else None
            for value in re.findall(r'new String\[\]\s*\{[^}]*\}|null', source)]


def main(source, target):
    pack = Pack((source / 'emoji.pack').read_bytes())
    java = (source / 'EmojiData.java').read_text(encoding='utf-8')
    data, colored = groups(java, 'data'), groups(java, 'dataColored')
    strip = lambda text: text.replace('\ufe0f', '')
    lookup = {strip(text): pack.ids[g * 4096 + i] for g, row in enumerate(data)
              for i, text in enumerate(row) if g * 4096 + i in pack.ids}
    emoji_style = {chr(int(n, 16)) for n in re.findall(r'0x([0-9a-fA-F]+)',
                   java.split('char[] emojiToFE0F = {', 1)[1].split('};', 1)[0])}
    def presentation(text):
        return ''.join(char + ('\ufe0f' if char in emoji_style and text[i + 1:i + 2] != '\ufe0f' else '')
                       for i, char in enumerate(text))
    # 原版用对应图像的镜像显示朝右的表情。
    keys = list(dict.fromkeys(strip(e) for g, row in enumerate(colored) for e in (row or data[g])))
    keys.extend(k for k in lookup if k not in keys)
    for key in tuple(keys):
        if key.endswith('\u200d\u27a1'):
            base = key[:-2]
            for tone in range(0x1f3fb, 0x1f400):
                toned = base[0] + chr(tone) + base[1:]
                if toned in lookup:
                    keys.append(toned + '\u200d\u27a1')
    ids = {name: i for i, name in enumerate(keys)}
    target.mkdir(parents=True, exist_ok=True)
    for start in range(0, len(keys), PAGE_SIZE):
        atlas = Image.new('RGBA', (SIDE * COLUMNS, SIDE * COLUMNS))
        for i, key in enumerate(keys[start:start + PAGE_SIZE]):
            image = pack.emoji(lookup[key if key in lookup else key[:-2]])
            if key not in lookup:
                image = ImageOps.mirror(image)
            atlas.paste(image, (i % COLUMNS * SIDE, i // COLUMNS * SIDE))
        atlas.save(target / f'{start // PAGE_SIZE}.webp', lossless=True, method=4)
    recent_java = (source / 'Emoji.java').read_text(encoding='utf-8').split('DEFAULT_RECENT =', 1)[1].split('};', 1)[0]
    recent = [json.loads('"' + value + '"') for value in re.findall(r'"([^"]*)"', recent_java)]
    metadata = {
        'recent': [ids[strip(key)] for key in recent],
        'symbols': [presentation(key) for key in keys],
        'groups': [[ids[strip(e)] for e in (row or data[g])] for g, row in enumerate(colored)],
        'tones': {i: [ids[variant] for tone in range(0x1f3fb, 0x1f400)
                      if (variant := key[0] + chr(tone) + key[1:]) in ids]
                  for key, i in ids.items()
                  if key[0] + '\U0001f3fb' + key[1:] in ids},
    }
    (target / 'index.json').write_text(json.dumps(metadata, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')


if __name__ == '__main__':
    main(Path(sys.argv[1]), Path(sys.argv[2]))
