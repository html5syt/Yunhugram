#ifndef RUNNER_RTMP_BRIDGE_H_
#define RUNNER_RTMP_BRIDGE_H_

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

struct RtmpDirectStreamInfo {
  bool ok = false;
  std::string stream_id;
  std::string video_track_id;
  std::string audio_track_id;
};

// Windows 原生 RTMP 直通 WebRTC 桥接器：
// 完全摆脱窗口采集与扬声器回环，直接向 libwebrtc 自定义 RTCVideoSource / RTCAudioSource 注入
// 解码后的 I420 视频帧与 48kHz PCM 音频帧。
class RtmpBridgeManager {
 public:
  RtmpBridgeManager() = default;
  ~RtmpBridgeManager();

  RtmpDirectStreamInfo Start(uint16_t port, const std::string& chat_id,
                             bool want_video, bool want_audio,
                             bool silent_local = true);
  void Stop();

 private:
  struct Impl;
  std::mutex mutex_;
  Impl* impl_ = nullptr;
};

#endif  // RUNNER_RTMP_BRIDGE_H_
