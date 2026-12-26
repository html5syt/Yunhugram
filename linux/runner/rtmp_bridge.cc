#include "rtmp_bridge.h"

#include "call_video_recorder.h"

#include <arpa/inet.h>
#include <dlfcn.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <sys/socket.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <cstring>
#include <deque>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include <flutter_webrtc.h>
#include <flutter_webrtc/flutter_web_r_t_c_plugin.h>

#ifndef RTC_DESKTOP_DEVICE
#error "RTC_DESKTOP_DEVICE must be defined to match libwebrtc RTCPeerConnectionFactory vtable ABI"
#endif

#ifdef YHG_HAVE_LIBAVCODEC
extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/frame.h>
#include <libavutil/pixfmt.h>
}
#endif

namespace {

class WebRtcBridgeAccessor : public flutter_webrtc_plugin::FlutterWebRTCBase {
 public:
  static WebRtcBridgeAccessor* From(flutter_webrtc_plugin::FlutterWebRTC* raw) {
    if (!raw) return nullptr;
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
      const std::string& audio_track_id,
      libwebrtc::scoped_refptr<libwebrtc::RTCAudioTrack> audio_track) {
    std::lock_guard<std::mutex> lk(mutex_);
    local_streams_[stream_id] = stream;
    if (!video_track_id.empty() && video_track.get()) {
      local_tracks_[video_track_id] = video_track;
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

struct I420Frame {
  uint32_t width = 0;
  uint32_t height = 0;
  std::vector<uint8_t> y;
  std::vector<uint8_t> u;
  std::vector<uint8_t> v;
};

struct EncodedVideoUnit {
  uint8_t codec_kind = 3;
  uint32_t hint_w = 0;
  uint32_t hint_h = 0;
  bool keyframe = false;
  std::vector<uint8_t> annex_b;
};

#ifndef YHG_HAVE_LIBAVCODEC
struct AvPacketView {
  void* buf;
  int64_t pts;
  int64_t dts;
  uint8_t* data;
  int size;
};

struct AvFrameView {
  uint8_t* data[8];
  int linesize[8];
  uint8_t** extended_data;
  int width;
  int height;
  int nb_samples;
  int format;
};
#endif

// Linux 端优先使用编译期链接或运行时动态加载的 libavcodec 解码 H.264 / HEVC 为 I420。
class LinuxVideoDecoder {
 public:
  LinuxVideoDecoder() = default;
  ~LinuxVideoDecoder() { Reset(); }

  bool Decode(uint8_t codec_kind, const uint8_t* data, size_t len,
              I420Frame* out) {
    if (!data || len == 0 || !out) return false;
    if (!EnsureLoaded()) return false;
    if (codec_kind != active_codec_ || !ctx_) {
      if (!OpenCodec(codec_kind)) return false;
    }
    return DecodeUnit(data, len, out);
  }

  void Reset() {
#ifdef YHG_HAVE_LIBAVCODEC
    if (frame_) {
      av_frame_free(&frame_);
      frame_ = nullptr;
    }
    if (pkt_) {
      av_packet_free(&pkt_);
      pkt_ = nullptr;
    }
    if (ctx_) {
      avcodec_free_context(&ctx_);
      ctx_ = nullptr;
    }
#else
    if (frame_ && fn_frame_free_) {
      fn_frame_free_(&frame_);
      frame_ = nullptr;
    }
    if (pkt_ && fn_packet_free_) {
      fn_packet_free_(&pkt_);
      pkt_ = nullptr;
    }
    if (ctx_ && fn_free_context_) {
      fn_free_context_(&ctx_);
      ctx_ = nullptr;
    }
#endif
    active_codec_ = 0;
  }

 private:
  static bool ExtractYuv(const uint8_t* const data[8], const int linesize[8],
                         int w, int h, int fmt, I420Frame* out) {
    const uint32_t ew = static_cast<uint32_t>(w) & ~1u;
    const uint32_t eh = static_cast<uint32_t>(h) & ~1u;
    if (ew < 2 || eh < 2 || !data[0] || !data[1]) return false;

    const size_t y_size = static_cast<size_t>(ew) * eh;
    const size_t uv_w = ew / 2;
    const size_t uv_h = eh / 2;
    const size_t uv_size = uv_w * uv_h;
    out->width = ew;
    out->height = eh;
    out->y.resize(y_size);
    out->u.resize(uv_size);
    out->v.resize(uv_size);

    for (uint32_t row = 0; row < eh; ++row) {
      std::memcpy(out->y.data() + static_cast<size_t>(row) * ew,
                  data[0] + static_cast<size_t>(row) * linesize[0], ew);
    }

    // AV_PIX_FMT_YUV420P (0) / AV_PIX_FMT_YUVJ420P (12)
    if ((fmt == 0 || fmt == 12) && data[2]) {
      for (size_t row = 0; row < uv_h; ++row) {
        std::memcpy(out->u.data() + row * uv_w,
                    data[1] + row * static_cast<size_t>(linesize[1]), uv_w);
        std::memcpy(out->v.data() + row * uv_w,
                    data[2] + row * static_cast<size_t>(linesize[2]), uv_w);
      }
      return true;
    }

    // AV_PIX_FMT_NV12 (23)
    if (fmt == 23) {
      for (size_t row = 0; row < uv_h; ++row) {
        const uint8_t* src = data[1] + row * static_cast<size_t>(linesize[1]);
        uint8_t* dst_u = out->u.data() + row * uv_w;
        uint8_t* dst_v = out->v.data() + row * uv_w;
        for (size_t x = 0; x < uv_w; ++x) {
          dst_u[x] = src[x * 2];
          dst_v[x] = src[x * 2 + 1];
        }
      }
      return true;
    }
    return false;
  }

  bool EnsureLoaded() {
#ifdef YHG_HAVE_LIBAVCODEC
    return true;
#else
    if (load_attempted_) return loaded_;
    load_attempted_ = true;
    const char* avcodec_names[] = {"libavcodec.so.61", "libavcodec.so.60",
                                   "libavcodec.so.59", "libavcodec.so.58",
                                   "libavcodec.so"};
    const char* avutil_names[] = {"libavutil.so.59", "libavutil.so.58",
                                  "libavutil.so.57", "libavutil.so.56",
                                  "libavutil.so"};
    for (const char* name : avcodec_names) {
      avcodec_lib_ = dlopen(name, RTLD_LAZY | RTLD_LOCAL);
      if (avcodec_lib_) break;
    }
    for (const char* name : avutil_names) {
      avutil_lib_ = dlopen(name, RTLD_LAZY | RTLD_LOCAL);
      if (avutil_lib_) break;
    }
    if (!avcodec_lib_ || !avutil_lib_) return false;

    fn_find_decoder_by_name_ = reinterpret_cast<FindByNameFn>(
        dlsym(avcodec_lib_, "avcodec_find_decoder_by_name"));
    fn_alloc_context3_ = reinterpret_cast<AllocCtxFn>(
        dlsym(avcodec_lib_, "avcodec_alloc_context3"));
    fn_open2_ = reinterpret_cast<Open2Fn>(dlsym(avcodec_lib_, "avcodec_open2"));
    fn_send_packet_ = reinterpret_cast<SendPktFn>(
        dlsym(avcodec_lib_, "avcodec_send_packet"));
    fn_receive_frame_ = reinterpret_cast<RecvFrameFn>(
        dlsym(avcodec_lib_, "avcodec_receive_frame"));
    fn_free_context_ = reinterpret_cast<FreeCtxFn>(
        dlsym(avcodec_lib_, "avcodec_free_context"));
    fn_packet_alloc_ = reinterpret_cast<PktAllocFn>(
        dlsym(avcodec_lib_, "av_packet_alloc"));
    fn_new_packet_ =
        reinterpret_cast<NewPktFn>(dlsym(avcodec_lib_, "av_new_packet"));
    fn_packet_unref_ = reinterpret_cast<PktUnrefFn>(
        dlsym(avcodec_lib_, "av_packet_unref"));
    fn_packet_free_ =
        reinterpret_cast<PktFreeFn>(dlsym(avcodec_lib_, "av_packet_free"));

    fn_frame_alloc_ =
        reinterpret_cast<FrameAllocFn>(dlsym(avutil_lib_, "av_frame_alloc"));
    fn_frame_unref_ =
        reinterpret_cast<FrameUnrefFn>(dlsym(avutil_lib_, "av_frame_unref"));
    fn_frame_free_ =
        reinterpret_cast<FrameFreeFn>(dlsym(avutil_lib_, "av_frame_free"));

    loaded_ = fn_find_decoder_by_name_ && fn_alloc_context3_ && fn_open2_ &&
              fn_send_packet_ && fn_receive_frame_ && fn_free_context_ &&
              fn_packet_alloc_ && fn_new_packet_ && fn_packet_unref_ &&
              fn_packet_free_ && fn_frame_alloc_ && fn_frame_unref_ &&
              fn_frame_free_;
    return loaded_;
#endif
  }

  bool OpenCodec(uint8_t codec_kind) {
    Reset();
    const char* name = (codec_kind == 4) ? "hevc" : "h264";
#ifdef YHG_HAVE_LIBAVCODEC
    const AVCodec* codec = avcodec_find_decoder_by_name(name);
    if (!codec) return false;
    ctx_ = avcodec_alloc_context3(codec);
    if (!ctx_) return false;
    ctx_->thread_count = 2;
    if (avcodec_open2(ctx_, codec, nullptr) < 0) {
      Reset();
      return false;
    }
    pkt_ = av_packet_alloc();
    frame_ = av_frame_alloc();
    if (!pkt_ || !frame_) {
      Reset();
      return false;
    }
#else
    const void* codec = fn_find_decoder_by_name_(name);
    if (!codec) return false;
    ctx_ = fn_alloc_context3_(codec);
    if (!ctx_) return false;
    if (fn_open2_(ctx_, codec, nullptr) < 0) {
      Reset();
      return false;
    }
    pkt_ = fn_packet_alloc_();
    frame_ = fn_frame_alloc_();
    if (!pkt_ || !frame_) {
      Reset();
      return false;
    }
#endif
    active_codec_ = codec_kind;
    return true;
  }

  bool DecodeUnit(const uint8_t* data, size_t len, I420Frame* out) {
#ifdef YHG_HAVE_LIBAVCODEC
    av_packet_unref(pkt_);
    if (av_new_packet(pkt_, static_cast<int>(len)) < 0) return false;
    std::memcpy(pkt_->data, data, len);
    if (avcodec_send_packet(ctx_, pkt_) < 0) return false;
    bool got = false;
    while (avcodec_receive_frame(ctx_, frame_) == 0) {
      got = ExtractYuv(frame_->data, frame_->linesize, frame_->width,
                       frame_->height, frame_->format, out);
      av_frame_unref(frame_);
    }
    return got;
#else
    fn_packet_unref_(pkt_);
    if (fn_new_packet_(pkt_, static_cast<int>(len)) < 0) return false;
    auto* pv = reinterpret_cast<AvPacketView*>(pkt_);
    if (!pv->data) return false;
    std::memcpy(pv->data, data, len);
    if (fn_send_packet_(ctx_, pkt_) < 0) return false;
    bool got = false;
    while (fn_receive_frame_(ctx_, frame_) == 0) {
      auto* fv = reinterpret_cast<AvFrameView*>(frame_);
      got = ExtractYuv(fv->data, fv->linesize, fv->width, fv->height,
                       fv->format, out);
      fn_frame_unref_(frame_);
    }
    return got;
#endif
  }

  uint8_t active_codec_ = 0;
#ifdef YHG_HAVE_LIBAVCODEC
  AVCodecContext* ctx_ = nullptr;
  AVPacket* pkt_ = nullptr;
  AVFrame* frame_ = nullptr;
#else
  using FindByNameFn = const void* (*)(const char*);
  using AllocCtxFn = void* (*)(const void*);
  using Open2Fn = int (*)(void*, const void*, void**);
  using SendPktFn = int (*)(void*, const void*);
  using RecvFrameFn = int (*)(void*, void*);
  using FreeCtxFn = void (*)(void**);
  using PktAllocFn = void* (*)();
  using NewPktFn = int (*)(void*, int);
  using PktUnrefFn = void (*)(void*);
  using PktFreeFn = void (*)(void**);
  using FrameAllocFn = void* (*)();
  using FrameUnrefFn = void (*)(void*);
  using FrameFreeFn = void (*)(void**);

  bool load_attempted_ = false;
  bool loaded_ = false;
  void* avcodec_lib_ = nullptr;
  void* avutil_lib_ = nullptr;
  FindByNameFn fn_find_decoder_by_name_ = nullptr;
  AllocCtxFn fn_alloc_context3_ = nullptr;
  Open2Fn fn_open2_ = nullptr;
  SendPktFn fn_send_packet_ = nullptr;
  RecvFrameFn fn_receive_frame_ = nullptr;
  FreeCtxFn fn_free_context_ = nullptr;
  PktAllocFn fn_packet_alloc_ = nullptr;
  NewPktFn fn_new_packet_ = nullptr;
  PktUnrefFn fn_packet_unref_ = nullptr;
  PktFreeFn fn_packet_free_ = nullptr;
  FrameAllocFn fn_frame_alloc_ = nullptr;
  FrameUnrefFn fn_frame_unref_ = nullptr;
  FrameFreeFn fn_frame_free_ = nullptr;
  void* ctx_ = nullptr;
  void* pkt_ = nullptr;
  void* frame_ = nullptr;
#endif
};

bool RecvExact(int fd, void* buf, size_t len) {
  auto* p = static_cast<char*>(buf);
  size_t got = 0;
  while (got < len) {
    const ssize_t n = recv(fd, p + got, len - got, 0);
    if (n <= 0) return false;
    got += static_cast<size_t>(n);
  }
  return true;
}

uint32_t ReadU32LE(const uint8_t* p) {
  return static_cast<uint32_t>(p[0]) |
         (static_cast<uint32_t>(p[1]) << 8) |
         (static_cast<uint32_t>(p[2]) << 16) |
         (static_cast<uint32_t>(p[3]) << 24);
}

int ConnectLoopbackChannel(uint16_t port, const std::string& hello_line,
                           int rcvbuf_bytes) {
  const int fd = socket(AF_INET, SOCK_STREAM, 0);
  if (fd < 0) return -1;

  sockaddr_in addr{};
  addr.sin_family = AF_INET;
  addr.sin_port = htons(port);
  inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr);

  const int nodelay = 1;
  setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &nodelay, sizeof(nodelay));
  setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &rcvbuf_bytes, sizeof(rcvbuf_bytes));

