"""转换 Telegram 矢量图标和 Android 可拉伸底图。"""
import re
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


def convert_dialog_mention():
    # 原图只有一条路径。这里生成 18 像素路径，绘制时可直接着色。
    name = "dialogs_chatlist_mention"
    svg = ET.parse(ASSETS / f"{name}.svg").getroot()
    (path,) = svg.iter(f"{{{SVG}}}path")
    if svg.attrib["viewBox"] != "0 0 72 72":
        raise ValueError("提及图标的原始尺寸已变更")
    commands = {"M": ("moveTo", 2), "L": ("lineTo", 2),
                "C": ("cubicTo", 6), "Z": ("close", 0)}
    lines = ["import 'dart:ui';", "",
             "/// 由 prepare_telegram_assets.py 从 Telegram Desktop 原件生成。",
             "final desktopMentionPath = Path()"]
    for command, args in re.findall(r"([a-zA-Z])([^a-zA-Z]*)", path.attrib["d"]):
        method, count = commands[command]
        coords = [float(v) / 4 for v in args.replace(",", " ").split()]
        if len(coords) != count:
            raise ValueError(f"不支持的路径坐标：{command}{args}")
        args = ", ".join(f"{v:.10f}".rstrip("0").rstrip(".") for v in coords)
        if count == 6 and len(f"  ..{method}({args})") > 80:
            args = "\n    " + args.replace(", ", ",\n    ") + ",\n  "
        lines.append(f"  ..{method}({args})")
    (ROOT / "lib/ui/painting/desktop_mention_path.dart").write_text(
        "\n".join(lines) + ";\n", encoding="utf-8")


def convert_desktop_masks():
    # 桌面原版以灰度值表示图标的不透明度，Flutter 使用透明度通道。
    for name in (
        "dialogs_chat", "dialogs_bot", "info_back", "input_send", "bubble_tail",
        "contacts_alphabet", "contacts_online", "invite", "expand_arrow_small", "info_search",
        "groups_create", "bot_add", "leave", "reload", "title_menu_dots",
        "connecting_left", "connecting_right", "connecting_body",
        "connecting_left_shadow", "connecting_right_shadow", "connecting_body_shadow",
    ):
        for scale in (1, 2, 3):
            suffix = "" if scale == 1 else f"@{scale}x"
            target = ASSETS if scale == 1 else ASSETS / f"{scale}.0x"
            target.mkdir(exist_ok=True)
            with Image.open(ASSETS / "source" / f"{name}{suffix}.png") as source:
                icon = Image.new("RGBA", source.size, "white")
                icon.putalpha(source.getchannel("R"))
                icon.save(target / f"{name}.png")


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
    convert_dialog_mention()
    convert_desktop_masks()
    with tempfile.TemporaryDirectory() as directory:
        for name in ("outline_search_1_24", "settings_invite", "settings_language", "send_plane_24",
                     "outline_header_qr_24", "telegram_logo_2", "settings_chat", "settings_data",
                     "settings_folders", "settings_premium", "settings_stars", "settings_gift",
                     "settings_faq", "settings_policy", "settings_ask", "outline_profile_photo", "outline_profile_edit_24",
                     "outline_profile_settings"):
            svg = Path(directory) / f"{name}.svg"
            convert_vector(ASSETS / f"{name}.xml", svg)
            compile_svg(svg, ASSETS / f"{name}.vec")
    compile_svg(ASSETS / "default_pattern.svg", ASSETS / "default_pattern.vec")
    with Image.open(ASSETS / "popup_fixed_alert2.9.png") as source:
        # Flutter 由 `centerSlice` 指定拉伸范围，可去掉标记范围的 1 像素边框。
        source.crop((1, 1, source.width - 1, source.height - 1)).save(
            ASSETS / "popup_fixed_alert2.png")
