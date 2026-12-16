#ifndef RUNNER_WINDOWS_AUDIO_CAPTURE_H_
#define RUNNER_WINDOWS_AUDIO_CAPTURE_H_

#include <atomic>
#include <cstdint>
#include <future>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

struct AudioInputDeviceInfo {
  std::wstring id;
  std::wstring name;
  bool is_default = false;
};

// 基于 Windows Core Audio (WASAPI) 共享模式的原生麦克风采集与实时电平监测，
// 使用设备原生 MixFormat，解决部分 USB/蓝牙/高采样率麦克风在 Media Foundation 下无法录音的问题。
class WindowsAudioCapture {
 public:
  WindowsAudioCapture() = default;
  ~WindowsAudioCapture();

  static std::vector<AudioInputDeviceInfo> ListInputs();

  // output_path 为空时仅做电平监测，非空时同步录制单声道 16-bit PCM WAV 文件。
  bool Start(const std::wstring& device_id, const std::wstring& output_path);
  float GetLevel() const { return level_.load(std::memory_order_relaxed); }
  bool Stop(std::wstring* out_path, uint64_t* out_bytes, uint64_t* out_ms);
  void Cancel();

 private:
  void RunLoop(std::wstring device_id, std::wstring output_path,
               std::promise<bool> ready);

  std::mutex mutex_;
  std::thread thread_;
  std::atomic<bool> running_{false};
  std::atomic<float> level_{0.0f};
  std::wstring active_path_;
  std::atomic<uint64_t> data_bytes_{0};
  std::atomic<uint32_t> sample_rate_{0};
};

#endif  // RUNNER_WINDOWS_AUDIO_CAPTURE_H_