  if (connect(fd, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) {
    close(fd);
    return -1;
  }
  const ssize_t sent =
      send(fd, hello_line.data(), hello_line.size(), MSG_NOSIGNAL);
  if (sent < 0) {
    close(fd);
    return -1;
  }
  return fd;
}

struct LinuxRtmpBridgeSession {
  std::atomic<bool> running{true};
  std::string stream_id;
  std::string video_track_id;
  std::string audio_track_id;

  libwebrtc::scoped_refptr<libwebrtc::RTCVideoSource> video_source;
  libwebrtc::scoped_refptr<libwebrtc::RTCAudioSource> audio_source;

  std::atomic<int> audio_fd{-1};
  std::atomic<int> video_fd{-1};

  std::mutex video_mutex;
  std::condition_variable video_cv;
  std::deque<EncodedVideoUnit> video_queue;

  std::thread audio_thread;
  std::thread video_net_thread;
  std::thread video_decode_thread;

  void RunAudioLoop(uint16_t port, std::string chat_id) {
    const int fd =
        ConnectLoopbackChannel(port, chat_id + " audio\n", 1024 * 1024);
    if (fd < 0) return;
    audio_fd.store(fd, std::memory_order_release);

    std::vector<int16_t> accum;
    accum.reserve(480 * 2 * 8);
    uint8_t hdr[14];
    std::vector<uint8_t> body;

    while (running.load(std::memory_order_acquire)) {
      if (!RecvExact(fd, hdr, sizeof(hdr))) break;
      if (hdr[0] != 0x59) break;
      const uint8_t kind = hdr[1];
      const uint32_t sample_rate = ReadU32LE(hdr + 2);
      const uint32_t channels = ReadU32LE(hdr + 6);
      const uint32_t len = ReadU32LE(hdr + 10);
      if (len == 0 || len > 16u * 1024u * 1024u) break;
      body.resize(len);
      if (!RecvExact(fd, body.data(), len)) break;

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
      if (accum.size() > samples_per_10ms * 20) {
        accum.erase(accum.begin(),
                    accum.end() - static_cast<ptrdiff_t>(samples_per_10ms * 4));
      }
    }

    const int cur = audio_fd.exchange(-1);
    if (cur >= 0) close(cur);
  }

