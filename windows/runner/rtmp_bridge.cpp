#include "rtmp_bridge.h"

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstring>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include <flutter_webrtc.h>
#include <flutter_webrtc/flutter_web_r_t_c_plugin.h>

#ifndef RTC_DESKTOP_DEVICE
#error "RTC_DESKTOP_DEVICE must be defined to match libwebrtc RTCPeerConnectionFactory vtable ABI"
#endif

#include "rtmp_video_decoder.h"

namespace {

// 通过派生视图访问同一进程内 flutter_webrtc 插件的受保护工厂与本地轨道表（无新增成员，布局完全一致）。
class WebRtcBridgeAccessor : public flutter_webrtc_plugin::FlutterWebRTCBase {
 public:
  static WebRtcBridgeAccessor* From(flutter_webrtc_plugin::FlutterWebRTC* raw) {
    if (!raw) return nullptr;
    // 调用虚函数 audio_processing() 确保底层 PeerConnectionFactory 已完成初始化。
    raw->audio_processing();
    return static_cast<WebRtcBridgeAccessor*>(
        static_cast<flutter_webrtc_plugin::FlutterWebRTCBase*>(raw));
  }

  libwebrtc::scoped_refptr<libwebrtc::RTCPeerConnectionFactory> factory() {
    return factory_;
  }

  void RegisterStreamAndTracks(
      const std::string& stream_id,
      libwebrtc::scoped_refptr<libwebrtc::RTCMediaStream> stream,
      const std::string& video_track_id,
      libwebrtc::scoped_refptr<libwebrtc::RTCVideoTrack> video_track,
      libwebrtc::scoped_refptr<libwebrtc::RTCVideoSource> video_source,
      const std::string& audio_track_id,
      libwebrtc::scoped_refptr<libwebrtc::RTCAudioTrack> audio_track) {
    std::lock_guard<std::mutex> lk(mutex_);
    local_streams_[stream_id] = stream;
    if (!video_track_id.empty() && video_track.get()) {
      local_tracks_[video_track_id] = video_track;
      if (video_source.get()) {
        video_sources_[video_track_id] = {video_source, {}};
      }
    }
    if (!audio_track_id.empty() && audio_track.get()) {
      local_tracks_[audio_track_id] = audio_track;
    }
  }

  void UnregisterStreamAndTracks(const std::string& stream_id,
                                 const std::string& video_track_id,
                                 const std::string& audio_track_id) {
    std::lock_guard<std::mutex> lk(mutex_);
    if (!video_track_id.empty()) {
      video_sources_.erase(video_track_id);
      local_tracks_.erase(video_track_id);
    }
    if (!audio_track_id.empty()) {
      local_tracks_.erase(audio_track_id);
    }
    if (!stream_id.empty()) {
      local_streams_.erase(stream_id);
    }
  }
};

struct EncodedVideoUnit {
  uint8_t codec_kind = 3;
  uint32_t hint_w = 0;
  uint32_t hint_h = 0;
  bool keyframe = false;
  std::vector<uint8_t> annex_b;
};

bool RecvExact(SOCKET sock, void* buf, size_t len,
               const std::atomic<bool>& running) {
  auto* p = static_cast<char*>(buf);
  size_t got = 0;
  while (got < len) {
    if (!running.load(std::memory_order_acquire)) return false;
    const int n = recv(sock, p + got, static_cast<int>(len - got), 0);
    if (n > 0) {
      got += static_cast<size_t>(n);
      continue;
    }
    if (n == SOCKET_ERROR && WSAGetLastError() == WSAETIMEDOUT) {
      continue;
    }
    return false;
  }
  return true;
}

uint32_t ReadU32LE(const uint8_t* p) {
  return static_cast<uint32_t>(p[0]) |
         (static_cast<uint32_t>(p[1]) << 8) |
         (static_cast<uint32_t>(p[2]) << 16) |
         (static_cast<uint32_t>(p[3]) << 24);
}

SOCKET ConnectLoopbackChannel(uint16_t port, const std::string& hello_line,
                              int rcvbuf_bytes) {
  SOCKET sock = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (sock == INVALID_SOCKET) return INVALID_SOCKET;

  sockaddr_in addr{};
  addr.sin_family = AF_INET;
  addr.sin_port = htons(port);
  inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr);

