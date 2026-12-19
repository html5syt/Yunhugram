#ifndef RUNNER_WINDOW_AUDIO_CAPTURE_H_
#define RUNNER_WINDOW_AUDIO_CAPTURE_H_

#include <windows.h>

#include <atomic>
#include <cstdint>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

struct WindowAudioTarget {
  DWORD top_pid = 0;
  DWORD resolved_pid = 0;
  HWND resolved_hwnd = nullptr;
  std::wstring process_name;
  bool is_uwp = false;
  bool has_active_session = false;
  bool needs_custom_bridge = false;
};

// 参照 OBS win-capture / win-wasapi 逻辑：解析指定窗口真实发声进程与句柄，
// 兼容 UWP ApplicationFrameHost -> Windows.UI.Core.CoreWindow 及多进程音频会话。
WindowAudioTarget ResolveWindowAudioTarget(HWND hwnd);

// 基于 Windows 10 2004+ WASAPI Process Loopback 的按进程树音频捕获器：
// 可捕获单个目标窗口进程树音频，或捕获当前应用通话回放供本地录音写入。
class WindowsLoopbackCapture {
 public:
  using ChunkCallback =
      std::function<void(const int16_t* pcm, size_t samples, uint32_t sample_rate,
                         uint16_t channels)>;

  WindowsLoopbackCapture() = default;
  ~WindowsLoopbackCapture();

  bool Start(DWORD target_pid, bool include_tree, ChunkCallback on_chunk);
  void Stop();
  bool IsRunning() const { return running_.load(std::memory_order_relaxed); }

 private:
  void RunLoop(DWORD target_pid, bool include_tree, ChunkCallback on_chunk);

  std::mutex mutex_;
  std::thread thread_;
  std::atomic<bool> running_{false};
  HANDLE stop_event_ = nullptr;
};

#endif  // RUNNER_WINDOW_AUDIO_CAPTURE_H_
