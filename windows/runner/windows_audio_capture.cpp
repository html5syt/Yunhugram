#include "windows_audio_capture.h"

#include <windows.h>
#include <initguid.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <ksmedia.h>
#include <propkeydef.h>
#include <functiondiscoverykeys_devpkey.h>
#include <propvarutil.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <fstream>
#include <vector>

namespace {
using Microsoft::WRL::ComPtr;

class ScopedCom {
 public:
  ScopedCom() : hr_(CoInitializeEx(nullptr, COINIT_MULTITHREADED)) {}
  ~ScopedCom() {
    if (SUCCEEDED(hr_)) CoUninitialize();
  }
  bool ok() const { return SUCCEEDED(hr_) || hr_ == RPC_E_CHANGED_MODE; }

 private:
  HRESULT hr_;
};

std::wstring GetDeviceId(IMMDevice* device) {
  if (!device) return {};
  LPWSTR raw = nullptr;
  if (FAILED(device->GetId(&raw)) || !raw) return {};
  std::wstring id(raw);
  CoTaskMemFree(raw);
  return id;
}

std::wstring GetDeviceFriendlyName(IMMDevice* device) {
  if (!device) return {};
  ComPtr<IPropertyStore> props;
  if (FAILED(device->OpenPropertyStore(STGM_READ, &props)) || !props) {
    return {};
  }
  PROPVARIANT val;
  PropVariantInit(&val);
  std::wstring name;
  if (SUCCEEDED(props->GetValue(PKEY_Device_FriendlyName, &val))) {
    if (val.vt == VT_LPWSTR && val.pwszVal) {
      name = val.pwszVal;
    }
  }
  PropVariantClear(&val);
  return name;
}

void WriteWavHeader(std::ofstream& out, uint32_t sample_rate,
                    uint32_t data_bytes) {
  const uint16_t channels = 1;
  const uint16_t bits = 16;
  const uint32_t byte_rate = sample_rate * channels * (bits / 8);
  const uint16_t block_align = channels * (bits / 8);
  const uint32_t riff_size = 36 + data_bytes;
  uint8_t header[44] = {};
  memcpy(header + 0, "RIFF", 4);
  memcpy(header + 4, &riff_size, 4);
  memcpy(header + 8, "WAVE", 4);
  memcpy(header + 12, "fmt ", 4);
  const uint32_t fmt_size = 16;
  const uint16_t audio_fmt = 1;
  memcpy(header + 16, &fmt_size, 4);
  memcpy(header + 20, &audio_fmt, 2);
  memcpy(header + 22, &channels, 2);
  memcpy(header + 24, &sample_rate, 4);
  memcpy(header + 28, &byte_rate, 4);
  memcpy(header + 32, &block_align, 2);
  memcpy(header + 34, &bits, 2);
  memcpy(header + 36, "data", 4);
  memcpy(header + 40, &data_bytes, 4);
  out.seekp(0, std::ios::beg);
  out.write(reinterpret_cast<const char*>(header), sizeof(header));
}

bool IsFloatFormat(const WAVEFORMATEX* fmt) {
  if (!fmt) return false;
  if (fmt->wFormatTag == WAVE_FORMAT_IEEE_FLOAT) return true;
  if (fmt->wFormatTag == WAVE_FORMAT_EXTENSIBLE &&
      fmt->cbSize >= sizeof(WAVEFORMATEXTENSIBLE) - sizeof(WAVEFORMATEX)) {
    const auto* ext = reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(fmt);
    return IsEqualGUID(ext->SubFormat, KSDATAFORMAT_SUBTYPE_IEEE_FLOAT) != 0;
  }
  return false;
}
}  // namespace

WindowsAudioCapture::~WindowsAudioCapture() { Cancel(); }

std::vector<AudioInputDeviceInfo> WindowsAudioCapture::ListInputs() {
  std::vector<AudioInputDeviceInfo> list;
  ScopedCom com;
  if (!com.ok()) return list;

  ComPtr<IMMDeviceEnumerator> enumerator;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                              CLSCTX_ALL, IID_PPV_ARGS(&enumerator)))) {
    return list;
  }

  std::wstring default_id;
  ComPtr<IMMDevice> def_dev;
  if (SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eCapture, eConsole,
                                                    &def_dev)) ||
      SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eCapture, eCommunications,
                                                    &def_dev))) {
    default_id = GetDeviceId(def_dev.Get());
  }

  ComPtr<IMMDeviceCollection> collection;
  if (FAILED(enumerator->EnumAudioEndpoints(eCapture, DEVICE_STATE_ACTIVE,
                                            &collection))) {
    return list;
  }
  UINT count = 0;
  collection->GetCount(&count);
  for (UINT i = 0; i < count; ++i) {
    ComPtr<IMMDevice> dev;
    if (FAILED(collection->Item(i, &dev)) || !dev) continue;
    AudioInputDeviceInfo info;
    info.id = GetDeviceId(dev.Get());
    info.name = GetDeviceFriendlyName(dev.Get());
    if (info.id.empty()) continue;
    if (info.name.empty()) info.name = info.id;
    info.is_default = (!default_id.empty() && info.id == default_id);
    list.push_back(std::move(info));
  }
  std::stable_sort(list.begin(), list.end(),
                   [](const AudioInputDeviceInfo& a,
                      const AudioInputDeviceInfo& b) {
                     return a.is_default && !b.is_default;
                   });
  return list;
}