  const int nodelay = 1;
  const DWORD rcv_timeout_ms = 500;
  setsockopt(sock, IPPROTO_TCP, TCP_NODELAY,
             reinterpret_cast<const char*>(&nodelay), sizeof(nodelay));
  setsockopt(sock, SOL_SOCKET, SO_RCVBUF,
             reinterpret_cast<const char*>(&rcvbuf_bytes), sizeof(rcvbuf_bytes));
  setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO,
             reinterpret_cast<const char*>(&rcv_timeout_ms),
             sizeof(rcv_timeout_ms));

  if (connect(sock, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) {
    closesocket(sock);
    return INVALID_SOCKET;
  }
  send(sock, hello_line.data(), static_cast<int>(hello_line.size()), 0);
  return sock;
}

}  // namespace

struct RtmpBridgeManager::Impl {
  std::atomic<bool> running{true};
  bool wsa_started = false;

  std::string stream_id;
  std::string video_track_id;
  std::string audio_track_id;

  libwebrtc::scoped_refptr<libwebrtc::RTCVideoSource> video_source;
  libwebrtc::scoped_refptr<libwebrtc::RTCAudioSource> audio_source;

  std::atomic<SOCKET> audio_sock{INVALID_SOCKET};
  std::atomic<SOCKET> video_sock{INVALID_SOCKET};

  std::mutex video_mutex;
  std::condition_variable video_cv;
  std::deque<EncodedVideoUnit> video_queue;

  std::thread audio_thread;
  std::thread video_net_thread;
  std::thread video_decode_thread;

  void RunAudioLoop(uint16_t port, std::string chat_id) {
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL);
    SOCKET sock =
        ConnectLoopbackChannel(port, chat_id + " audio\n", 1024 * 1024);
    if (sock == INVALID_SOCKET) return;
    if (!running.load(std::memory_order_acquire)) {
      closesocket(sock);
      return;
    }
    audio_sock.store(sock, std::memory_order_release);

    constexpr size_t kFrameSamples = 480 * 2;  // 10ms @ 48kHz stereo
    std::vector<int16_t> accum;
    accum.reserve(kFrameSamples * 8);

    uint8_t hdr[14];
    std::vector<uint8_t> body;
    while (running.load(std::memory_order_acquire)) {
      if (!RecvExact(sock, hdr, sizeof(hdr), running)) break;
      if (hdr[0] != 0x59) break;
      const uint8_t kind = hdr[1];
      const uint32_t sample_rate = ReadU32LE(hdr + 2);
      const uint32_t channels = ReadU32LE(hdr + 6);
      const uint32_t len = ReadU32LE(hdr + 10);
      if (len == 0 || len > 16 * 1024 * 1024) break;
      body.resize(len);
      if (!RecvExact(sock, body.data(), len, running)) break;

      if (kind != 2 || !audio_source.get()) continue;
      const size_t n_samples = len / 2;
      const auto* pcm = reinterpret_cast<const int16_t*>(body.data());
      if (channels == 1) {
        for (size_t i = 0; i < n_samples; ++i) {
          accum.push_back(pcm[i]);
          accum.push_back(pcm[i]);
        }
      } else if (channels == 2 || channels == 0) {
        accum.insert(accum.end(), pcm, pcm + n_samples);
      } else {
        const size_t frames = n_samples / channels;
        for (size_t i = 0; i < frames; ++i) {
          accum.push_back(pcm[i * channels]);
          accum.push_back(pcm[i * channels + 1]);
        }
      }

      const int sr = (sample_rate >= 8000 && sample_rate <= 96000)
                         ? static_cast<int>(sample_rate)
                         : 48000;
      const size_t frames_per_10ms = static_cast<size_t>(sr / 100);
      const size_t samples_per_10ms = frames_per_10ms * 2;
      size_t consumed = 0;
      while (accum.size() - consumed >= samples_per_10ms &&
             running.load(std::memory_order_acquire)) {
        audio_source->CaptureFrame(accum.data() + consumed, 16, sr, 2,
                                   frames_per_10ms);
        consumed += samples_per_10ms;
      }
      if (consumed > 0) {
        accum.erase(accum.begin(),
                    accum.begin() + static_cast<ptrdiff_t>(consumed));
      }
      // 防止极端阻塞时堆积超过 200ms 延迟
      if (accum.size() > samples_per_10ms * 20) {
        accum.erase(accum.begin(),
                    accum.end() - static_cast<ptrdiff_t>(samples_per_10ms * 4));
      }
    }

