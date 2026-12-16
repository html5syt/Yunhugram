#ifndef RUNNER_WIC_IMAGE_H_
#define RUNNER_WIC_IMAGE_H_

#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

struct DecodedImage {
  HBITMAP bitmap = nullptr;
  int width = 0;
  int height = 0;
};

struct AnimatedImageFrame {
  HBITMAP bitmap = nullptr;
  int width = 0;
  int height = 0;
  int delay_ms = 100;
};

/// 使用 Windows Imaging Component 解码任意常见图片（JPG/PNG/WEBP/BMP）为 32 位预乘 BGRA 位图。
DecodedImage LoadWicImage32(const std::wstring& path);

/// 解码多帧动图（如 GIF）并合成完整画布位图及每帧延迟；静态图返回单帧。
std::vector<AnimatedImageFrame> LoadWicImageFrames32(const std::wstring& path);

/// 生成圆形裁切的聊天头像 32 位预乘 BGRA 位图（无图时绘制彩色圆底+首字）。
HBITMAP CreateCircularAvatarBitmap(const std::wstring& path, int size,
                                   uint32_t accent_rgb,
                                   const std::wstring& fallback_initial);

/// 生成可供 Windows 原生系统通知（hBalloonIcon）使用的圆形聊天头像 HICON。
HICON CreateCircularAvatarIcon(const std::wstring& path, int size,
                               uint32_t accent_rgb,
                               const std::wstring& fallback_initial);

/// 生成 Windows 任务栏未读消息红底白字圆角徽章图标（ITaskbarList3::SetOverlayIcon）。
HICON CreateTaskbarBadgeIcon(const std::wstring& text);

#endif  // RUNNER_WIC_IMAGE_H_