  void RunVideoNetLoop(uint16_t port, std::string chat_id) {
    const int fd =
        ConnectLoopbackChannel(port, chat_id + " video\n", 8 * 1024 * 1024);
    if (fd < 0) return;
    video_fd.store(fd, std::memory_order_release);

    uint8_t hdr[14];
    std::vector<uint8_t> body;
    while (running.load(std::memory_order_acquire)) {
      if (!RecvExact(fd, hdr, sizeof(hdr))) break;
      if (hdr[0] != 0x59) break;
      const uint8_t kind = hdr[1];
      const uint32_t a = ReadU32LE(hdr + 2);
      const uint32_t b = ReadU32LE(hdr + 6);
      const uint32_t len = ReadU32LE(hdr + 10);
      if (len == 0 || len > 64u * 1024u * 1024u) break;
      body.resize(len);
      if (!RecvExact(fd, body.data(), len)) break;

      if (kind == 3 || kind == 4) {
        EncodedVideoUnit unit;
        unit.codec_kind = kind;
        unit.hint_w = a;
        unit.keyframe = (b & 0x80000000u) != 0;
        unit.hint_h = b & 0x7fffffffu;
        unit.annex_b.swap(body);
        {
          std::lock_guard<std::mutex> lk(video_mutex);
          if (unit.keyframe && video_queue.size() > 24) {
            video_queue.clear();
          }
          video_queue.push_back(std::move(unit));
        }
        video_cv.notify_one();
      }
    }

    const int cur = video_fd.exchange(-1);
    if (cur >= 0) close(cur);
    video_cv.notify_all();
  }