    const SOCKET s = audio_sock.exchange(INVALID_SOCKET);
    if (s != INVALID_SOCKET) {
      closesocket(s);
    }
  }

  void RunVideoNetLoop(uint16_t port, std::string chat_id) {
    SOCKET sock =
        ConnectLoopbackChannel(port, chat_id + " video\n", 8 * 1024 * 1024);
    if (sock == INVALID_SOCKET) return;
    if (!running.load(std::memory_order_acquire)) {
      closesocket(sock);
      return;
    }
    video_sock.store(sock, std::memory_order_release);

    uint8_t hdr[14];
    std::vector<uint8_t> body;
    bool need_keyframe = false;
    while (running.load(std::memory_order_acquire)) {
      if (!RecvExact(sock, hdr, sizeof(hdr), running)) break;
      if (hdr[0] != 0x59) break;
      const uint8_t kind = hdr[1];
      const uint32_t a = ReadU32LE(hdr + 2);
      const uint32_t b = ReadU32LE(hdr + 6);
      const uint32_t len = ReadU32LE(hdr + 10);
      if (len == 0 || len > 64 * 1024 * 1024) break;
      body.resize(len);
      if (!RecvExact(sock, body.data(), len, running)) break;

      if (kind == 3 || kind == 4) {
        EncodedVideoUnit unit;
        unit.codec_kind = kind;
        unit.hint_w = a;
        unit.keyframe = (b & 0x80000000u) != 0;
        unit.hint_h = b & 0x7fffffffu;
        unit.annex_b.swap(body);
        if (need_keyframe && !unit.keyframe) {
          continue;
        }
        {
          std::lock_guard<std::mutex> lk(video_mutex);
          if (unit.keyframe) {
            need_keyframe = false;
            if (video_queue.size() > 24) {
              video_queue.clear();
            }
          } else if (video_queue.size() >= 90) {
            // 防止无关键帧长时间积压导致内存持续增长
            video_queue.clear();
            need_keyframe = true;
            continue;
          }
          video_queue.push_back(std::move(unit));
        }
        video_cv.notify_one();
      }
    }

    const SOCKET s = video_sock.exchange(INVALID_SOCKET);
    if (s != INVALID_SOCKET) {
      closesocket(s);
    }
    video_cv.notify_all();
  }

  void RunVideoDecodeLoop() {
    rtmp_detail::MfVideoDecoder decoder;
    rtmp_detail::I420Frame frame;

    while (running.load(std::memory_order_acquire)) {
      EncodedVideoUnit unit;
      {
        std::unique_lock<std::mutex> lk(video_mutex);
        video_cv.wait(lk, [&]() {
          return !running.load(std::memory_order_acquire) ||
                 !video_queue.empty();
        });
        if (!running.load(std::memory_order_acquire)) break;
        unit = std::move(video_queue.front());
        video_queue.pop_front();
      }

      if (!video_source.get()) continue;
      if (decoder.Decode(unit.codec_kind, unit.annex_b.data(),
                         unit.annex_b.size(), unit.hint_w, unit.hint_h,
                         unit.keyframe, &frame) &&
          frame.width >= 2 && frame.height >= 2) {
        const int w = static_cast<int>(frame.width);
        const int h = static_cast<int>(frame.height);
        auto rtc_frame = libwebrtc::RTCVideoFrame::Create(
            w, h, frame.y.data(), w, frame.u.data(), w / 2, frame.v.data(),
            w / 2);
        if (rtc_frame.get()) {
          video_source->OnCapturedFrame(rtc_frame);
        }
      }
    }
  }
};

RtmpBridgeManager::~RtmpBridgeManager() { Stop(); }

