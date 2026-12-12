#include "notification_windows.h"

#include <windowsx.h>

#include <algorithm>

#include "wic_image.h"

namespace {
constexpr const wchar_t kNotifWindowClass[] = L"YunhugramDesktopNotification";
constexpr UINT_PTR kTimerFadeIn = 1;
constexpr UINT_PTR kTimerAutoHide = 2;
constexpr UINT_PTR kTimerFadeOut = 3;

COLORREF RgbColor(uint32_t rgb) {
  return RGB((rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF);
}

std::wstring FirstInitial(const std::wstring& title) {
  for (wchar_t ch : title) {
    if (ch != L' ' && ch != L'\t') {
      return std::wstring(1, ch);
    }
  }
  return L"Y";
}
}  // namespace

struct DesktopNotificationManager::PopupWindow {
  DesktopNotificationManager* manager = nullptr;
  HWND hwnd = nullptr;
  DesktopNotificationPayload payload;
  int width = 328;
  int height = 78;
  int dpi = 96;
  int alpha = 0;
  bool hovered = false;
  bool closing = false;
  RECT close_rect{};
  HBITMAP avatar_bmp = nullptr;
  ~PopupWindow() { if (avatar_bmp) DeleteObject(avatar_bmp); }
};

DesktopNotificationManager::DesktopNotificationManager() = default;

DesktopNotificationManager::~DesktopNotificationManager() { CloseAll(); }

void DesktopNotificationManager::Initialize(ClickCallback on_click) {
  on_click_ = std::move(on_click);
}

void DesktopNotificationManager::EnsureWindowClass() {
  if (class_registered_) return;
  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.style = CS_HREDRAW | CS_VREDRAW | CS_DROPSHADOW;
  wc.lpfnWndProc = &DesktopNotificationManager::WndProc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.hCursor = LoadCursorW(nullptr, IDC_HAND);
  wc.lpszClassName = kNotifWindowClass;
  if (RegisterClassExW(&wc) != 0 || GetLastError() == ERROR_CLASS_ALREADY_EXISTS) {
    class_registered_ = true;
  }
}

void DesktopNotificationManager::Show(
    const DesktopNotificationPayload& payload) {
  EnsureWindowClass();
  if (!class_registered_) return;

  const int limit = std::clamp(payload.max_count, 1, 5);
  while (static_cast<int>(popups_.size()) >= limit && !popups_.empty()) {
    DismissPopup(popups_.front().get());
  }

  auto popup = std::make_unique<PopupWindow>();
  popup->manager = this;
  popup->payload = payload;

  const HMONITOR monitor =
      MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  GetMonitorInfoW(monitor, &mi);

  const HDC screen_dc = GetDC(nullptr);
  popup->dpi = screen_dc ? GetDeviceCaps(screen_dc, LOGPIXELSX) : 96;
  if (screen_dc) ReleaseDC(nullptr, screen_dc);
  if (popup->dpi <= 0) popup->dpi = 96;

  popup->width = MulDiv(328, popup->dpi, 96);
  popup->height = MulDiv(78, popup->dpi, 96);
  const int av_px = MulDiv(46, popup->dpi, 96);
  popup->avatar_bmp = CreateCircularAvatarBitmap(payload.avatar_path, av_px, payload.accent_rgb, FirstInitial(payload.title));

  HWND hwnd = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED,
      kNotifWindowClass, L"", WS_POPUP, 0, 0, popup->width, popup->height,
      nullptr, nullptr, GetModuleHandleW(nullptr), popup.get());
  if (!hwnd) return;
  popup->hwnd = hwnd;

  const int corner_r = MulDiv(10, popup->dpi, 96);
  HRGN rgn = CreateRoundRectRgn(0, 0, popup->width + 1, popup->height + 1,
                                corner_r * 2, corner_r * 2);
  if (rgn) SetWindowRgn(hwnd, rgn, TRUE);

  SetLayeredWindowAttributes(hwnd, 0, 0, LWA_ALPHA);
  PopupWindow* raw = popup.get();
  popups_.push_back(std::move(popup));
  Relayout(payload.corner);

  ShowWindow(hwnd, SW_SHOWNOACTIVATE);
  SetTimer(hwnd, kTimerFadeIn, 16, nullptr);
  SetTimer(hwnd, kTimerAutoHide, 4600, nullptr);
  if (payload.sound) {
    MessageBeep(MB_OK);
  }
  (void)raw;
}

void DesktopNotificationManager::Relayout(const std::string& corner) {
  RECT work{};
  if (!SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0)) {
    work = RECT{0, 0, GetSystemMetrics(SM_CXSCREEN),
                GetSystemMetrics(SM_CYSCREEN)};
  }
  const bool is_left = (corner == "bottomLeft" || corner == "topLeft");
  const bool is_top = (corner == "topRight" || corner == "topLeft");

  int stack_offset = 0;
  for (auto it = popups_.rbegin(); it != popups_.rend(); ++it) {
    auto* popup = it->get();
    if (!popup->hwnd) continue;
    const int margin = MulDiv(16, popup->dpi, 96);
    const int gap = MulDiv(10, popup->dpi, 96);
    const int x = is_left ? (work.left + margin)
                          : (work.right - margin - popup->width);
    const int y = is_top
                      ? (work.top + margin + stack_offset)
                      : (work.bottom - margin - popup->height - stack_offset);
    SetWindowPos(popup->hwnd, HWND_TOPMOST, x, y, popup->width, popup->height,
                 SWP_NOACTIVATE);
    stack_offset += popup->height + gap;
  }
}

