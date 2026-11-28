"""生成 Telegram 默认壁纸的初始渐变。应用运行时不执行此脚本。"""
import math
import struct
import zlib
from pathlib import Path

# 位图尺寸为 60×80。颜色位置和旋转方式见 `image.cpp` 的 `generateGradient`。
WIDTH, HEIGHT = 60, 80
POINTS = ((.80, .90), (.35, .75), (.20, .10), (.65, .25))
COLORS = ((219, 221, 187), (107, 165, 135), (213, 216, 141), (136, 184, 132))


def png_chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def generate():
    scanlines = bytearray()
    for y in range(HEIGHT):
        scanlines.append(0)
        for x in range(WIDTH):
            dx, dy = x / WIDTH - .5, y / HEIGHT - .5
            theta = .35 ** 2 * (dx ** 2 + dy ** 2) * .8 * 8
            px = .5 + dx * math.cos(theta) - dy * math.sin(theta)
            py = .5 + dx * math.sin(theta) + dy * math.cos(theta)
            px, py = min(1, max(0, px)), min(1, max(0, py))
            weights = [max(0, .9 - math.hypot(px - sx, py - sy)) ** 4 for sx, sy in POINTS]
            scanlines.extend(int(sum(w * c for w, c in zip(weights, rgb)) / sum(weights)) for rgb in zip(*COLORS))
    header = struct.pack(">IIBBBBB", WIDTH, HEIGHT, 8, 2, 0, 0, 0)
    return (bytes.fromhex("89504e470d0a1a0a") + png_chunk(b"IHDR", header)
            + png_chunk(b"IDAT", zlib.compress(scanlines)) + png_chunk(b"IEND", b""))


if __name__ == "__main__":
    (Path(__file__).resolve().parents[1] / "assets/telegram/default_gradient.png").write_bytes(generate())