  void RunVideoDecodeLoop() {
    LinuxVideoDecoder decoder;
    I420Frame frame;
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
                         unit.annex_b.size(), &frame) &&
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

std::mutex g_session_mutex;
CallVideoRecorderManager g_video_recorder;
std::unique_ptr<LinuxRtmpBridgeSession> g_session;
FlMethodChannel* g_channel = nullptr;

void StopSessionLocked() {
  std::unique_ptr<LinuxRtmpBridgeSession> s = std::move(g_session);
  if (!s) return;
  s->running.store(false, std::memory_order_release);
  if (const int fd = s->audio_fd.exchange(-1); fd >= 0) {
    shutdown(fd, SHUT_RDWR);
    close(fd);
  }
  if (const int fd = s->video_fd.exchange(-1); fd >= 0) {
    shutdown(fd, SHUT_RDWR);
    close(fd);
  }
  s->video_cv.notify_all();
  if (s->audio_thread.joinable()) s->audio_thread.join();
  if (s->video_net_thread.joinable()) s->video_net_thread.join();
  if (s->video_decode_thread.joinable()) s->video_decode_thread.join();

  if (auto* accessor = WebRtcBridgeAccessor::From(
          flutter_webrtc_plugin_get_shared_instance())) {
    accessor->UnregisterStreamAndTracks(s->stream_id, s->video_track_id,
                                        s->audio_track_id);
  }
  s->video_source = nullptr;
  s->audio_source = nullptr;
}

FlValue* StartSession(uint16_t port, const std::string& chat_id,
                      bool want_video, bool want_audio) {
  FlValue* res = fl_value_new_map();
  std::lock_guard<std::mutex> lk(g_session_mutex);
  StopSessionLocked();
  if (port == 0 || chat_id.empty() || (!want_video && !want_audio)) {
    return res;
  }

  auto* accessor =
      WebRtcBridgeAccessor::From(flutter_webrtc_plugin_get_shared_instance());
  if (!accessor) return res;
  auto factory = accessor->factory();
  if (!factory.get()) return res;

  auto s = std::make_unique<LinuxRtmpBridgeSession>();
  const auto now_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                          std::chrono::steady_clock::now().time_since_epoch())
                          .count();
  const std::string suffix =
      std::to_string(now_ms) + "_" + std::to_string(port);
  s->stream_id = "rtmp_stream_" + suffix;