void DesktopNotificationManager::CancelChat(const std::string& chat_id) {
  if (chat_id.empty()) return;
  std::vector<PopupWindow*> matches;
  for (const auto& item : popups_) {
    if (item->payload.chat_id == chat_id) {
      matches.push_back(item.get());
    }
  }
  for (auto* p : matches) {
    DismissPopup(p);
  }
}

void DesktopNotificationManager::CloseAll() {
  auto copy = std::move(popups_);
  popups_.clear();
  for (const auto& item : copy) {
    if (item->hwnd && IsWindow(item->hwnd)) {
      SetWindowLongPtrW(item->hwnd, GWLP_USERDATA, 0);
      DestroyWindow(item->hwnd);
    }
  }
}

void DesktopNotificationManager::DismissPopup(PopupWindow* popup) {
  if (!popup) return;
  const std::string corner = popup->payload.corner;
  if (popup->hwnd && IsWindow(popup->hwnd)) {
    SetWindowLongPtrW(popup->hwnd, GWLP_USERDATA, 0);
    DestroyWindow(popup->hwnd);
    popup->hwnd = nullptr;
  }
  popups_.erase(
      std::remove_if(popups_.begin(), popups_.end(),
                     [popup](const std::unique_ptr<PopupWindow>& item) {
                       return item.get() == popup;
                     }),
      popups_.end());
  Relayout(corner);
}

