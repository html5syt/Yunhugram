#include "media_overlay.h"

#include <windowsx.h>

#include <algorithm>
#include <cmath>
#include <cstdint>

#include "wic_image.h"

namespace {
constexpr const wchar_t kMediaOverlayClass[] = L"YunhugramMediaOverlay";

inline uint32_t PackPremul(uint8_t r, uint8_t g, uint8_t b, uint8_t a) {
  const uint32_t pr = (static_cast<uint32_t>(r) * a + 127) / 255;
  const uint32_t pg = (static_cast<uint32_t>(g) * a + 127) / 255;
  const uint32_t pb = (static_cast<uint32_t>(b) * a + 127) / 255;
  return (static_cast<uint32_t>(a) << 24) | (pr << 16) | (pg << 8) | pb;
}

inline uint32_t BlendOver(uint32_t dst, uint8_t sr, uint8_t sg, uint8_t sb,
                          uint8_t sa) {
  const uint32_t inv = 255u - sa;
  const uint32_t da = (dst >> 24) & 0xff;
  const uint32_t dr = (dst >> 16) & 0xff;
  const uint32_t dg = (dst >> 8) & 0xff;
  const uint32_t db = dst & 0xff;
  const uint32_t pr = (static_cast<uint32_t>(sr) * sa + 127) / 255;
  const uint32_t pg = (static_cast<uint32_t>(sg) * sa + 127) / 255;
  const uint32_t pb = (static_cast<uint32_t>(sb) * sa + 127) / 255;
  const uint32_t out_a = std::min(255u, sa + (da * inv + 127) / 255);
  const uint32_t out_r = std::min(255u, pr + (dr * inv + 127) / 255);
  const uint32_t out_g = std::min(255u, pg + (dg * inv + 127) / 255);
  const uint32_t out_b = std::min(255u, pb + (db * inv + 127) / 255);
  return (out_a << 24) | (out_r << 16) | (out_g << 8) | out_b;
}

void DrawCirclePill(uint32_t* pixels, int w, int h, const RECT& rc, uint8_t r,
                    uint8_t g, uint8_t b, uint8_t a) {
  const double cx = (rc.left + rc.right) * 0.5;
  const double cy = (rc.top + rc.bottom) * 0.5;
  const double rad = std::min(rc.right - rc.left, rc.bottom - rc.top) * 0.5;
  const int x0 = std::max(0, static_cast<int>(rc.left) - 1);
  const int y0 = std::max(0, static_cast<int>(rc.top) - 1);
  const int x1 = std::min(w, static_cast<int>(rc.right) + 1);
  const int y1 = std::min(h, static_cast<int>(rc.bottom) + 1);
  for (int y = y0; y < y1; ++y) {
    uint32_t* row = pixels + y * w;
    for (int x = x0; x < x1; ++x) {
      const double d = std::hypot((x + 0.5) - cx, (y + 0.5) - cy);
      if (d < rad + 0.75) {
        const double cov = std::clamp(rad + 0.5 - d, 0.0, 1.0);
        const uint8_t eff_a = static_cast<uint8_t>(a * cov);
        if (eff_a > 0) {
          row[x] = BlendOver(row[x], r, g, b, eff_a);
        }
      }
    }
  }
}

/// 将白底黑字以外的透明文字渲染到纯黑临时位图，再按亮度作为覆盖度叠到 32 位透明画布上，避免 GDI 清零 alpha 字节。
void DrawAlphaText(uint32_t* dst_pixels, int dst_w, int dst_h,
                   const std::wstring& text, const RECT& rc, HFONT font,
                   uint8_t r, uint8_t g, uint8_t b, UINT flags) {
  const int tw = rc.right - rc.left;
  const int th = rc.bottom - rc.top;
  if (tw <= 0 || th <= 0 || text.empty()) return;

  BITMAPINFO bmi{};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = tw;
  bmi.bmiHeader.biHeight = -th;
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;

  void* bits = nullptr;
  HDC screen = GetDC(nullptr);
  HDC dc = CreateCompatibleDC(screen);
  HBITMAP bmp = CreateDIBSection(dc, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (bmp && bits) {
    HGDIOBJ old_bmp = SelectObject(dc, bmp);
    HGDIOBJ old_font = SelectObject(dc, font);
    SetBkMode(dc, TRANSPARENT);
    SetTextColor(dc, RGB(255, 255, 255));
    RECT local{0, 0, tw, th};
    DrawTextW(dc, text.c_str(), static_cast<int>(text.size()), &local, flags);
    SelectObject(dc, old_font);
    SelectObject(dc, old_bmp);

    const auto* src = static_cast<const uint32_t*>(bits);
    for (int y = 0; y < th; ++y) {
      const int dy = rc.top + y;
      if (dy < 0 || dy >= dst_h) continue;
      uint32_t* drow = dst_pixels + dy * dst_w;
      const uint32_t* srow = src + y * tw;
      for (int x = 0; x < tw; ++x) {
        const int dx = rc.left + x;
        if (dx < 0 || dx >= dst_w) continue;
        const uint32_t p = srow[x];
        const uint8_t lum = static_cast<uint8_t>(
            std::max({(p >> 16) & 0xff, (p >> 8) & 0xff, p & 0xff}));
        if (lum > 0) {
          drow[dx] = BlendOver(drow[dx], r, g, b, lum);
        }
      }
    }
  }
  if (bmp) DeleteObject(bmp);
  DeleteDC(dc);
  ReleaseDC(nullptr, screen);
}
}  // namespace

DesktopMediaOverlay::~DesktopMediaOverlay() { Close(); }

void DesktopMediaOverlay::EnsureWindowClass() {
  if (class_registered_) return;
  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.style = CS_HREDRAW | CS_VREDRAW | CS_DBLCLKS;
  wc.lpfnWndProc = &DesktopMediaOverlay::WndProc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  wc.lpszClassName = kMediaOverlayClass;
  if (RegisterClassExW(&wc) != 0 ||
      GetLastError() == ERROR_CLASS_ALREADY_EXISTS) {
    class_registered_ = true;
  }
}

void DesktopMediaOverlay::ResetTransform() {
  zoom_ = 1.0;
  pan_x_ = 0.0;
  pan_y_ = 0.0;
}

void DesktopMediaOverlay::LoadCurrentImage() {
  if (current_bmp_) {
    DeleteObject(current_bmp_);
    current_bmp_ = nullptr;
  }
  img_w_ = 0;
  img_h_ = 0;
  ResetTransform();
  if (index_ < 0 || index_ >= static_cast<int>(items_.size())) return;
  DecodedImage img = LoadWicImage32(items_[index_].file_path);
  current_bmp_ = img.bitmap;
  img_w_ = img.width;
  img_h_ = img.height;
}

void DesktopMediaOverlay::Step(int delta) {
  if (items_.size() <= 1) return;
  const int count = static_cast<int>(items_.size());
  index_ = (index_ + delta + count) % count;
  LoadCurrentImage();
  Render();
}

bool DesktopMediaOverlay::Show(HWND owner,
                               const std::vector<MediaOverlayItem>& items,
                               int initial_index) {
  if (items.empty()) return false;
  EnsureWindowClass();
  if (!class_registered_) return false;
  Close();

  items_ = items;
  index_ = std::clamp(initial_index, 0, static_cast<int>(items_.size()) - 1);
  LoadCurrentImage();

  const HMONITOR monitor =
      owner ? MonitorFromWindow(owner, MONITOR_DEFAULTTONEAREST)
            : MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  GetMonitorInfoW(monitor, &mi);
  window_rect_ = mi.rcMonitor;

  hwnd_ = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_LAYERED, kMediaOverlayClass, L"Yunhugram", WS_POPUP,
      window_rect_.left, window_rect_.top,
      window_rect_.right - window_rect_.left,
      window_rect_.bottom - window_rect_.top, nullptr, nullptr,
      GetModuleHandleW(nullptr), this);
  if (!hwnd_) {
    Close();
    return false;
  }