  auto stream = factory->CreateStream(s->stream_id.c_str());
  if (!stream.get()) return res;

  libwebrtc::scoped_refptr<libwebrtc::RTCVideoTrack> v_track;
  libwebrtc::scoped_refptr<libwebrtc::RTCAudioTrack> a_track;

  if (want_video) {
    s->video_track_id = "rtmp_video_" + suffix;
    s->video_source = factory->CreateCustomVideoSource("rtmp_video", nullptr);
    if (s->video_source.get()) {
      v_track =
          factory->CreateVideoTrack(s->video_source, s->video_track_id.c_str());
      if (v_track.get()) {
        stream->AddTrack(v_track);
      } else {
        s->video_track_id.clear();
        s->video_source = nullptr;
      }
    } else {
      s->video_track_id.clear();
    }
  }

  if (want_audio) {
    s->audio_track_id = "rtmp_audio_" + suffix;
    libwebrtc::RTCAudioOptions opts;
    opts.echo_cancellation = false;
    opts.auto_gain_control = false;
    opts.noise_suppression = false;
    opts.highpass_filter = false;
    s->audio_source = factory->CreateAudioSource(
        "rtmp_audio", libwebrtc::RTCAudioSource::SourceType::kCustom, opts);
    if (s->audio_source.get()) {
      a_track =
          factory->CreateAudioTrack(s->audio_source, s->audio_track_id.c_str());
      if (a_track.get()) {
        stream->AddTrack(a_track);
      } else {
        s->audio_track_id.clear();
        s->audio_source = nullptr;
      }
    } else {
      s->audio_track_id.clear();
    }
  }