bool WindowsAudioCapture::Start(const std::wstring& device_id,
                                const std::wstring& output_path) {
  Cancel();
  std::lock_guard<std::mutex> lock(mutex_);
  running_.store(true, std::memory_order_relaxed);
  level_.store(0.0f, std::memory_order_relaxed);
  data_bytes_.store(0, std::memory_order_relaxed);
  sample_rate_.store(0, std::memory_order_relaxed);
  active_path_ = output_path;

  std::promise<bool> ready_promise;
  auto ready_future = ready_promise.get_future();
  thread_ = std::thread(&WindowsAudioCapture::RunLoop, this, device_id,
                        output_path, std::move(ready_promise));

  if (ready_future.wait_for(std::chrono::milliseconds(1500)) ==
      std::future_status::ready) {
    if (ready_future.get()) {
      return true;
    }
  }
  running_.store(false, std::memory_order_relaxed);
  if (thread_.joinable()) thread_.join();
  active_path_.clear();
  return false;
}

bool WindowsAudioCapture::Stop(std::wstring* out_path, uint64_t* out_bytes,
                               uint64_t* out_ms) {
  std::lock_guard<std::mutex> lock(mutex_);
  running_.store(false, std::memory_order_relaxed);
  if (thread_.joinable()) {
    thread_.join();
  }
  level_.store(0.0f, std::memory_order_relaxed);
  const uint64_t bytes = data_bytes_.load(std::memory_order_relaxed);
  const uint32_t rate = sample_rate_.load(std::memory_order_relaxed);
  if (out_path) *out_path = active_path_;
  if (out_bytes) *out_bytes = bytes;
  if (out_ms) {
    *out_ms = rate > 0 ? (bytes / 2) * 1000 / rate : 0;
  }
  const bool had = !active_path_.empty();
  active_path_.clear();
  return had;
}

void WindowsAudioCapture::Cancel() {
  std::wstring path;
  Stop(&path, nullptr, nullptr);
  if (!path.empty()) {
    DeleteFileW(path.c_str());
  }
}

