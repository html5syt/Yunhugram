#ifndef RUNNER_RTMP_BRIDGE_H_
#define RUNNER_RTMP_BRIDGE_H_

#include <windows.h>

#include <cstdint>
#include <mutex>
#include <string>

// 子进程入口：--rtmp-bridge=<port> --chat=<chatId> 时运行，
// 不启动 Flutter 引擎，仅连接本机 Rust 回环端口并将解码后的 RTMP 画面与伴音
// 渲染到离屏 Win32 窗口供 LiveKit / WebRTC 实时采集发送给远端设备。
int RunRtmpBridgeHelper(uint16_t port, const std::string& chat_id, bool audio_only = false, bool silent_local = true);

// 主进程侧辅助进程生命周期管理器：通过 Windows Job Object 保证主进程退出时自动回收。
class RtmpBridgeManager {
 public:
  RtmpBridgeManager() = default;
  ~RtmpBridgeManager();

  // 启动辅助画布进程并等待其输出十进制 HWND 字符串；失败时返回空字符串。
  std::string Start(uint16_t port, const std::string& chat_id, bool audio_only = false, bool silent_local = true);
  void Stop();

 private:
  std::mutex mutex_;
  HANDLE job_ = nullptr;
  HANDLE process_ = nullptr;
  std::string active_hwnd_;
};

#endif  // RUNNER_RTMP_BRIDGE_H_
