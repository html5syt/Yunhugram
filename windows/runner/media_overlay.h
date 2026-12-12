#ifndef RUNNER_MEDIA_OVERLAY_H_
#define RUNNER_MEDIA_OVERLAY_H_

#include <windows.h>

#include <string>
#include <vector>

struct MediaOverlayItem {
  std::wstring file_path;
  std::wstring sender;
  std::wstring subtitle;
};

/// 复刻 Telegram Desktop 全屏半透明媒体悬浮查看窗（进程内原生窗口，毫秒级弹出，Esc 或点击半透明背景退出）。
class DesktopMediaOverlay {
 public:
  DesktopMediaOverlay() = default;
  ~DesktopMediaOverlay();

  bool Show(HWND owner, const std::vector<MediaOverlayItem>& items,
            int initial_index);
  void Close();

 private:
  static LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wparam,
                                  LPARAM lparam);
  void EnsureWindowClass();
  void LoadCurrentImage();
  void Step(int delta);
  void ResetTransform();
  RECT ComputeImageRect(const RECT& client) const;
  void Paint(HDC hdc, const RECT& client);

  bool class_registered_ = false;
  HWND hwnd_ = nullptr;
  std::vector<MediaOverlayItem> items_;
  int index_ = 0;
  HBITMAP current_bmp_ = nullptr;
  int img_w_ = 0;
  int img_h_ = 0;
  double zoom_ = 1.0;
  double pan_x_ = 0.0;
  double pan_y_ = 0.0;
  bool dragging_ = false;
  POINT drag_last_{};
  RECT close_rc_{};
  RECT prev_rc_{};
  RECT next_rc_{};
  RECT last_img_rc_{};
};

#endif  // RUNNER_MEDIA_OVERLAY_H_
