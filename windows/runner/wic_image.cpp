#include "wic_image.h"

#include <wincodec.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <cstring>

using Microsoft::WRL::ComPtr;

namespace {
COLORREF RgbToColorRef(uint32_t rgb) {
  return RGB((rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF);
}

HBITMAP CreateEmptyDib32(int width, int height, void** out_bits) {
  BITMAPINFO bi{};
  bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bi.bmiHeader.biWidth = width;
  bi.bmiHeader.biHeight = -height;  // top-down
  bi.bmiHeader.biPlanes = 1;
  bi.bmiHeader.biBitCount = 32;
  bi.bmiHeader.biCompression = BI_RGB;
  return CreateDIBSection(nullptr, &bi, DIB_RGB_COLORS, out_bits, nullptr, 0);
}

HICON BitmapToIcon(HBITMAP color_bmp, int width, int height) {
  if (!color_bmp) return nullptr;
  HBITMAP mask_bmp = CreateBitmap(width, height, 1, 1, nullptr);
  if (!mask_bmp) return nullptr;
  ICONINFO ii{};
  ii.fIcon = TRUE;
  ii.hbmMask = mask_bmp;
  ii.hbmColor = color_bmp;
  HICON icon = CreateIconIndirect(&ii);
  DeleteObject(mask_bmp);
  return icon;
}
}  // namespace

DecodedImage LoadWicImage32(const std::wstring& path) {
  DecodedImage out;
  if (path.empty()) return out;

  ComPtr<IWICImagingFactory> factory;
  if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                              CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&factory)))) {
    return out;
  }

  ComPtr<IWICBitmapDecoder> decoder;
  if (FAILED(factory->CreateDecoderFromFilename(
          path.c_str(), nullptr, GENERIC_READ, WICDecodeMetadataCacheOnLoad,
          &decoder))) {
    return out;
  }

  ComPtr<IWICBitmapFrameDecode> frame;
  if (FAILED(decoder->GetFrame(0, &frame))) return out;

  UINT w = 0, h = 0;
  if (FAILED(frame->GetSize(&w, &h)) || w == 0 || h == 0) return out;

  ComPtr<IWICFormatConverter> converter;
  if (FAILED(factory->CreateFormatConverter(&converter))) return out;
  if (FAILED(converter->Initialize(
          frame.Get(), GUID_WICPixelFormat32bppPBGRA, WICBitmapDitherTypeNone,
          nullptr, 0.0, WICBitmapPaletteTypeCustom))) {
    return out;
  }

  void* bits = nullptr;
  HBITMAP bmp =
      CreateEmptyDib32(static_cast<int>(w), static_cast<int>(h), &bits);
  if (!bmp || !bits) {
    if (bmp) DeleteObject(bmp);
    return out;
  }

  const UINT stride = w * 4;
  if (FAILED(converter->CopyPixels(nullptr, stride, stride * h,
                                   static_cast<BYTE*>(bits)))) {
    DeleteObject(bmp);
    return out;
  }

  out.bitmap = bmp;
  out.width = static_cast<int>(w);
  out.height = static_cast<int>(h);
  return out;
}

HBITMAP CreateCircularAvatarBitmap(const std::wstring& path, int size,
                                   uint32_t accent_rgb,
                                   const std::wstring& fallback_initial) {
  if (size <= 0) return nullptr;
  void* bits = nullptr;
  HBITMAP dst = CreateEmptyDib32(size, size, &bits);
  if (!dst || !bits) {
    if (dst) DeleteObject(dst);
    return nullptr;
  }
  std::memset(bits, 0, static_cast<size_t>(size) * size * 4);

  DecodedImage loaded = LoadWicImage32(path);
  HDC dst_dc = CreateCompatibleDC(nullptr);
  HGDIOBJ old_dst = SelectObject(dst_dc, dst);

  if (loaded.bitmap && loaded.width > 0 && loaded.height > 0) {
    HDC src_dc = CreateCompatibleDC(nullptr);
    HGDIOBJ old_src = SelectObject(src_dc, loaded.bitmap);
    const int min_side = std::min(loaded.width, loaded.height);
    const int sx = (loaded.width - min_side) / 2;
    const int sy = (loaded.height - min_side) / 2;
    SetStretchBltMode(dst_dc, HALFTONE);
    SetBrushOrgEx(dst_dc, 0, 0, nullptr);
    StretchBlt(dst_dc, 0, 0, size, size, src_dc, sx, sy, min_side, min_side,
               SRCCOPY);
    SelectObject(src_dc, old_src);
    DeleteDC(src_dc);
    DeleteObject(loaded.bitmap);
  } else {
    HBRUSH br = CreateSolidBrush(RgbToColorRef(accent_rgb));
    RECT rc{0, 0, size, size};
    FillRect(dst_dc, &rc, br);
    DeleteObject(br);

    SetBkMode(dst_dc, TRANSPARENT);
    SetTextColor(dst_dc, RGB(255, 255, 255));
    HFONT font = CreateFontW(
        -(size * 45) / 100, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE,
        DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
        CLEARTYPE_QUALITY, DEFAULT_PITCH, L"Microsoft YaHei UI");
    HGDIOBJ old_font = SelectObject(dst_dc, font);
    const std::wstring text =
        fallback_initial.empty() ? L"Y" : fallback_initial;
    DrawTextW(dst_dc, text.c_str(), static_cast<int>(text.size()), &rc,
              DT_CENTER | DT_VCENTER | DT_SINGLELINE);
    SelectObject(dst_dc, old_font);
    DeleteObject(font);
  }

  GdiFlush();
  SelectObject(dst_dc, old_dst);
  DeleteDC(dst_dc);

  // 抗锯齿圆形遮罩并转为预乘 Alpha BGRA
  auto* px = static_cast<uint8_t*>(bits);
  const double cx = (size - 1) * 0.5;
  const double cy = (size - 1) * 0.5;
  const double r = size * 0.5 - 0.5;
  for (int y = 0; y < size; ++y) {
    for (int x = 0; x < size; ++x) {
      const double dx = x - cx;
      const double dy = y - cy;
      const double dist = std::sqrt(dx * dx + dy * dy);
      double cov = 1.0;
      if (dist > r + 0.5) {
        cov = 0.0;
      } else if (dist > r - 0.5) {
        cov = (r + 0.5) - dist;
      }
      uint8_t* p = px + (y * size + x) * 4;
      const uint8_t a = static_cast<uint8_t>(std::round(cov * 255.0));
      p[0] = static_cast<uint8_t>((p[0] * a) / 255);
      p[1] = static_cast<uint8_t>((p[1] * a) / 255);
      p[2] = static_cast<uint8_t>((p[2] * a) / 255);
      p[3] = a;
    }
  }
  return dst;
}

