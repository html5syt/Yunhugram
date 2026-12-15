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

/// 复刻 Telegram Desktop 全屏半透明媒体悬浮查看窗：
/// 使用每像素透明度的分层窗口绘制，仅背景半透明，图片本体与控制按钮完全不透明。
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
  void Render();

  bool class_registered_ = false;
  HWND hwnd_ = nullptr;
  RECT window_rect_{};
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
