"""从固定 Telegram Desktop 原件生成壁纸纹理，仅在准备素材时使用 Qt。"""
import gzip
import math
import random
from pathlib import Path

from PySide6.QtCore import QByteArray, Qt
from PySide6.QtGui import QImage, QPainter
from PySide6.QtSvg import QSvgRenderer

ASSETS = Path(__file__).resolve().parents[1] / "assets/telegram"
COLORS = [(219, 221, 187), (107, 165, 135), (213, 216, 141), (136, 184, 132)]
POINTS = [(0.80, 0.10), (0.60, 0.20), (0.35, 0.25), (0.25, 0.60),
          (0.20, 0.90), (0.40, 0.80), (0.65, 0.75), (0.75, 0.40)]
RGB = QImage.Format.Format_RGB32


def gradient(step):
    # 桌面每次换半个相位，与 Android 的相位顺序不同。
    rotation = (-45 * step) % 720
    phase, half = (rotation - (45 if rotation % 2 else 0)) // 90, rotation % 2
    points = []
    for i in range(4):
        x, y = POINTS[(phase + 2 * i) % 8]
        if half:
            next_x, next_y = POINTS[(phase + 2 * i + 1) % 8]
            x, y = (x + next_x) / 2, (y + next_y) / 2
        points.append((x, 1 - y))

    frame = QImage(64, 64, RGB)
    for y in range(64):
        for x in range(64):
            dx, dy = x / 64 - 0.5, y / 64 - 0.5
            angle = (0.35 * math.hypot(dx, dy)) ** 2 * 0.8 * 8
            sine, cosine = math.sin(angle), math.cos(angle)
            px = min(1, max(0, 0.5 + dx * cosine - dy * sine))
            py = min(1, max(0, 0.5 + dx * sine + dy * cosine))
            weights = [max(0, 0.9 - math.hypot(px - cx, py - cy)) ** 4
                       for cx, cy in points]
            r, g, b = (int(sum(w * value for w, value in zip(weights, channel))
                           / sum(weights)) for channel in zip(*COLORS))
            frame.setPixel(x, y, 0xff000000 | (r << 16) | (g << 8) | b)
    return frame


def dither(image):
    # 原版仅初次生成时抖动 512 像素渐变；固定随机种子方便重复生成。
    rng = random.Random(0)
    result = QImage(512, 512, RGB)
    for y in range(512):
        for x in range(512):
            shift = rng.getrandbits(8)
            sx = min(511, max(0, x + (shift & 7) - 4))
            sy = min(511, max(0, y + ((shift >> 4) & 7) - 4))
            result.setPixel(x, y, image.pixel(sx, sy))
    return result


def place(atlas, image, left, top):
    # 向外扩一像素，线性采样不会混入旁边的相位。
    side = image.width()
    for y in range(-1, side + 1):
        for x in range(-1, side + 1):
            atlas.setPixel(left + x + 1, top + y + 1,
                           image.pixel(min(side - 1, max(0, x)),
                                       min(side - 1, max(0, y))))


def prepare_gradients():
    atlas = QImage(514 + 264, 514, RGB)
    atlas.fill(Qt.GlobalColor.black)
    initial = gradient(0).scaled(512, 512, Qt.AspectRatioMode.IgnoreAspectRatio,
                                 Qt.TransformationMode.SmoothTransformation)
    place(atlas, dither(initial), 0, 0)
    for step in range(16):
        place(atlas, gradient(step), 514 + (step % 4) * 66, (step // 4) * 66)
    if not atlas.save(str(ASSETS / "desktop_wallpaper_gradients.png")):
        raise RuntimeError("无法保存桌面壁纸渐变")


def prepare_pattern():
    svg = gzip.decompress((ASSETS / "source/desktop_background.tgv").read_bytes())
    renderer = QSvgRenderer(QByteArray(svg))
    size = renderer.defaultSize()
    if (size.width(), size.height()) != (1440, 2960):
        raise ValueError("桌面壁纸图案的原始尺寸已变更")
    image = QImage(size, QImage.Format.Format_ARGB32_Premultiplied)
    image.fill(Qt.GlobalColor.transparent)
    painter = QPainter(image)
    try:
        renderer.render(painter)
    finally:
        painter.end()
    if not image.save(str(ASSETS / "desktop_wallpaper_pattern.png")):
        raise RuntimeError("无法保存桌面壁纸图案")


if __name__ == "__main__":
    prepare_pattern()
    prepare_gradients()