  Render();
  ShowWindow(hwnd_, SW_SHOW);
  SetForegroundWindow(hwnd_);
  SetFocus(hwnd_);
  return true;
}

void DesktopMediaOverlay::Close() {
  if (hwnd_ && IsWindow(hwnd_)) {
    SetWindowLongPtrW(hwnd_, GWLP_USERDATA, 0);
    DestroyWindow(hwnd_);
  }
  hwnd_ = nullptr;
  if (current_bmp_) {
    DeleteObject(current_bmp_);
    current_bmp_ = nullptr;
  }
  img_w_ = 0;
  img_h_ = 0;
  items_.clear();
  dragging_ = false;
}

RECT DesktopMediaOverlay::ComputeImageRect(const RECT& client) const {
  if (img_w_ <= 0 || img_h_ <= 0) return RECT{0, 0, 0, 0};
  const int cw = client.right - client.left;
  const int ch = client.bottom - client.top;
  const double pad_w = std::max(120.0, cw - 120.0);
  const double pad_h = std::max(120.0, ch - 130.0);
  const double base_scale =
      std::min(1.0, std::min(pad_w / img_w_, pad_h / img_h_));
  const double scale = base_scale * zoom_;
  const int dw = std::max(1, static_cast<int>(std::round(img_w_ * scale)));
  const int dh = std::max(1, static_cast<int>(std::round(img_h_ * scale)));
  const int left = static_cast<int>(std::round((cw - dw) * 0.5 + pan_x_));
  const int top = static_cast<int>(std::round((ch - dh) * 0.5 + pan_y_));
  return RECT{left, top, left + dw, top + dh};
}