HICON CreateCircularAvatarIcon(const std::wstring& path, int size,
                               uint32_t accent_rgb,
                               const std::wstring& fallback_initial) {
  HBITMAP bmp =
      CreateCircularAvatarBitmap(path, size, accent_rgb, fallback_initial);
  if (!bmp) return nullptr;
  HICON icon = BitmapToIcon(bmp, size, size);
  DeleteObject(bmp);
  return icon;
}

HICON CreateTaskbarBadgeIcon(const std::wstring& text) {
  if (text.empty()) return nullptr;
  constexpr int kSize = 32;
  void* bits = nullptr;
  HBITMAP bmp = CreateEmptyDib32(kSize, kSize, &bits);
  if (!bmp || !bits) {
    if (bmp) DeleteObject(bmp);
    return nullptr;
  }
  std::memset(bits, 0, kSize * kSize * 4);

  HDC dc = CreateCompatibleDC(nullptr);
  HGDIOBJ old_bmp = SelectObject(dc, bmp);

  // 先在全不透明红底上绘制白字，再用抗锯齿圆角胶囊遮罩设置 Alpha
  HBRUSH red = CreateSolidBrush(RGB(239, 68, 68));
  RECT full{0, 0, kSize, kSize};
  FillRect(dc, &full, red);
  DeleteObject(red);

  const int font_px = text.size() >= 4 ? 11 : (text.size() == 3 ? 13 : 16);
  HFONT font = CreateFontW(
      -font_px, 0, 0, 0, FW_BOLD, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
      OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY,
      DEFAULT_PITCH, L"Microsoft YaHei UI");
  HGDIOBJ old_font = SelectObject(dc, font);
  SetBkMode(dc, TRANSPARENT);
  SetTextColor(dc, RGB(255, 255, 255));
  DrawTextW(dc, text.c_str(), static_cast<int>(text.size()), &full,
            DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
  SelectObject(dc, old_font);
  DeleteObject(font);
  GdiFlush();
  SelectObject(dc, old_bmp);
  DeleteDC(dc);

  // 胶囊圆角遮罩（宽 30、高 24，居中）
  auto* px = static_cast<uint8_t*>(bits);
  const double half_w = text.size() <= 1 ? 12.0 : 15.0;
  const double half_h = 11.5;
  const double radius = 11.5;
  const double cx = (kSize - 1) * 0.5;
  const double cy = (kSize - 1) * 0.5;
  for (int y = 0; y < kSize; ++y) {
    for (int x = 0; x < kSize; ++x) {
      const double qx = std::max(0.0, std::abs(x - cx) - (half_w - radius));
      const double qy = std::max(0.0, std::abs(y - cy) - (half_h - radius));
      const double dist = std::sqrt(qx * qx + qy * qy) - radius;
      const double cov = std::clamp(0.5 - dist, 0.0, 1.0);
      uint8_t* p = px + (y * kSize + x) * 4;
      const uint8_t a = static_cast<uint8_t>(std::round(cov * 255.0));
      p[0] = static_cast<uint8_t>((p[0] * a) / 255);
      p[1] = static_cast<uint8_t>((p[1] * a) / 255);
      p[2] = static_cast<uint8_t>((p[2] * a) / 255);
      p[3] = a;
    }
  }

  HICON icon = BitmapToIcon(bmp, kSize, kSize);
  DeleteObject(bmp);
  return icon;
}
