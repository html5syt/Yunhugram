#ifndef RUNNER_CALL_VIDEO_RECORDER_H_
#define RUNNER_CALL_VIDEO_RECORDER_H_

#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>

struct NativeVideoTrackStats {
  bool ok = false;
  uint64_t frame_count = 0;
  uint64_t last_ms = 0;
  uint32_t width = 0;
  uint32_t height = 0;
};

// Linux 原生高帧率（50–60fps）通话视频分轨录制器：
// 参照 OBS 录播管线，直接挂载 libwebrtc::RTCVideoTrack::AddRenderer 零阻塞采集帧，
// 通过 4 帧有界丢旧队列 + 低优先级后台编码线程（libyuv SIMD + gdk-pixbuf/libjpeg-turbo + 512KB 大缓冲直写 .yhvid），
// 彻底绕开 Dart captureFrame PNG 软编与 FFI 阻塞，不影响屏幕共享与 RTMP 推流效率。
class CallVideoRecorderManager {
 public:
  CallVideoRecorderManager();
  ~CallVideoRecorderManager();

  CallVideoRecorderManager(const CallVideoRecorderManager&) = delete;
  CallVideoRecorderManager& operator=(const CallVideoRecorderManager&) = delete;

  bool StartTrack(const std::string& track_key,
                  const std::string& media_track_id,
                  const std::string& file_path,
                  uint64_t base_pts_ms,
                  int target_fps);

  NativeVideoTrackStats StopTrack(const std::string& track_key);

  void StopAll();

 private:
  struct TrackSession;
  std::mutex mutex_;
  std::unordered_map<std::string, std::unique_ptr<TrackSession>> tracks_;
};

#endif  // RUNNER_CALL_VIDEO_RECORDER_H_