  if (s->video_track_id.empty() && s->audio_track_id.empty()) {
    return res;
  }

  accessor->RegisterStreamAndTracks(s->stream_id, stream, s->video_track_id,
                                    v_track, s->audio_track_id, a_track);

  if (!s->audio_track_id.empty()) {
    s->audio_thread =
        std::thread(&LinuxRtmpBridgeSession::RunAudioLoop, s.get(), port, chat_id);
  }
  if (!s->video_track_id.empty()) {
    s->video_decode_thread =
        std::thread(&LinuxRtmpBridgeSession::RunVideoDecodeLoop, s.get());
    s->video_net_thread = std::thread(&LinuxRtmpBridgeSession::RunVideoNetLoop,
                                      s.get(), port, chat_id);
  }

  fl_value_set_string_take(res, "streamId",
                           fl_value_new_string(s->stream_id.c_str()));
  fl_value_set_string_take(res, "videoTrackId",
                           fl_value_new_string(s->video_track_id.c_str()));
  fl_value_set_string_take(res, "audioTrackId",
                           fl_value_new_string(s->audio_track_id.c_str()));
  g_session = std::move(s);
  return res;
}

void HandleMethodCall(FlMethodChannel* /*channel*/, FlMethodCall* call,
                      gpointer /*user_data*/) {
  const gchar* method = fl_method_call_get_name(call);
  g_autoptr(FlMethodResponse) response = nullptr;

  if (std::strcmp(method, "startRtmpBridge") == 0) {
    FlValue* args = fl_method_call_get_args(call);
    int port = 0;
    std::string chat_id;
    bool want_video = true;
    bool want_audio = true;
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* v_port = fl_value_lookup_string(args, "port");
      if (v_port && fl_value_get_type(v_port) == FL_VALUE_TYPE_INT) {
        port = static_cast<int>(fl_value_get_int(v_port));
      }
      FlValue* v_chat = fl_value_lookup_string(args, "chatId");
      if (v_chat && fl_value_get_type(v_chat) == FL_VALUE_TYPE_STRING) {
        chat_id = fl_value_get_string(v_chat);
      }
      FlValue* v_wv = fl_value_lookup_string(args, "wantVideo");
      if (v_wv && fl_value_get_type(v_wv) == FL_VALUE_TYPE_BOOL) {
        want_video = fl_value_get_bool(v_wv);
      } else {
        FlValue* v_ao = fl_value_lookup_string(args, "audioOnly");
        if (v_ao && fl_value_get_type(v_ao) == FL_VALUE_TYPE_BOOL) {
          want_video = !fl_value_get_bool(v_ao);
        }
      }
      FlValue* v_wa = fl_value_lookup_string(args, "wantAudio");
      if (v_wa && fl_value_get_type(v_wa) == FL_VALUE_TYPE_BOOL) {
        want_audio = fl_value_get_bool(v_wa);
      }
    }
    g_autoptr(FlValue) res =
        (port > 0 && port <= 65535)
            ? StartSession(static_cast<uint16_t>(port), chat_id, want_video,
                           want_audio)
            : fl_value_new_map();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(res));
  } else if (std::strcmp(method, "stopRtmpBridge") == 0) {
    {
      std::lock_guard<std::mutex> lk(g_session_mutex);
      StopSessionLocked();
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "startNativeVideoTrackRecord") == 0) {
    FlValue* args = fl_method_call_get_args(call);
    std::string track_key;
    std::string media_track_id;
    std::string file_path;
    uint64_t start_ms = 0;
    int target_fps = 60;
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* v_key = fl_value_lookup_string(args, "trackKey");
      if (v_key && fl_value_get_type(v_key) == FL_VALUE_TYPE_STRING) {
        track_key = fl_value_get_string(v_key);
      }
      FlValue* v_tid = fl_value_lookup_string(args, "mediaTrackId");
      if (v_tid && fl_value_get_type(v_tid) == FL_VALUE_TYPE_STRING) {
        media_track_id = fl_value_get_string(v_tid);
      }
      FlValue* v_fp = fl_value_lookup_string(args, "filePath");
      if (v_fp && fl_value_get_type(v_fp) == FL_VALUE_TYPE_STRING) {
        file_path = fl_value_get_string(v_fp);
      }
      FlValue* v_ms = fl_value_lookup_string(args, "startMs");
      if (v_ms && fl_value_get_type(v_ms) == FL_VALUE_TYPE_INT) {
        int64_t v = fl_value_get_int(v_ms);
        if (v > 0) start_ms = static_cast<uint64_t>(v);
      }
      FlValue* v_fps = fl_value_lookup_string(args, "targetFps");
      if (v_fps && fl_value_get_type(v_fps) == FL_VALUE_TYPE_INT) {
        target_fps = static_cast<int>(fl_value_get_int(v_fps));
      }
    }
    const bool ok = g_video_recorder.StartTrack(
        track_key, media_track_id, file_path, start_ms, target_fps);
    g_autoptr(FlValue) res = fl_value_new_bool(ok);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(res));
  } else if (std::strcmp(method, "stopNativeVideoTrackRecord") == 0) {
    FlValue* args = fl_method_call_get_args(call);
    std::string track_key;
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* v_key = fl_value_lookup_string(args, "trackKey");
      if (v_key && fl_value_get_type(v_key) == FL_VALUE_TYPE_STRING) {
        track_key = fl_value_get_string(v_key);
      }
    }
    const NativeVideoTrackStats st = g_video_recorder.StopTrack(track_key);
    g_autoptr(FlValue) res = fl_value_new_map();
    fl_value_set_string_take(res, "ok", fl_value_new_bool(st.ok));
    fl_value_set_string_take(
        res, "frameCount",
        fl_value_new_int(static_cast<int64_t>(st.frame_count)));
    fl_value_set_string_take(
        res, "lastMs", fl_value_new_int(static_cast<int64_t>(st.last_ms)));
    fl_value_set_string_take(
        res, "width", fl_value_new_int(static_cast<int64_t>(st.width)));
    fl_value_set_string_take(
        res, "height", fl_value_new_int(static_cast<int64_t>(st.height)));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(res));
  } else if (std::strcmp(method, "stopAllNativeVideoTrackRecords") == 0) {
    g_video_recorder.StopAll();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  fl_method_call_respond(call, response, nullptr);
}

}  // namespace

void RegisterLinuxRtmpBridge(FlPluginRegistry* registry) {
  g_autoptr(FlPluginRegistrar) registrar =
      fl_plugin_registry_get_registrar_for_plugin(registry, "YunhugramLiveNative");
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar), "yunhugram/live_native",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(g_channel, HandleMethodCall,
                                            nullptr, nullptr);
}

void ShutdownLinuxRtmpBridge() {
  g_video_recorder.StopAll();
  std::lock_guard<std::mutex> lk(g_session_mutex);
  StopSessionLocked();
  g_clear_object(&g_channel);
}