RtmpDirectStreamInfo RtmpBridgeManager::Start(uint16_t port,
                                              const std::string& chat_id,
                                              bool want_video, bool want_audio,
                                              bool /*silent_local*/) {
  Stop();
  RtmpDirectStreamInfo info;
  if (port == 0 || chat_id.empty() || (!want_video && !want_audio)) {
    return info;
  }

  auto* shared = FlutterWebRTCPluginSharedInstance();
  auto* accessor = WebRtcBridgeAccessor::From(shared);
  if (!accessor) return info;
  auto factory = accessor->factory();
  if (!factory.get()) return info;

  auto* impl = new Impl();
  WSADATA wsa{};
  if (WSAStartup(MAKEWORD(2, 2), &wsa) == 0) {
    impl->wsa_started = true;
  }

  const std::string suffix =
      std::to_string(GetTickCount64()) + "_" + std::to_string(port);
  impl->stream_id = "rtmp_stream_" + suffix;
  auto stream = factory->CreateStream(impl->stream_id.c_str());
  if (!stream.get()) {
    delete impl;
    return info;
  }

  libwebrtc::scoped_refptr<libwebrtc::RTCVideoTrack> v_track;
  libwebrtc::scoped_refptr<libwebrtc::RTCAudioTrack> a_track;

  if (want_video) {
    impl->video_track_id = "rtmp_video_" + suffix;
    impl->video_source =
        factory->CreateCustomVideoSource("rtmp_video", nullptr);
    if (impl->video_source.get()) {
      v_track = factory->CreateVideoTrack(impl->video_source,
                                          impl->video_track_id.c_str());
      if (v_track.get()) {
        stream->AddTrack(v_track);
      } else {
        impl->video_track_id.clear();
        impl->video_source = nullptr;
      }
    } else {
      impl->video_track_id.clear();
    }
  }

  if (want_audio) {
    impl->audio_track_id = "rtmp_audio_" + suffix;
    libwebrtc::RTCAudioOptions opts;
    opts.echo_cancellation = false;
    opts.auto_gain_control = false;
    opts.noise_suppression = false;
    opts.highpass_filter = false;
    impl->audio_source = factory->CreateAudioSource(
        "rtmp_audio", libwebrtc::RTCAudioSource::SourceType::kCustom, opts);
    if (impl->audio_source.get()) {
      a_track = factory->CreateAudioTrack(impl->audio_source,
                                          impl->audio_track_id.c_str());
      if (a_track.get()) {
        stream->AddTrack(a_track);
      } else {
        impl->audio_track_id.clear();
        impl->audio_source = nullptr;
      }
    } else {
      impl->audio_track_id.clear();
    }
  }

  if (impl->video_track_id.empty() && impl->audio_track_id.empty()) {
    if (impl->wsa_started) WSACleanup();
    delete impl;
    return info;
  }

  accessor->RegisterStreamAndTracks(impl->stream_id, stream,
                                    impl->video_track_id, v_track,
                                    impl->video_source, impl->audio_track_id,
                                    a_track);

  if (!impl->audio_track_id.empty()) {
    impl->audio_thread =
        std::thread(&Impl::RunAudioLoop, impl, port, chat_id);
  }
  if (!impl->video_track_id.empty()) {
    impl->video_decode_thread = std::thread(&Impl::RunVideoDecodeLoop, impl);
    impl->video_net_thread =
        std::thread(&Impl::RunVideoNetLoop, impl, port, chat_id);
  }

  {
    std::lock_guard<std::mutex> lk(mutex_);
    impl_ = impl;
  }

  info.ok = true;
  info.stream_id = impl->stream_id;
  info.video_track_id = impl->video_track_id;
  info.audio_track_id = impl->audio_track_id;
  return info;
}

void RtmpBridgeManager::Stop() {
  Impl* impl = nullptr;
  {
    std::lock_guard<std::mutex> lk(mutex_);
    impl = impl_;
    impl_ = nullptr;
  }
  if (!impl) return;

  impl->running.store(false, std::memory_order_release);
  if (const SOCKET s = impl->audio_sock.exchange(INVALID_SOCKET);
      s != INVALID_SOCKET) {
    shutdown(s, SD_BOTH);
    closesocket(s);
  }
  if (const SOCKET s = impl->video_sock.exchange(INVALID_SOCKET);
      s != INVALID_SOCKET) {
    shutdown(s, SD_BOTH);
    closesocket(s);
  }
  impl->video_cv.notify_all();

  if (impl->audio_thread.joinable()) impl->audio_thread.join();
  if (impl->video_net_thread.joinable()) impl->video_net_thread.join();
  if (impl->video_decode_thread.joinable()) impl->video_decode_thread.join();

  if (auto* accessor =
          WebRtcBridgeAccessor::From(FlutterWebRTCPluginSharedInstance())) {
    accessor->UnregisterStreamAndTracks(impl->stream_id, impl->video_track_id,
                                        impl->audio_track_id);
  }

  impl->video_source = nullptr;
  impl->audio_source = nullptr;
  if (impl->wsa_started) {
    WSACleanup();
  }
  delete impl;
}
