#ifndef RUNNER_WINDOWS_CAMERA_H_
#define RUNNER_WINDOWS_CAMERA_H_

#include <flutter_texture_registrar.h>
#include <windows.h>

#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

struct WindowsCameraDeviceInfo {
  int index = 0;
  std::string name;
};

struct WindowsCameraStartResult {
  bool ok = false;
  int64_t texture_id = -1;
  int width = 0;
  int height = 0;
  int device_count = 0;
  std::string error;
};

struct WindowsCameraFrameCopy {
  bool ok = false;
  int width = 0;
  int height = 0;
  std::vector<uint8_t> rgba;
};

/// 基于 Windows Media Foundation 的本地摄像头采集器，直接向 Flutter 像素纹理推送实时画面。
class WindowsCameraCapture {
 public:
  WindowsCameraCapture() = default;
  ~WindowsCameraCapture();

  std::vector<WindowsCameraDeviceInfo> ListDevices();
  WindowsCameraStartResult Start(FlutterDesktopTextureRegistrarRef registrar,
                                 int device_index = 0);
  WindowsCameraFrameCopy CaptureLatestFrame();
  void Stop();

 private:
  static const FlutterDesktopPixelBuffer* PixelBufferCallback(
      size_t width, size_t height, void* user_data);
  const FlutterDesktopPixelBuffer* CopyPixelBuffer();
  void CaptureLoop(int device_index);

  FlutterDesktopTextureRegistrarRef registrar_ = nullptr;
  int64_t texture_id_ = -1;
  std::atomic<bool> running_{false};
  std::thread worker_;

  std::mutex frame_mutex_;
  std::vector<uint8_t> front_rgba_;
  std::vector<uint8_t> back_rgba_;
  int width_ = 0;
  int height_ = 0;
  FlutterDesktopPixelBuffer pixel_buffer_{};
};

#endif  // RUNNER_WINDOWS_CAMERA_H_
