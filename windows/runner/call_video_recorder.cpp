#include "call_video_recorder.h"

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <wincodec.h>
#include <wrl/client.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstring>
#include <deque>
#include <filesystem>
#include <fstream>
#include <thread>
#include <vector>

#include <flutter_webrtc.h>
#include <flutter_webrtc/flutter_web_r_t_c_plugin.h>

#ifndef RTC_DESKTOP_DEVICE
#error "RTC_DESKTOP_DEVICE must be defined to match libwebrtc ABI"
#endif

namespace {

using Microsoft::WRL::ComPtr;

constexpr char kYhvidMagic[8] = {'Y', 'H', 'V', 'I', 'D', '0', '0', '1'};
constexpr uint8_t kCodecJpeg = 1;
constexpr size_t kMaxPendingFrames = 4;
constexpr size_t kFileBufferBytes = 512 * 1024;

// 通过派生视图安全访问进程内 flutter_webrtc 插件的音视频轨道表（无新增成员，内存布局一致）。
class WebRtcTrackLookup : public flutter_webrtc_plugin::FlutterWebRTCBase {
 public:
  static WebRtcTrackLookup* From(flutter_webrtc_plugin::FlutterWebRTC* raw) {
    if (!raw) return nullptr;
    raw->audio_processing();
    return static_cast<WebRtcTrackLookup*>(
        static_cast<flutter_webrtc_plugin::FlutterWebRTCBase*>(raw));
  }

  libwebrtc::scoped_refptr<libwebrtc::RTCVideoTrack> FindVideoTrack(
      const std::string& id) {
    std::lock_guard<std::mutex> lk(mutex_);
    auto track = MediaTrackForId(id);
    if (!track.get()) return nullptr;
    if (track->kind().std_string() != "video") return nullptr;
    return static_cast<libwebrtc::RTCVideoTrack*>(track.get());
  }
};

void WriteU32LE(uint8_t* dst, uint32_t v) {
  dst[0] = static_cast<uint8_t>(v & 0xffu);
  dst[1] = static_cast<uint8_t>((v >> 8) & 0xffu);
  dst[2] = static_cast<uint8_t>((v >> 16) & 0xffu);
  dst[3] = static_cast<uint8_t>((v >> 24) & 0xffu);
}

void WriteU64LE(uint8_t* dst, uint64_t v) {
  dst[0] = static_cast<uint8_t>(v & 0xffu);
  dst[1] = static_cast<uint8_t>((v >> 8) & 0xffu);
  dst[2] = static_cast<uint8_t>((v >> 16) & 0xffu);
  dst[3] = static_cast<uint8_t>((v >> 24) & 0xffu);
  dst[4] = static_cast<uint8_t>((v >> 32) & 0xffu);
  dst[5] = static_cast<uint8_t>((v >> 40) & 0xffu);
  dst[6] = static_cast<uint8_t>((v >> 48) & 0xffu);
  dst[7] = static_cast<uint8_t>((v >> 56) & 0xffu);
}

// 使用 Windows 原生 WIC（SIMD 优化）将 BGRA 帧编码为高质量 JPEG，单帧 1080p 约 3~5ms。
bool EncodeBgraToJpegWic(IWICImagingFactory* factory,
                         const uint8_t* bgra,
                         uint32_t width,
                         uint32_t height,
                         float quality,
                         std::vector<uint8_t>* out_jpeg) {
  if (!factory || !bgra || width == 0 || height == 0 || !out_jpeg) return false;
  out_jpeg->clear();

  ComPtr<IStream> stream;
  if (FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) || !stream) {
    return false;
  }

  ComPtr<IWICBitmapEncoder> encoder;
  if (FAILED(factory->CreateEncoder(GUID_ContainerFormatJpeg, nullptr,
                                    &encoder)) ||
      !encoder) {
    return false;
  }
  if (FAILED(encoder->Initialize(stream.Get(), WICBitmapEncoderNoCache))) {
    return false;
  }

  ComPtr<IWICBitmapFrameEncode> frame;
  ComPtr<IPropertyBag2> props;
  if (FAILED(encoder->CreateNewFrame(&frame, &props)) || !frame) {
    return false;
  }

  if (props) {
    PROPBAG2 opt_quality{};
    opt_quality.pstrName = const_cast<LPOLESTR>(L"ImageQuality");
    VARIANT var_quality;
    VariantInit(&var_quality);
    var_quality.vt = VT_R4;
    var_quality.fltVal = quality;
    props->Write(1, &opt_quality, &var_quality);
  }

  if (FAILED(frame->Initialize(props.Get()))) return false;
  if (FAILED(frame->SetSize(width, height))) return false;

  WICPixelFormatGUID pixel_format = GUID_WICPixelFormat32bppBGRA;
  if (FAILED(frame->SetPixelFormat(&pixel_format))) return false;