LRESULT CALLBACK DesktopNotificationManager::WndProc(HWND hwnd, UINT msg,
                                                     WPARAM wparam,
                                                     LPARAM lparam) {
  if (msg == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lparam);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                      reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
    return TRUE;
  }
  auto* popup =
      reinterpret_cast<PopupWindow*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (!popup || !popup->manager) {
    return DefWindowProcW(hwnd, msg, wparam, lparam);
  }

  switch (msg) {
    case WM_TIMER: {
      if (wparam == kTimerFadeIn) {
        popup->alpha = std::min(248, popup->alpha + 32);
        SetLayeredWindowAttributes(hwnd, 0, static_cast<BYTE>(popup->alpha),
                                   LWA_ALPHA);
        if (popup->alpha >= 248) {
          KillTimer(hwnd, kTimerFadeIn);
        }
      } else if (wparam == kTimerAutoHide) {
        if (!popup->hovered) {
          KillTimer(hwnd, kTimerAutoHide);
          popup->closing = true;
          SetTimer(hwnd, kTimerFadeOut, 16, nullptr);
        }
      } else if (wparam == kTimerFadeOut) {
        popup->alpha = std::max(0, popup->alpha - 36);
        SetLayeredWindowAttributes(hwnd, 0, static_cast<BYTE>(popup->alpha),
                                   LWA_ALPHA);
        if (popup->alpha <= 0) {
          KillTimer(hwnd, kTimerFadeOut);
          popup->manager->DismissPopup(popup);
        }
      }
      return 0;
    }

    case WM_MOUSEMOVE: {
      if (!popup->hovered) {
        popup->hovered = true;
        TRACKMOUSEEVENT tme{};
        tme.cbSize = sizeof(tme);
        tme.dwFlags = TME_LEAVE;
        tme.hwndTrack = hwnd;
        TrackMouseEvent(&tme);
        InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    }

    case WM_MOUSELEAVE: {
      popup->hovered = false;
      SetTimer(hwnd, kTimerAutoHide, 2200, nullptr);
      InvalidateRect(hwnd, nullptr, FALSE);
      return 0;
    }

    case WM_LBUTTONUP: {
      const POINT pt{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      const bool hit_close = PtInRect(&popup->close_rect, pt) != FALSE;
      const std::string chat_id = popup->payload.chat_id;
      const int chat_type = popup->payload.chat_type;
      auto* mgr = popup->manager;
      mgr->DismissPopup(popup);
      if (!hit_close && mgr->on_click_) {
        mgr->on_click_(chat_id, chat_type);
      }
      return 0;
    }

    case WM_RBUTTONUP: {
      popup->manager->DismissPopup(popup);
      return 0;
    }

    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC hdc = BeginPaint(hwnd, &ps);
      RECT rc{};
      GetClientRect(hwnd, &rc);

      const bool dark = popup->payload.dark;
      const COLORREF bg = dark ? RGB(23, 33, 43) : RGB(255, 255, 255);
      const COLORREF border = dark ? RGB(44, 62, 80) : RGB(218, 223, 229);
      const COLORREF title_fg = dark ? RGB(245, 245, 245) : RGB(24, 28, 34);
      const COLORREF body_fg = dark ? RGB(142, 158, 170) : RGB(112, 117, 121);
      const COLORREF accent = RgbColor(popup->payload.accent_rgb);

      HBRUSH bg_brush = CreateSolidBrush(bg);
      HPEN border_pen = CreatePen(PS_SOLID, 1, border);
      HGDIOBJ old_brush = SelectObject(hdc, bg_brush);
      HGDIOBJ old_pen = SelectObject(hdc, border_pen);
      const int rad = MulDiv(10, popup->dpi, 96);
      RoundRect(hdc, rc.left, rc.top, rc.right, rc.bottom, rad * 2, rad * 2);

      // 左侧圆形聊天头像（使用真实头像位图，无头像时自动绘制彩色首字圆）
      const int av_size = MulDiv(46, popup->dpi, 96);
      const int av_left = MulDiv(14, popup->dpi, 96);
      const int av_top = (rc.bottom - av_size) / 2;
      HBRUSH av_brush = CreateSolidBrush(accent);
      HPEN null_pen = CreatePen(PS_NULL, 0, 0);
      SetBkMode(hdc, TRANSPARENT);
      HFONT av_font = CreateFontW(
          -MulDiv(18, popup->dpi, 96), 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE,
          FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
          CLEARTYPE_QUALITY, DEFAULT_PITCH, L"Microsoft YaHei UI");
      HGDIOBJ old_font = SelectObject(hdc, av_font);
      if (popup->avatar_bmp) {
        HDC av_dc = CreateCompatibleDC(hdc);
        HGDIOBJ old_av = SelectObject(av_dc, popup->avatar_bmp);
        BLENDFUNCTION bf{};
        bf.BlendOp = AC_SRC_OVER;
        bf.SourceConstantAlpha = 255;
        bf.AlphaFormat = AC_SRC_ALPHA;
        AlphaBlend(hdc, av_left, av_top, av_size, av_size, av_dc, 0, 0,
                   av_size, av_size, bf);
        SelectObject(av_dc, old_av);
        DeleteDC(av_dc);
      } else {
        SelectObject(hdc, av_brush);
        SelectObject(hdc, null_pen);
        Ellipse(hdc, av_left, av_top, av_left + av_size, av_top + av_size);
        SetTextColor(hdc, RGB(255, 255, 255));
        RECT av_rc{av_left, av_top, av_left + av_size, av_top + av_size};
        const std::wstring initial = FirstInitial(popup->payload.title);
        DrawTextW(hdc, initial.c_str(), static_cast<int>(initial.size()),
                  &av_rc, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
      }

      // 标题与正文
      const int text_left = av_left + av_size + MulDiv(12, popup->dpi, 96);
      const int close_size = MulDiv(22, popup->dpi, 96);
      const int close_pad = MulDiv(8, popup->dpi, 96);
      popup->close_rect =
          RECT{rc.right - close_pad - close_size, close_pad,
               rc.right - close_pad, close_pad + close_size};

      HFONT title_font = CreateFontW(
          -MulDiv(13, popup->dpi, 96), 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE,
          FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
          CLEARTYPE_QUALITY, DEFAULT_PITCH, L"Microsoft YaHei UI");
      SelectObject(hdc, title_font);
      SetTextColor(hdc, title_fg);
      RECT title_rc{text_left, MulDiv(13, popup->dpi, 96),
                    popup->close_rect.left - MulDiv(4, popup->dpi, 96),
                    MulDiv(34, popup->dpi, 96)};
      DrawTextW(hdc, popup->payload.title.c_str(),
                static_cast<int>(popup->payload.title.size()), &title_rc,
                DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS |
                    DT_NOPREFIX);

      HFONT body_font = CreateFontW(
          -MulDiv(12, popup->dpi, 96), 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
          DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
          CLEARTYPE_QUALITY, DEFAULT_PITCH, L"Microsoft YaHei UI");
      SelectObject(hdc, body_font);
      SetTextColor(hdc, body_fg);
      RECT body_rc{text_left, MulDiv(35, popup->dpi, 96),
                   rc.right - MulDiv(14, popup->dpi, 96),
                   rc.bottom - MulDiv(10, popup->dpi, 96)};
      DrawTextW(hdc, popup->payload.body.c_str(),
                static_cast<int>(popup->payload.body.size()), &body_rc,
                DT_LEFT | DT_TOP | DT_WORDBREAK | DT_END_ELLIPSIS |
                    DT_NOPREFIX);

      // 右上角关闭按钮 ×
      SetTextColor(hdc, popup->hovered ? title_fg : body_fg);
      DrawTextW(hdc, L"×", 1, &popup->close_rect,
                DT_CENTER | DT_VCENTER | DT_SINGLELINE);

      SelectObject(hdc, old_font);
      SelectObject(hdc, old_brush);
      SelectObject(hdc, old_pen);
      DeleteObject(av_font);
      DeleteObject(title_font);
      DeleteObject(body_font);
      DeleteObject(av_brush);
      DeleteObject(null_pen);
      DeleteObject(bg_brush);
      DeleteObject(border_pen);

      EndPaint(hwnd, &ps);
      return 0;
    }

    default:
      return DefWindowProcW(hwnd, msg, wparam, lparam);
  }
}
