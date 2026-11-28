"""按 Telegram 的八个相位预先生成日夜壁纸渐变。"""
import math
import struct
import zlib
from pathlib import Path

# 坐标、尺寸和颜色权重来自 `image.cpp` 中的 `generateGradient`。
WIDTH, HEIGHT = 60, 80
POINTS = ((.80, .10), (.60, .20), (.35, .25), (.25, .60),
          (.20, .90), (.40, .80), (.65, .75), (.75, .40))
DAY_COLORS = ((219, 221, 187), (107, 165, 135), (213, 216, 141), (136, 184, 132))
# `ThemeInfo.setAccentColorOptions` 覆盖夜间主题文件的壁纸配色。
NIGHT_COLORS = ((108, 127, 166), (46, 52, 75), (120, 116, 167), (51, 50, 88))
COLUMNS, ROWS = 6, 4
FRAMES_PER_PHASE = 3
PATTERN_ALPHA = 255 * 34 // 100


def png_chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def positions(phase):
    return [(x, 1 - y) for x, y in (POINTS[(phase + i * 2) % 8] for i in range(4))]


def coordinates(x, y):
    dx, dy = x / WIDTH - .5, y / HEIGHT - .5
    theta = .35 ** 2 * (dx ** 2 + dy ** 2) * .8 * 8
    px = .5 + dx * math.cos(theta) - dy * math.sin(theta)
    py = .5 + dx * math.sin(theta) + dy * math.cos(theta)
    return min(1, max(0, px)), min(1, max(0, py))


def frame(index, pixels, colors):
    step, sample = divmod(index, FRAMES_PER_PHASE)
    fraction = sample / FRAMES_PER_PHASE
    a, b = positions(-step), positions(-step - 1)
    points = [(x + (nx - x) * fraction, y + (ny - y) * fraction)
              for (x, y), (nx, ny) in zip(a, b)]
    out = bytearray()
    for px, py in pixels:
        weights = [max(0, .9 - math.hypot(px - x, py - y)) ** 4 for x, y in points]
        out.extend(int(sum(w * c for w, c in zip(weights, rgb)) / sum(weights))
                   for rgb in zip(*colors))
    return out


def soft_light(value):
    # 按原版整数查找表，用强度 34% 的黑色预混合柔光。
    squared = (value * value + 127) // 255
    return (PATTERN_ALPHA * squared // 255
            + (255 - PATTERN_ALPHA) * value // 255)


def append_tiles(scanlines, tiles):
    # 给每格复制一圈边缘像素，放大取样时不会混入邻格。
    for row in range(ROWS):
        for y in range(-1, HEIGHT + 1):
            scanlines.append(0)
            offset = min(HEIGHT - 1, max(0, y)) * WIDTH * 3
            for tile in tiles[row * COLUMNS:(row + 1) * COLUMNS]:
                line = tile[offset:offset + WIDTH * 3]
                scanlines.extend(line[:3] + line + line[-3:])


def generate(colors, *, soft_pattern=False):
    scanlines = bytearray()
    pixels = [coordinates(x, y) for y in range(HEIGHT) for x in range(WIDTH)]
    tiles = [frame(i, pixels, colors) for i in range(COLUMNS * ROWS)]
    append_tiles(scanlines, tiles)
    if soft_pattern:
        table = bytes(soft_light(i) for i in range(256))
        append_tiles(scanlines, [tile.translate(table) for tile in tiles])
    header = struct.pack(">IIBBBBB", (WIDTH + 2) * COLUMNS, (HEIGHT + 2) * ROWS * (2 if soft_pattern else 1), 8, 2, 0, 0, 0)
    return (bytes.fromhex("89504e470d0a1a0a") + png_chunk(b"IHDR", header)
            + png_chunk(b"IDAT", zlib.compress(scanlines)) + png_chunk(b"IEND", b""))


if __name__ == "__main__":
    assets = Path(__file__).resolve().parents[1] / "assets/telegram"
    (assets / "default_gradient_frames.png").write_bytes(generate(DAY_COLORS, soft_pattern=True))
    (assets / "night_gradient_frames.png").write_bytes(generate(NIGHT_COLORS))