  const UINT stride = width * 4;
  const UINT total_bytes = stride * height;
  if (FAILED(frame->WritePixels(height, stride, total_bytes,
                                const_cast<BYTE*>(bgra)))) {
    return false;
  }
  if (FAILED(frame->Commit())) return false;
  if (FAILED(encoder->Commit())) return false;

  HGLOBAL hmem = nullptr;
  if (FAILED(GetHGlobalFromStream(stream.Get(), &hmem)) || !hmem) {
    return false;
  }
  STATSTG stat{};
  if (FAILED(stream->Stat(&stat, STATFLAG_NONAME))) return false;
  const size_t byte_len = static_cast<size_t>(stat.cbSize.QuadPart);
  if (byte_len < 16) return false;

  const void* locked = GlobalLock(hmem);
  if (!locked) return false;
  out_jpeg->resize(byte_len);
  std::memcpy(out_jpeg->data(), locked, byte_len);
  GlobalUnlock(hmem);
  return true;
}

}  // namespace

struct CallVideoRecorderManager::TrackSession
    : public libwebrtc::RTCVideoRenderer<
          libwebrtc::scoped_refptr<libwebrtc::RTCVideoFrame>> {
  struct QueuedFrame {
    uint64_t pts_ms = 0;
    libwebrtc::scoped_refptr<libwebrtc::RTCVideoFrame> frame;
  };

  libwebrtc::scoped_refptr<libwebrtc::RTCVideoTrack> video_track;
  std::wstring file_path;
  uint64_t base_pts_ms = 0;
  uint64_t min_interval_ms = 14;
  std::chrono::steady_clock::time_point started_at;

  std::atomic<bool> running{false};
  std::atomic<uint64_t> frame_count{0};
  std::atomic<uint64_t> last_ms{0};
  std::atomic<uint32_t> width{0};
  std::atomic<uint32_t> height{0};

  std::mutex queue_mutex;
  std::condition_variable queue_cv;
  std::deque<QueuedFrame> queue;
  uint64_t last_accepted_ms = 0;
  bool has_accepted = false;

  std::thread worker;

  // 在 WebRTC 采集/解码线程上执行：严禁编码与磁盘 I/O，仅零阻塞入队（队满丢旧），确保零卡顿。
  void OnFrame(
      libwebrtc::scoped_refptr<libwebrtc::RTCVideoFrame> frame) override {
    if (!running.load(std::memory_order_acquire) || !frame.get()) return;
    const auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
                             std::chrono::steady_clock::now() - started_at)
                             .count();
    const uint64_t pts_ms =
        base_pts_ms + static_cast<uint64_t>(elapsed < 0 ? 0 : elapsed);

    auto copied = frame->Copy();
    if (!copied.get()) return;

    {
      std::lock_guard<std::mutex> lk(queue_mutex);
      if (has_accepted && pts_ms < last_accepted_ms + min_interval_ms) {
        return;
      }
      has_accepted = true;
      last_accepted_ms = pts_ms;
      if (queue.size() >= kMaxPendingFrames) {
        queue.pop_front();
      }
      queue.push_back(QueuedFrame{pts_ms, std::move(copied)});
    }
    queue_cv.notify_one();
  }

  void RunWorker() {
    // 降低编码写入线程优先级，确保屏幕共享、摄像头与 RTMP 推流线程始终优先获得 CPU。
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);

    const HRESULT com_hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const bool com_owned = SUCCEEDED(com_hr);

    ComPtr<IWICImagingFactory> wic_factory;
    CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
                     IID_PPV_ARGS(&wic_factory));

    std::vector<char> io_buf(kFileBufferBytes);
    std::ofstream out(std::filesystem::path(file_path),
                      std::ios::binary | std::ios::trunc);
    if (!out.is_open()) {
      if (com_owned) CoUninitialize();
      return;
    }
    out.rdbuf()->pubsetbuf(io_buf.data(),
                           static_cast<std::streamsize>(io_buf.size()));
    out.write(kYhvidMagic, sizeof(kYhvidMagic));

    std::vector<uint8_t> bgra_buf;
    std::vector<uint8_t> jpeg_buf;
    jpeg_buf.reserve(256 * 1024);

    while (true) {
      QueuedFrame item;
      {
        std::unique_lock<std::mutex> lk(queue_mutex);
        queue_cv.wait(lk, [this]() {
          return !queue.empty() || !running.load(std::memory_order_acquire);
        });
        if (queue.empty()) {
          if (!running.load(std::memory_order_acquire)) break;
          continue;
        }
        item = std::move(queue.front());
        queue.pop_front();
      }

      if (!item.frame.get() || !wic_factory) continue;
      const int fw = item.frame->width();
      const int fh = item.frame->height();
      if (fw < 16 || fh < 16 || fw > 7680 || fh > 4320) continue;

      const uint32_t uw = static_cast<uint32_t>(fw);
      const uint32_t uh = static_cast<uint32_t>(fh);
      const size_t needed = static_cast<size_t>(uw) * static_cast<size_t>(uh) * 4;
      if (bgra_buf.size() < needed) {
        bgra_buf.resize(needed);
      }

      if (item.frame->ConvertToARGB(libwebrtc::RTCVideoFrame::Type::kBGRA,
                                    bgra_buf.data(), fw * 4, fw, fh) != 0) {
        continue;
      }

      if (!EncodeBgraToJpegWic(wic_factory.Get(), bgra_buf.data(), uw, uh,
                               0.88f, &jpeg_buf) ||
          jpeg_buf.empty()) {
        continue;
      }

      uint8_t hdr[21];
      WriteU64LE(hdr + 0, item.pts_ms);
      WriteU32LE(hdr + 8, uw);
      WriteU32LE(hdr + 12, uh);
      hdr[16] = kCodecJpeg;
      WriteU32LE(hdr + 17, static_cast<uint32_t>(jpeg_buf.size()));

      out.write(reinterpret_cast<const char*>(hdr), sizeof(hdr));
      out.write(reinterpret_cast<const char*>(jpeg_buf.data()),
                static_cast<std::streamsize>(jpeg_buf.size()));
      if (!out.good()) break;

      width.store(uw, std::memory_order_relaxed);
      height.store(uh, std::memory_order_relaxed);
      uint64_t prev_ms = last_ms.load(std::memory_order_relaxed);
      while (item.pts_ms > prev_ms &&
             !last_ms.compare_exchange_weak(prev_ms, item.pts_ms,
                                            std::memory_order_relaxed)) {
      }
      frame_count.fetch_add(1, std::memory_order_relaxed);
    }

    out.flush();
    out.close();
    wic_factory.Reset();
    if (com_owned) CoUninitialize();
  }
};