void WindowsAudioCapture::RunLoop(std::wstring device_id,
                                  std::wstring output_path,
                                  std::promise<bool> ready) {
  ScopedCom com;
  if (!com.ok()) {
    ready.set_value(false);
    return;
  }

  ComPtr<IMMDeviceEnumerator> enumerator;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                              CLSCTX_ALL, IID_PPV_ARGS(&enumerator)))) {
    ready.set_value(false);
    return;
  }

  ComPtr<IMMDevice> device;
  if (!device_id.empty()) {
    enumerator->GetDevice(device_id.c_str(), &device);
  }
  if (!device) {
    if (FAILED(enumerator->GetDefaultAudioEndpoint(eCapture, eConsole,
                                                   &device))) {
      enumerator->GetDefaultAudioEndpoint(eCapture, eCommunications, &device);
    }
  }
  if (!device) {
    ComPtr<IMMDeviceCollection> coll;
    if (SUCCEEDED(enumerator->EnumAudioEndpoints(eCapture, DEVICE_STATE_ACTIVE,
                                                 &coll))) {
      UINT cnt = 0;
      if (SUCCEEDED(coll->GetCount(&cnt)) && cnt > 0) {
        coll->Item(0, &device);
      }
    }
  }
  if (!device) {
    ready.set_value(false);
    return;
  }

  ComPtr<IAudioClient> client;
  if (FAILED(device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                              &client)) ||
      !client) {
    ready.set_value(false);
    return;
  }

  WAVEFORMATEX* wfex = nullptr;
  if (FAILED(client->GetMixFormat(&wfex)) || !wfex) {
    ready.set_value(false);
    return;
  }

  const uint32_t rate = wfex->nSamplesPerSec;
  const uint16_t channels = std::max<uint16_t>(1, wfex->nChannels);
  const uint16_t bits = wfex->wBitsPerSample;
  const bool is_float = IsFloatFormat(wfex);

  constexpr REFERENCE_TIME kBufferDuration = 2000000;  // 200ms
  HRESULT hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED, 0, kBufferDuration,
                                  0, wfex, nullptr);
  CoTaskMemFree(wfex);
  if (FAILED(hr)) {
    ready.set_value(false);
    return;
  }

  ComPtr<IAudioCaptureClient> capture;
  if (FAILED(client->GetService(IID_PPV_ARGS(&capture))) || !capture) {
    ready.set_value(false);
    return;
  }

  std::ofstream wav_file;
  const bool record_to_file = !output_path.empty();
  if (record_to_file) {
    wav_file.open(output_path, std::ios::binary | std::ios::trunc);
    if (!wav_file.is_open()) {
      ready.set_value(false);
      return;
    }
    WriteWavHeader(wav_file, rate, 0);
  }

  if (FAILED(client->Start())) {
    if (wav_file.is_open()) wav_file.close();
    ready.set_value(false);
    return;
  }

  sample_rate_.store(rate, std::memory_order_relaxed);
  ready.set_value(true);

  std::vector<int16_t> mono_pcm;
  uint64_t written = 0;
  float smoothed = 0.0f;

  while (running_.load(std::memory_order_relaxed)) {
    UINT32 packet_frames = 0;
    if (FAILED(capture->GetNextPacketSize(&packet_frames))) break;
    if (packet_frames == 0) {
      Sleep(10);
      continue;
    }
    while (packet_frames > 0 && running_.load(std::memory_order_relaxed)) {
      BYTE* data = nullptr;
      UINT32 frames = 0;
      DWORD flags = 0;
      hr = capture->GetBuffer(&data, &frames, &flags, nullptr, nullptr);
      if (FAILED(hr)) break;

      mono_pcm.resize(frames);
      double sum_sq = 0.0;
      float peak = 0.0f;

      if ((flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0 || data == nullptr) {
        std::fill(mono_pcm.begin(), mono_pcm.end(), static_cast<int16_t>(0));
      } else {
        for (UINT32 f = 0; f < frames; ++f) {
          float acc = 0.0f;
          for (uint16_t c = 0; c < channels; ++c) {
            const size_t idx = static_cast<size_t>(f) * channels + c;
            float sample = 0.0f;
            if (is_float && bits == 32) {
              sample = reinterpret_cast<const float*>(data)[idx];
            } else if (!is_float && bits == 16) {
              sample = static_cast<float>(
                           reinterpret_cast<const int16_t*>(data)[idx]) /
                       32768.0f;
            } else if (!is_float && bits == 32) {
              sample = static_cast<float>(
                           reinterpret_cast<const int32_t*>(data)[idx]) /
                       2147483648.0f;
            } else if (!is_float && bits == 24) {
              const uint8_t* p = data + idx * 3;
              int32_t v = (static_cast<int32_t>(p[0])) |
                          (static_cast<int32_t>(p[1]) << 8) |
                          (static_cast<int32_t>(static_cast<int8_t>(p[2])) << 16);
              sample = static_cast<float>(v) / 8388608.0f;
            }
            acc += sample;
          }
          const float mono = std::clamp(acc / static_cast<float>(channels),
                                        -1.0f, 1.0f);
          const float abs_v = std::fabs(mono);
          if (abs_v > peak) peak = abs_v;
          sum_sq += static_cast<double>(mono) * static_cast<double>(mono);
          const int32_t q = static_cast<int32_t>(std::lrintf(mono * 32767.0f));
          mono_pcm[f] = static_cast<int16_t>(std::clamp(q, -32768, 32767));
        }
      }

      capture->ReleaseBuffer(frames);

      if (frames > 0) {
        const float rms =
            static_cast<float>(std::sqrt(sum_sq / static_cast<double>(frames)));
        const float combined = std::min(1.0f, std::max(rms * 2.6f, peak * 1.15f));
        const float shaped = std::clamp(std::sqrt(combined), 0.0f, 1.0f);
        smoothed = shaped > smoothed ? (smoothed * 0.35f + shaped * 0.65f)
                                     : (smoothed * 0.78f + shaped * 0.22f);
        level_.store(smoothed, std::memory_order_relaxed);

        if (record_to_file && wav_file.is_open()) {
          const auto byte_count =
              static_cast<std::streamsize>(frames * sizeof(int16_t));
          wav_file.write(reinterpret_cast<const char*>(mono_pcm.data()),
                         byte_count);
          written += static_cast<uint64_t>(byte_count);
          data_bytes_.store(written, std::memory_order_relaxed);
        }
      }

      if (FAILED(capture->GetNextPacketSize(&packet_frames))) break;
    }
  }

  client->Stop();
  if (record_to_file && wav_file.is_open()) {
    const uint32_t clamped =
        static_cast<uint32_t>(std::min<uint64_t>(written, 0xFFFFFF00ULL));
    WriteWavHeader(wav_file, rate, clamped);
    wav_file.flush();
    wav_file.close();
  }
}
