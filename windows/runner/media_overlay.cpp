#include "media_overlay.h"

#include <windowsx.h>

#include <algorithm>
#include <cmath>

#include "wic_image.h"

namespace {
constexpr const wchar_t kMediaOverlayClass[] = L"YunhugramMediaOverlay";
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
  if (hwnd_) InvalidateRect(hwnd_, nullptr, FALSE);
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
  const RECT r = mi.rcMonitor;

  hwnd_ = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_LAYERED, kMediaOverlayClass, L"Yunhugram", WS_POPUP,
      r.left, r.top, r.right - r.left, r.bottom - r.top, nullptr, nullptr,
      GetModuleHandleW(nullptr), this);
  if (!hwnd_) {
    Close();
    return false;
  }

  // 半透明深色全屏遮罩（对照 Telegram Desktop Media::View::OverlayWidget）
  SetLayeredWindowAttributes(hwnd_, 0, 238, LWA_ALPHA);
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
  const int cx = cw / 2 + static_cast<int>(std::round(pan_x_));
  const int cy = ch / 2 + static_cast<int>(std::round(pan_y_));
  return RECT{cx - dw / 2, cy - dh / 2, cx + dw / 2, cy + dh / 2};
}

void DesktopMediaOverlay::Paint(HDC hdc, const RECT& client) {
  const int cw = client.right - client.left;
  const int ch = client.bottom - client.top;
  if (cw <= 0 || ch <= 0) return;

  HDC mem = CreateCompatibleDC(hdc);
  HBITMAP back = CreateCompatibleBitmap(hdc, cw, ch);
  HGDIOBJ old_back = SelectObject(mem, back);

  HBRUSH bg = CreateSolidBrush(RGB(14, 16, 20));
  FillRect(mem, &client, bg);
  DeleteObject(bg);

  last_img_rc_ = ComputeImageRect(client);
  if (current_bmp_ && img_w_ > 0 && img_h_ > 0) {
    HDC src = CreateCompatibleDC(mem);
    HGDIOBJ old_src = SelectObject(src, current_bmp_);
    SetStretchBltMode(mem, HALFTONE);
    SetBrushOrgEx(mem, 0, 0, nullptr);
    StretchBlt(mem, last_img_rc_.left, last_img_rc_.top,
               last_img_rc_.right - last_img_rc_.left,
               last_img_rc_.bottom - last_img_rc_.top, src, 0, 0, img_w_,
               img_h_, SRCCOPY);
    SelectObject(src, old_src);
    DeleteDC(src);
  }

  // 右上角关闭按钮 ×
  close_rc_ = RECT{cw - 60, 16, cw - 16, 60};
  HBRUSH btn_br = CreateSolidBrush(RGB(42, 46, 54));
  HPEN null_pen = CreatePen(PS_NULL, 0, 0);
  HGDIOBJ old_br = SelectObject(mem, btn_br);
  HGDIOBJ old_pen = SelectObject(mem, null_pen);
  Ellipse(mem, close_rc_.left, close_rc_.top, close_rc_.right,
          close_rc_.bottom);

  SetBkMode(mem, TRANSPARENT);
  SetTextColor(mem, RGB(245, 245, 245));
  HFONT icon_font = CreateFontW(
      -24, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
      OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
      DEFAULT_PITCH, L"Microsoft YaHei UI");
  HGDIOBJ old_font = SelectObject(mem, icon_font);
  DrawTextW(mem, L"×", 1, &close_rc_, DT_CENTER | DT_VCENTER | DT_SINGLELINE);

  // 多图画廊左右切换按钮
  prev_rc_ = RECT{0, 0, 0, 0};
  next_rc_ = RECT{0, 0, 0, 0};
  if (items_.size() > 1) {
    const int mid_y = ch / 2;
    prev_rc_ = RECT{22, mid_y - 26, 74, mid_y + 26};
    next_rc_ = RECT{cw - 74, mid_y - 26, cw - 22, mid_y + 26};
    Ellipse(mem, prev_rc_.left, prev_rc_.top, prev_rc_.right, prev_rc_.bottom);
    Ellipse(mem, next_rc_.left, next_rc_.top, next_rc_.right, next_rc_.bottom);
    DrawTextW(mem, L"‹", 1, &prev_rc_, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
    DrawTextW(mem, L"›", 1, &next_rc_, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
  }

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
          OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
          DEFAULT_PITCH, L"Microsoft YaHei UI");
      SelectObject(mem, caption_font);
      SetTextColor(mem, RGB(220, 224, 230));
      RECT bar{24, ch - 44, cw - 24, ch - 12};
      DrawTextW(mem, info.c_str(), static_cast<int>(info.size()), &bar,
                DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS |
                    DT_NOPREFIX);
      DeleteObject(caption_font);
    }
  }

  SelectObject(mem, old_font);
  SelectObject(mem, old_br);
  SelectObject(mem, old_pen);
  DeleteObject(icon_font);
  DeleteObject(btn_br);
  DeleteObject(null_pen);

  BitBlt(hdc, 0, 0, cw, ch, mem, 0, 0, SRCCOPY);
  SelectObject(mem, old_back);
  DeleteObject(back);
  DeleteDC(mem);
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
          InvalidateRect(hwnd, nullptr, FALSE);
          return 0;
        case VK_OEM_MINUS:
        case VK_SUBTRACT:
          self->zoom_ = std::max(0.5, self->zoom_ / 1.25);
          InvalidateRect(hwnd, nullptr, FALSE);
          return 0;
        case '0':
          self->ResetTransform();
          InvalidateRect(hwnd, nullptr, FALSE);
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
      InvalidateRect(hwnd, nullptr, FALSE);
      return 0;
    }

    case WM_LBUTTONDBLCLK: {
      if (self->zoom_ > 1.05) {
        self->ResetTransform();
      } else {
        self->zoom_ = 2.0;
      }
      InvalidateRect(hwnd, nullptr, FALSE);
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
        InvalidateRect(hwnd, nullptr, FALSE);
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

    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC hdc = BeginPaint(hwnd, &ps);
      RECT client{};
      GetClientRect(hwnd, &client);
      self->Paint(hdc, client);
      EndPaint(hwnd, &ps);
      return 0;
    }

    default:
      return DefWindowProcW(hwnd, msg, wparam, lparam);
  }
}
