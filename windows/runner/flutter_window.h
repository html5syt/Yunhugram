#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <oleidl.h>

#include <cstdint>
#include <memory>
#include <string>

#include "media_overlay.h"
#include "notification_windows.h"
#include "system_tray.h"
#include "win32_window.h"
#include <deque>
#include <mutex>
#include <vector>

#include "call_video_recorder.h"
#include "rtmp_bridge.h"
#include "window_audio_capture.h"
#include "windows_audio_capture.h"
#include "windows_camera.h"

// A window that hosts a Flutter view with Telegram Desktop custom Windows chrome,
// system tray menu, independent notification popups, and multi-window launching.
class FlutterWindow : public Win32Window {
 public:
  explicit FlutterWindow(const flutter::DartProject& project,
                         bool is_secondary_window = false,
                         bool is_fullscreen_overlay = false);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void ApplyTitleBarTheme(bool dark, uint32_t caption_rgb, uint32_t text_rgb);
  void NotifyMaximizedState(HWND hwnd);
  void NotifyFocusState(bool focused);
  bool SpawnSecondaryWindow(const std::wstring& flag,
                            const std::string& payload);
  void RegisterAudioChannel();
  void RegisterLiveNativeChannel();
  void DrainCallAudioChunks();
  void RegisterCameraChannel();
  void RegisterTrayAndNotificationChannels();
  void RegisterFileDropTarget();
  void RevokeFileDropTarget();

  flutter::DartProject project_;
  bool is_secondary_window_ = false;
  bool is_fullscreen_overlay_ = false;
  bool force_quit_ = false;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      tray_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      notification_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      audio_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      camera_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      deep_link_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      live_native_channel_;
  SystemTrayManager tray_;
  DesktopNotificationManager notifications_;
  DesktopMediaOverlay media_overlay_;
  WindowsAudioCapture audio_capture_;
  RtmpBridgeManager rtmp_bridge_;
  CallVideoRecorderManager call_video_recorder_;
  WindowsLoopbackCapture call_loopback_;
  struct PendingAudioChunk {
    std::vector<uint8_t> pcm_bytes;
    uint32_t sample_rate = 48000;
    uint16_t channels = 2;
  };
  std::mutex call_audio_mutex_;
  std::deque<PendingAudioChunk> call_audio_queue_;
  WindowsCameraCapture camera_capture_;
  bool is_maximized_ = false;
  bool is_fullscreen_ = false;
  LONG_PTR pre_fullscreen_style_ = 0;
  WINDOWPLACEMENT pre_fullscreen_placement_{sizeof(WINDOWPLACEMENT)};
  bool is_focused_ = true;
  bool custom_theme_applied_ = false;
  HWND child_hwnd_ = nullptr;
  WNDPROC orig_child_proc_ = nullptr;
  IDropTarget* drop_target_ = nullptr;
  bool main_drop_registered_ = false;
  bool child_drop_registered_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