CallVideoRecorderManager::CallVideoRecorderManager() = default;

CallVideoRecorderManager::~CallVideoRecorderManager() { StopAll(); }

bool CallVideoRecorderManager::StartTrack(const std::string& track_key,
                                          const std::string& media_track_id,
                                          const std::wstring& file_path,
                                          uint64_t base_pts_ms,
                                          int target_fps) {
  if (track_key.empty() || media_track_id.empty() || file_path.empty()) {
    return false;
  }
  auto* accessor =
      WebRtcTrackLookup::From(FlutterWebRTCPluginSharedInstance());
  if (!accessor) return false;

  auto video_track = accessor->FindVideoTrack(media_track_id);
  if (!video_track.get()) return false;

  // 若已有同名轨道先安全停止。
  StopTrack(track_key);

  auto session = std::make_unique<TrackSession>();
  session->video_track = video_track;
  session->file_path = file_path;
  session->base_pts_ms = base_pts_ms;
  session->last_ms.store(base_pts_ms, std::memory_order_relaxed);
  const int clamped_fps = std::clamp(target_fps, 15, 60);
  // 留 2ms 抖动余量，保证 60fps 源流不会因 16.6ms 采样边界抖动误丢帧。
  session->min_interval_ms =
      static_cast<uint64_t>(std::max(1, (1000 / clamped_fps) - 2));
  session->started_at = std::chrono::steady_clock::now();
  session->running.store(true, std::memory_order_release);

  TrackSession* raw_session = session.get();
  session->worker = std::thread([raw_session]() { raw_session->RunWorker(); });
  video_track->AddRenderer(raw_session);

  std::lock_guard<std::mutex> lk(mutex_);
  tracks_[track_key] = std::move(session);
  return true;
}

NativeVideoTrackStats CallVideoRecorderManager::StopTrack(
    const std::string& track_key) {
  NativeVideoTrackStats stats;
  std::unique_ptr<TrackSession> session;
  {
    std::lock_guard<std::mutex> lk(mutex_);
    auto it = tracks_.find(track_key);
    if (it == tracks_.end()) return stats;
    session = std::move(it->second);
    tracks_.erase(it);
  }
  if (!session) return stats;

  session->running.store(false, std::memory_order_release);
  if (session->video_track.get()) {
    session->video_track->RemoveRenderer(session.get());
  }
  session->queue_cv.notify_all();
  if (session->worker.joinable()) {
    session->worker.join();
  }
  session->video_track = nullptr;

  stats.ok = true;
  stats.frame_count = session->frame_count.load(std::memory_order_relaxed);
  stats.last_ms = session->last_ms.load(std::memory_order_relaxed);
  stats.width = session->width.load(std::memory_order_relaxed);
  stats.height = session->height.load(std::memory_order_relaxed);
  return stats;
}

void CallVideoRecorderManager::StopAll() {
  std::unordered_map<std::string, std::unique_ptr<TrackSession>> pending;
  {
    std::lock_guard<std::mutex> lk(mutex_);
    pending.swap(tracks_);
  }
  for (auto& kv : pending) {
    auto& session = kv.second;
    if (!session) continue;
    session->running.store(false, std::memory_order_release);
    if (session->video_track.get()) {
      session->video_track->RemoveRenderer(session.get());
    }
    session->queue_cv.notify_all();
    if (session->worker.joinable()) {
      session->worker.join();
    }
    session->video_track = nullptr;
  }
}
