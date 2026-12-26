import 'dart:ui' show Brightness;

import 'package:flutter/painting.dart';

/// 原版联系人行、排序标题与操作按钮在两种主题下使用的颜色。
enum DesktopContactColors {
  day(
    surface: Color(0xffffffff),
    hover: Color(0xfff1f1f1),
    title: Color(0xff000000),
    status: Color(0xff999999),
    hoverStatus: Color(0xff919191),
    section: Color(0xff999999),
    heading: Color(0xff404040),
    icon: Color(0xff999999),
    hoverIcon: Color(0xff8a8a8a),
    press: Color(0xffe5e5e5),
    action: Color(0xff168acd),
  ),
  night(
    surface: Color(0xff17212b),
    hover: Color(0xff1f2c39),
    title: Color(0xfff5f5f5),
    status: Color(0xff677a8b),
    hoverStatus: Color(0xff677a8b),
    section: Color(0xff708499),
    heading: Color(0xffebebeb),
    icon: Color(0xff737e87),
    hoverIcon: Color(0xffdcdcdc),
    press: Color(0xff24303d),
    action: Color(0xff6ab3f3),
  ),
  amoled(
    surface: Color(0xff000000),
    hover: Color(0xff141414),
    title: Color(0xfff5f5f5),
    status: Color(0xff828282),
    hoverStatus: Color(0xff969696),
    section: Color(0xff838384),
    heading: Color(0xffebebeb),
    icon: Color(0xff828282),
    hoverIcon: Color(0xffdcdcdc),
    press: Color(0xff1c1c1e),
    action: Color(0xff64b5ef),
  );

  const DesktopContactColors({
    required this.surface,
    required this.hover,
    required this.title,
    required this.status,
    required this.hoverStatus,
    required this.section,
    required this.heading,
    required this.icon,
    required this.hoverIcon,
    required this.press,
    required this.action,
  });

  final Color surface,
      hover,
      title,
      status,
      hoverStatus,
      section,
      heading,
      icon,
      hoverIcon,
      press,
      action;

  Color row(bool highlighted) => highlighted ? hover : surface;
  Color detail(bool highlighted) => highlighted ? hoverStatus : status;

  static DesktopContactColors resolve(
    Brightness brightness, {
    bool amoled = false,
  }) => brightness == Brightness.dark ? (amoled ? DesktopContactColors.amoled : night) : day;
}
