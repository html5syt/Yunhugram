#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <memory>
#include <string>

#include "win32_window.h"

// A window that hosts a Flutter view with Telegram Desktop custom Windows chrome.
class FlutterWindow : public Win32Window {
 public:
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void ApplyTitleBarTheme(bool dark, uint32_t caption_rgb, uint32_t text_rgb);
  void NotifyMaximizedState(HWND hwnd);
  bool SpawnChatWindow(const std::string& payload);

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;
  bool is_maximized_ = false;
  bool custom_theme_applied_ = false;
  HWND child_hwnd_ = nullptr;
  WNDPROC orig_child_proc_ = nullptr;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
