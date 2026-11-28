"""转换原始 Android 图标和可拉伸底图，以便 Flutter 读取。"""
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "assets/telegram"
ANDROID = "{http://schemas.android.com/apk/res/android}"
SVG = "http://www.w3.org/2000/svg"


def convert_vector(source, output):
    # 只接受没有分组、描边或变换的路径，遇到其他图形时停止转换。
    src = ET.parse(source).getroot()
    attrs = {k.removeprefix(ANDROID): v for k, v in src.attrib.items()}
    svg = ET.Element("svg", xmlns=SVG, width=attrs["width"].removesuffix("dp"),
                     height=attrs["height"].removesuffix("dp"),
                     viewBox=f"0 0 {attrs['viewportWidth']} {attrs['viewportHeight']}")
    for child in src:
        path = {k.removeprefix(ANDROID): v for k, v in child.attrib.items()}
        if child.tag != "path" or set(path) - {"pathData", "fillColor", "fillType", "strokeColor", "strokeWidth"} or (
            path.get("strokeColor", "#00000000") != "#00000000"
        ):
            raise ValueError(f"不支持的矢量节点：{child.tag}")
        ET.SubElement(svg, "path", d=path["pathData"], fill=path["fillColor"],
                      attrib={"fill-rule": {"nonZero": "nonzero", "evenOdd": "evenodd"}[
                          path.get("fillType", "nonZero")]})
    ET.ElementTree(svg).write(output, encoding="utf-8")


def compile_svg(source, output):
    dart = shutil.which("dart")
    if dart is None:
        raise RuntimeError("请先将 Flutter SDK 加入 PATH")
    flutter_dart = Path(dart).parent / "cache/dart-sdk/bin/dart.exe"
    if flutter_dart.is_file():
        dart = str(flutter_dart)
    subprocess.run([dart, "run", "vector_graphics_compiler", "-i", str(source),
                    "-o", str(output)], cwd=ROOT, check=True, shell=False)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        for name in ("outline_search_1_24", "settings_language", "send_plane_24"):
            svg = Path(directory) / f"{name}.svg"
            convert_vector(ASSETS / f"{name}.xml", svg)
            compile_svg(svg, ASSETS / f"{name}.vec")
    compile_svg(ASSETS / "default_pattern.svg", ASSETS / "default_pattern.vec")
    with Image.open(ASSETS / "popup_fixed_alert2.9.png") as source:
        # Flutter 由 `centerSlice` 指定拉伸范围，可去掉标记范围的 1 像素边框。
        source.crop((1, 1, source.width - 1, source.height - 1)).save(
            ASSETS / "popup_fixed_alert2.png")