void DesktopMediaOverlay::Render() {
  if (!hwnd_ || !IsWindow(hwnd_)) return;
  const int cw = window_rect_.right - window_rect_.left;
  const int ch = window_rect_.bottom - window_rect_.top;
  if (cw <= 0 || ch <= 0) return;

  BITMAPINFO bmi{};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = cw;
  bmi.bmiHeader.biHeight = -ch;
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;

  void* raw_bits = nullptr;
  HDC screen_dc = GetDC(nullptr);
  HDC mem = CreateCompatibleDC(screen_dc);
  HBITMAP surface =
      CreateDIBSection(mem, &bmi, DIB_RGB_COLORS, &raw_bits, nullptr, 0);
  if (!surface || !raw_bits) {
    if (surface) DeleteObject(surface);
    DeleteDC(mem);
    ReleaseDC(nullptr, screen_dc);
    return;
  }
  HGDIOBJ old_bmp = SelectObject(mem, surface);
  auto* pixels = static_cast<uint32_t*>(raw_bits);

  // 仅背景遮罩使用半透明深色（约 86% 不透明，与 Telegram Desktop 一致）
  const uint32_t backdrop = PackPremul(10, 12, 16, 220);
  std::fill(pixels, pixels + static_cast<size_t>(cw) * ch, backdrop);

  const RECT client{0, 0, cw, ch};
  last_img_rc_ = ComputeImageRect(client);

  // 图片本体完全不透明绘制（先在图片区域填充不透明底色，再以高质量缩放混合原图并确保 alpha=255）
  if (current_bmp_ && img_w_ > 0 && img_h_ > 0) {
    const int x0 = std::max(0, static_cast<int>(last_img_rc_.left));
    const int y0 = std::max(0, static_cast<int>(last_img_rc_.top));
    const int x1 = std::min(cw, static_cast<int>(last_img_rc_.right));
    const int y1 = std::min(ch, static_cast<int>(last_img_rc_.bottom));
    if (x0 < x1 && y0 < y1) {
      const uint32_t opaque_plate = PackPremul(18, 20, 24, 255);
      for (int y = y0; y < y1; ++y) {
        uint32_t* row = pixels + y * cw;
        std::fill(row + x0, row + x1, opaque_plate);
      }

      HDC src_dc = CreateCompatibleDC(mem);
      HGDIOBJ old_src = SelectObject(src_dc, current_bmp_);
      SetStretchBltMode(mem, HALFTONE);
      SetBrushOrgEx(mem, 0, 0, nullptr);
      BLENDFUNCTION bf{};
      bf.BlendOp = AC_SRC_OVER;
      bf.SourceConstantAlpha = 255;
      bf.AlphaFormat = AC_SRC_ALPHA;
      AlphaBlend(mem, last_img_rc_.left, last_img_rc_.top,
                 last_img_rc_.right - last_img_rc_.left,
                 last_img_rc_.bottom - last_img_rc_.top, src_dc, 0, 0, img_w_,
                 img_h_, bf);
      SelectObject(src_dc, old_src);
      DeleteDC(src_dc);

      // 确保图片矩形内所有像素完全不透明，不透出桌面背景。
      for (int y = y0; y < y1; ++y) {
        uint32_t* row = pixels + y * cw;
        for (int x = x0; x < x1; ++x) {
          row[x] |= 0xFF000000u;
        }
      }
    }
  }

  // 右上角关闭按钮与左右切换按钮（按钮本身清晰可见，不随背景变虚）
  close_rc_ = RECT{cw - 56, 16, cw - 16, 56};
  prev_rc_ = RECT{0, 0, 0, 0};
  next_rc_ = RECT{0, 0, 0, 0};
  if (items_.size() > 1) {
    prev_rc_ = RECT{20, (ch - 52) / 2, 72, (ch + 52) / 2};
    next_rc_ = RECT{cw - 72, (ch - 52) / 2, cw - 20, (ch + 52) / 2};
  }

  HFONT icon_font = CreateFontW(
      -22, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
      OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY,
      DEFAULT_PITCH, L"Segoe UI");
  DrawCirclePill(pixels, cw, ch, close_rc_, 36, 40, 46, 224);
  DrawAlphaText(pixels, cw, ch, L"×", close_rc_, icon_font, 255, 255, 255,
                DT_CENTER | DT_VCENTER | DT_SINGLELINE);
  if (items_.size() > 1) {
    DrawCirclePill(pixels, cw, ch, prev_rc_, 36, 40, 46, 224);
    DrawCirclePill(pixels, cw, ch, next_rc_, 36, 40, 46, 224);
    DrawAlphaText(pixels, cw, ch, L"‹", prev_rc_, icon_font, 255, 255, 255,
                  DT_CENTER | DT_VCENTER | DT_SINGLELINE);
    DrawAlphaText(pixels, cw, ch, L"›", next_rc_, icon_font, 255, 255, 255,
                  DT_CENTER | DT_VCENTER | DT_SINGLELINE);
  }
  DeleteObject(icon_font);

  // 底部发送者与计数信息条
  if (index_ >= 0 && index_ < static_cast<int>(items_.size())) {
    const auto& cur = items_[index_];
    std::wstring info = cur.sender;
    if (!cur.subtitle.empty()) {
      if (!info.empty()) info += L"   ";
      info += cur.subtitle;
    }
    if (items_.size() > 1) {
      if (!info.empty()) info += L"   ";
      info += std::to_wstring(index_ + 1) + L" / " +
              std::to_wstring(items_.size());
    }
    if (!info.empty()) {
      HFONT caption_font = CreateFontW(
          -14, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
          OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY,
          DEFAULT_PITCH, L"Microsoft YaHei UI");
      RECT bar{24, ch - 44, cw - 24, ch - 12};
      DrawAlphaText(pixels, cw, ch, info, bar, caption_font, 238, 242, 248,
                    DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS |
                        DT_NOPREFIX);
      DeleteObject(caption_font);
    }
  }

  POINT pt_dst{window_rect_.left, window_rect_.top};
  SIZE sz{cw, ch};
  POINT pt_src{0, 0};
  BLENDFUNCTION win_blend{};
  win_blend.BlendOp = AC_SRC_OVER;
  win_blend.SourceConstantAlpha = 255;
  win_blend.AlphaFormat = AC_SRC_ALPHA;
  UpdateLayeredWindow(hwnd_, screen_dc, &pt_dst, &sz, mem, &pt_src, 0,
                      &win_blend, ULW_ALPHA);

  SelectObject(mem, old_bmp);
  DeleteObject(surface);
  DeleteDC(mem);
  ReleaseDC(nullptr, screen_dc);
}

