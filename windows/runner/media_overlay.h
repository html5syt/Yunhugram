#ifndef RUNNER_MEDIA_OVERLAY_H_
#define RUNNER_MEDIA_OVERLAY_H_

#include <windows.h>

#include <string>
#include <vector>

#include "wic_image.h"

struct MediaOverlayItem {
  std::wstring file_path;
  std::wstring sender;
  std::wstring subtitle;
};

// In-process full-screen translucent media overlay window (Telegram Desktop
// style). Uses UpdateLayeredWindow so only the backdrop is translucent while
// images, animated GIFs, and vector controls remain crisp and opaque.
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
  void ClearFrames();
  void ScheduleAnimTimer();
  void AdvanceFrame();
  void ResetTransform();
  void Step(int delta);
  void Render();
  RECT ComputeImageRect(const RECT& client) const;

  bool class_registered_ = false;
  HWND hwnd_ = nullptr;
  RECT window_rect_{};
  std::vector<MediaOverlayItem> items_;
  int index_ = 0;
  std::vector<AnimatedImageFrame> frames_;
  size_t frame_index_ = 0;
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