LRESULT CALLBACK DesktopMediaOverlay::WndProc(HWND hwnd, UINT msg,
                                              WPARAM wparam, LPARAM lparam) {
  if (msg == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lparam);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                      reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
    return TRUE;
  }
  auto* self = reinterpret_cast<DesktopMediaOverlay*>(
      GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (!self) return DefWindowProcW(hwnd, msg, wparam, lparam);

  switch (msg) {
    case WM_KEYDOWN:
      switch (wparam) {
        case VK_ESCAPE:
          self->Close();
          return 0;
        case VK_LEFT:
          self->Step(-1);
          return 0;
        case VK_RIGHT:
          self->Step(1);
          return 0;
        case VK_OEM_PLUS:
        case VK_ADD:
          self->zoom_ = std::min(5.0, self->zoom_ * 1.25);
          self->Render();
          return 0;
        case VK_OEM_MINUS:
        case VK_SUBTRACT:
          self->zoom_ = std::max(0.5, self->zoom_ / 1.25);
          self->Render();
          return 0;
        case '0':
          self->ResetTransform();
          self->Render();
          return 0;
      }
      return 0;

    case WM_MOUSEWHEEL: {
      const int delta = GET_WHEEL_DELTA_WPARAM(wparam);
      self->zoom_ = std::clamp(
          self->zoom_ * (delta > 0 ? 1.18 : (1.0 / 1.18)), 0.5, 5.0);
      if (self->zoom_ <= 1.01) {
        self->pan_x_ = 0.0;
        self->pan_y_ = 0.0;
      }
      self->Render();
      return 0;
    }

    case WM_LBUTTONDBLCLK: {
      if (self->zoom_ > 1.05) {
        self->ResetTransform();
      } else {
        self->zoom_ = 2.0;
      }
      self->Render();
      return 0;
    }

    case WM_LBUTTONDOWN: {
      const POINT pt{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      if (PtInRect(&self->close_rc_, pt)) {
        self->Close();
        return 0;
      }
      if (PtInRect(&self->prev_rc_, pt)) {
        self->Step(-1);
        return 0;
      }
      if (PtInRect(&self->next_rc_, pt)) {
        self->Step(1);
        return 0;
      }
      if (!PtInRect(&self->last_img_rc_, pt)) {
        self->Close();
        return 0;
      }
      self->dragging_ = true;
      self->drag_last_ = pt;
      SetCapture(hwnd);
      return 0;
    }

    case WM_MOUSEMOVE:
      if (self->dragging_) {
        const POINT pt{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
        self->pan_x_ += (pt.x - self->drag_last_.x);
        self->pan_y_ += (pt.y - self->drag_last_.y);
        self->drag_last_ = pt;
        self->Render();
      }
      return 0;

    case WM_LBUTTONUP:
      if (self->dragging_) {
        self->dragging_ = false;
        ReleaseCapture();
      }
      return 0;

    case WM_RBUTTONUP:
      self->Close();
      return 0;

    default:
      return DefWindowProcW(hwnd, msg, wparam, lparam);
  }
}
