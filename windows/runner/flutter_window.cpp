#include "flutter_window.h"
#include <flutter_plugin_registrar.h>
#include "clipboard_image.h"

#include <dwmapi.h>
#include <ole2.h>
#include <shellapi.h>
#include <windowsx.h>

#include <atomic>
#include <functional>

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr DWORD kDwmwaUseImmersiveDarkModeBefore20H1 = 19;
constexpr DWORD kDwmwaUseImmersiveDarkMode = 20;
constexpr DWORD kDwmwaBorderColor = 34;
constexpr DWORD kDwmwaCaptionColor = 35;
constexpr DWORD kDwmwaTextColor = 36;

COLORREF RgbToColorRef(uint32_t rgb) {
  const BYTE r = static_cast<BYTE>((rgb >> 16) & 0xFF);
  const BYTE g = static_cast<BYTE>((rgb >> 8) & 0xFF);
  const BYTE b = static_cast<BYTE>(rgb & 0xFF);
  return RGB(r, g, b);
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return {};
  const int needed = MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return {};
  std::wstring wide(static_cast<size_t>(needed), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      wide.data(), needed);
  return wide;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return {};
  const int needed = WideCharToMultiByte(
      CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0,
      nullptr, nullptr);
  if (needed <= 0) return {};
  std::string utf8(static_cast<size_t>(needed), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                      utf8.data(), needed, nullptr, nullptr);
  return utf8;
}

UINT WindowDpi(HWND hwnd) {
  if (hwnd) {
    const UINT dpi = GetDpiForWindow(hwnd);
    if (dpi > 0) return dpi;
  }
  return 96;
}

bool IsAutoHideTaskbarPresent(UINT edge, const RECT& monitor_rect) {
  APPBARDATA abd{};
  abd.cbSize = sizeof(abd);
  abd.uEdge = edge;
  abd.rc = monitor_rect;
  const HWND taskbar = reinterpret_cast<HWND>(
      SHAppBarMessage(ABM_GETAUTOHIDEBAREX, &abd));
  return taskbar != nullptr;
}

constexpr const wchar_t kChildOrigProcProp[] = L"YunhugramChildOrigProc";

bool PointOnResizeEdge(HWND parent, LPARAM lparam) {
  if (!parent || IsZoomed(parent)) return false;
  RECT win_rect{};
  if (!GetWindowRect(parent, &win_rect)) return false;
  const int x = GET_X_LPARAM(lparam);
  const int y = GET_Y_LPARAM(lparam);
  const UINT dpi = WindowDpi(parent);
  const int border = MulDiv(6, static_cast<int>(dpi), 96);
  const int top_border = MulDiv(4, static_cast<int>(dpi), 96);
  return (x >= win_rect.left && x < win_rect.left + border) ||
         (x <= win_rect.right && x > win_rect.right - border) ||
         (y >= win_rect.top && y < win_rect.top + top_border) ||
         (y <= win_rect.bottom && y > win_rect.bottom - border);
}

LRESULT CALLBACK ChildResizeHitTestProc(HWND hwnd, UINT message, WPARAM wparam,
                                        LPARAM lparam) {
  if (message == WM_NCHITTEST && PointOnResizeEdge(GetParent(hwnd), lparam)) {
    return HTTRANSPARENT;
  }
  if (message == WM_SYSCOMMAND && (wparam & 0xFFF0) == SC_KEYMENU &&
      lparam == 0) {
    // 屏蔽单独按 Alt 触发 Windows 隐式系统菜单循环，避免滚轮滚动暂时失效。
    return 0;
  }
  if (message == WM_MENUCHAR) {
    return MAKELRESULT(0, MNC_CLOSE);
  }
  auto orig = reinterpret_cast<WNDPROC>(GetPropW(hwnd, kChildOrigProcProp));
  if (orig) {
    return CallWindowProcW(orig, hwnd, message, wparam, lparam);
  }
  return DefWindowProcW(hwnd, message, wparam, lparam);
}

// Lightweight COM IDropTarget forwarding file hover and drop events to Dart.
class FileDropTarget final : public IDropTarget {
 public:
  struct Callbacks {
    std::function<void(int)> on_enter;
    std::function<void()> on_leave;
    std::function<void(std::vector<std::string>)> on_drop;
  };

  explicit FileDropTarget(Callbacks callbacks)
      : callbacks_(std::move(callbacks)) {}

  ULONG STDMETHODCALLTYPE AddRef() override { return ++ref_count_; }

  ULONG STDMETHODCALLTYPE Release() override {
    const ULONG next = --ref_count_;
    if (next == 0) delete this;
    return next;
  }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv) override {
    if (!ppv) return E_POINTER;
    if (riid == IID_IUnknown || riid == IID_IDropTarget) {
      *ppv = static_cast<IDropTarget*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* data_obj, DWORD /*grfKeyState*/,
                                      POINTL /*pt*/, DWORD* pdwEffect) override {
    if (!pdwEffect) return E_INVALIDARG;
    const int count = CountDroppedFiles(data_obj);
    if (count > 0) {
      accepting_ = true;
      *pdwEffect = DROPEFFECT_COPY;
      if (callbacks_.on_enter) callbacks_.on_enter(count);
    } else {
      accepting_ = false;
      *pdwEffect = DROPEFFECT_NONE;
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragOver(DWORD /*grfKeyState*/, POINTL /*pt*/,
                                     DWORD* pdwEffect) override {
    if (!pdwEffect) return E_INVALIDARG;
    *pdwEffect = accepting_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragLeave() override {
    if (accepting_) {
      accepting_ = false;
      if (callbacks_.on_leave) callbacks_.on_leave();
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Drop(IDataObject* data_obj, DWORD /*grfKeyState*/,
                                 POINTL /*pt*/, DWORD* pdwEffect) override {
    if (!pdwEffect) return E_INVALIDARG;
    accepting_ = false;
    auto paths = ExtractDroppedFiles(data_obj);
    if (!paths.empty()) {
      *pdwEffect = DROPEFFECT_COPY;
      if (callbacks_.on_drop) callbacks_.on_drop(std::move(paths));
    } else {
      *pdwEffect = DROPEFFECT_NONE;
      if (callbacks_.on_leave) callbacks_.on_leave();
    }
    return S_OK;
  }

 private:
  static int CountDroppedFiles(IDataObject* data_obj) {
    if (!data_obj) return 0;
    FORMATETC fmt{CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    STGMEDIUM stg{};
    if (FAILED(data_obj->GetData(&fmt, &stg))) return 0;
    int count = 0;
    if (HDROP hdrop = static_cast<HDROP>(GlobalLock(stg.hGlobal))) {
      const UINT total = DragQueryFileW(hdrop, 0xFFFFFFFF, nullptr, 0);
      for (UINT i = 0; i < total; ++i) {
        const UINT len = DragQueryFileW(hdrop, i, nullptr, 0);
        if (len == 0) continue;
        std::wstring path(len, L'\0');
        DragQueryFileW(hdrop, i, path.data(), len + 1);
        const DWORD attrs = GetFileAttributesW(path.c_str());
        if (attrs != INVALID_FILE_ATTRIBUTES &&
            (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
          ++count;
        }
      }
      GlobalUnlock(stg.hGlobal);
    }
    ReleaseStgMedium(&stg);
    return count;
  }

  static std::vector<std::string> ExtractDroppedFiles(IDataObject* data_obj) {
    std::vector<std::string> out;
    if (!data_obj) return out;
    FORMATETC fmt{CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    STGMEDIUM stg{};
    if (FAILED(data_obj->GetData(&fmt, &stg))) return out;
    if (HDROP hdrop = static_cast<HDROP>(GlobalLock(stg.hGlobal))) {
      const UINT total = DragQueryFileW(hdrop, 0xFFFFFFFF, nullptr, 0);
      for (UINT i = 0; i < total; ++i) {
        const UINT len = DragQueryFileW(hdrop, i, nullptr, 0);
        if (len == 0) continue;
        std::wstring path(len, L'\0');
        DragQueryFileW(hdrop, i, path.data(), len + 1);
        const DWORD attrs = GetFileAttributesW(path.c_str());
        if (attrs != INVALID_FILE_ATTRIBUTES &&
            (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
          auto utf8 = WideToUtf8(path);
          if (!utf8.empty()) out.push_back(std::move(utf8));
        }
      }
      GlobalUnlock(stg.hGlobal);
    }
    ReleaseStgMedium(&stg);
    return out;
  }

  std::atomic<ULONG> ref_count_{1};
  bool accepting_ = false;
  Callbacks callbacks_;
};
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool is_secondary_window,
                             bool is_fullscreen_overlay)
    : project_(project),
      is_secondary_window_(is_secondary_window),
      is_fullscreen_overlay_(is_fullscreen_overlay) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::ApplyTitleBarTheme(bool dark, uint32_t caption_rgb,
                                       uint32_t text_rgb) {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  custom_theme_applied_ = true;
  const BOOL use_dark = dark ? TRUE : FALSE;
  if (FAILED(DwmSetWindowAttribute(hwnd, kDwmwaUseImmersiveDarkMode, &use_dark,
                                   sizeof(use_dark)))) {
    DwmSetWindowAttribute(hwnd, kDwmwaUseImmersiveDarkModeBefore20H1, &use_dark,
                          sizeof(use_dark));
  }
  const COLORREF caption = RgbToColorRef(caption_rgb);
  DwmSetWindowAttribute(hwnd, kDwmwaCaptionColor, &caption, sizeof(caption));
  DwmSetWindowAttribute(hwnd, kDwmwaBorderColor, &caption, sizeof(caption));
  const COLORREF text = RgbToColorRef(text_rgb);
  DwmSetWindowAttribute(hwnd, kDwmwaTextColor, &text, sizeof(text));
}

void FlutterWindow::NotifyMaximizedState(HWND hwnd) {
  const bool zoomed = (IsZoomed(hwnd) != FALSE);
  if (zoomed == is_maximized_) return;
  is_maximized_ = zoomed;
  if (window_channel_) {
    window_channel_->InvokeMethod(
        "maximizedChanged", std::make_unique<flutter::EncodableValue>(zoomed));
  }
}

void FlutterWindow::NotifyFocusState(bool focused) {
  if (focused == is_focused_) return;
  is_focused_ = focused;
  if (window_channel_) {
    window_channel_->InvokeMethod(
        "focusChanged", std::make_unique<flutter::EncodableValue>(focused));
  }
}

bool FlutterWindow::SpawnSecondaryWindow(const std::wstring& flag,
                                         const std::string& payload) {
  std::vector<wchar_t> exe_path(MAX_PATH, L'\0');
  DWORD len = GetModuleFileNameW(nullptr, exe_path.data(),
                                 static_cast<DWORD>(exe_path.size()));
  while (len == exe_path.size() && exe_path.size() < 32768) {
    exe_path.resize(exe_path.size() * 2, L'\0');
    len = GetModuleFileNameW(nullptr, exe_path.data(),
                             static_cast<DWORD>(exe_path.size()));
  }
  if (len == 0) return false;
  std::wstring cmd = L"\"" + std::wstring(exe_path.data(), len) + L"\" " +
                     flag + L"=\"" + Utf8ToWide(payload) + L"\"";
  std::vector<wchar_t> mutable_cmd(cmd.begin(), cmd.end());
  mutable_cmd.push_back(L'\0');

  STARTUPINFOW si{};
  si.cb = sizeof(si);
  PROCESS_INFORMATION pi{};
  const BOOL ok = CreateProcessW(nullptr, mutable_cmd.data(), nullptr, nullptr,
                                 FALSE, 0, nullptr, nullptr, &si, &pi);
  if (!ok) return false;
  CloseHandle(pi.hThread);
  CloseHandle(pi.hProcess);
  return true;
}


namespace {
std::string ReadStringArg(const flutter::EncodableMap& map, const char* key,
                          const std::string& fallback = "") {
  auto it = map.find(flutter::EncodableValue(key));
  if (it != map.end()) {
    if (const auto* s = std::get_if<std::string>(&it->second)) return *s;
  }
  return fallback;
}

bool ReadBoolArg(const flutter::EncodableMap& map, const char* key,
                 bool fallback) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it != map.end()) {
    if (const auto* b = std::get_if<bool>(&it->second)) return *b;
  }
  return fallback;
}

int ReadIntArg(const flutter::EncodableMap& map, const char* key,
               int fallback) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it != map.end()) {
    if (const auto* v = std::get_if<int32_t>(&it->second)) return *v;
    if (const auto* v64 = std::get_if<int64_t>(&it->second)) {
      return static_cast<int>(*v64);
    }
  }
  return fallback;
}
}  // namespace

constexpr UINT kCallAudioChunkMessage = WM_APP + 0x42;

void FlutterWindow::DrainCallAudioChunks() {
  if (!live_native_channel_) return;
  std::deque<PendingAudioChunk> batch;
  {
    std::lock_guard<std::mutex> lock(call_audio_mutex_);
    batch.swap(call_audio_queue_);
  }
  for (auto& chunk : batch) {
    flutter::EncodableMap args;
    args[flutter::EncodableValue("pcm")] =
        flutter::EncodableValue(std::move(chunk.pcm_bytes));
    args[flutter::EncodableValue("sampleRate")] =
        flutter::EncodableValue(static_cast<int>(chunk.sample_rate));
    args[flutter::EncodableValue("channels")] =
        flutter::EncodableValue(static_cast<int>(chunk.channels));
    live_native_channel_->InvokeMethod(
        "onCallAudioChunk",
        std::make_unique<flutter::EncodableValue>(std::move(args)));
  }
}

void FlutterWindow::RegisterLiveNativeChannel() {
  if (is_fullscreen_overlay_) return;
  live_native_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "yunhugram/live_native",
          &flutter::StandardMethodCodec::GetInstance());
  live_native_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto& method = call.method_name();
        if (method == "resolveWindowAudioTarget") {
          std::string hwnd_str;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            hwnd_str = ReadStringArg(*map, "hwnd", "");
          }
          HWND target_hwnd = nullptr;
          try {
            if (!hwnd_str.empty()) {
              target_hwnd = reinterpret_cast<HWND>(
                  static_cast<uintptr_t>(std::stoull(hwnd_str)));
            }
          } catch (...) {}
          const WindowAudioTarget info = ResolveWindowAudioTarget(target_hwnd);
          flutter::EncodableMap res;
          res[flutter::EncodableValue("topPid")] =
              flutter::EncodableValue(static_cast<int64_t>(info.top_pid));
          res[flutter::EncodableValue("resolvedPid")] =
              flutter::EncodableValue(static_cast<int64_t>(info.resolved_pid));
          res[flutter::EncodableValue("resolvedHwnd")] =
              flutter::EncodableValue(std::to_string(
                  static_cast<unsigned long long>(
                      reinterpret_cast<uintptr_t>(info.resolved_hwnd))));
          res[flutter::EncodableValue("processName")] =
              flutter::EncodableValue(WideToUtf8(info.process_name));
          res[flutter::EncodableValue("isUwp")] =
              flutter::EncodableValue(info.is_uwp);
          res[flutter::EncodableValue("hasActiveSession")] =
              flutter::EncodableValue(info.has_active_session);
          res[flutter::EncodableValue("needsCustomBridge")] =
              flutter::EncodableValue(info.needs_custom_bridge);
          result->Success(flutter::EncodableValue(std::move(res)));
          return;
        }
        if (method == "startRtmpBridge") {
          int port = 0;
          std::string chat_id;
          bool want_video = true;
          bool want_audio = true;
          bool silent_local = true;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto pit = map->find(flutter::EncodableValue("port"));
            if (pit != map->end()) {
              if (const auto* iv = std::get_if<int32_t>(&pit->second)) {
                port = *iv;
              } else if (const auto* i64 = std::get_if<int64_t>(&pit->second)) {
                port = static_cast<int>(*i64);
              }
            }
            chat_id = ReadStringArg(*map, "chatId", "");
            const auto wv = map->find(flutter::EncodableValue("wantVideo"));
            if (wv != map->end()) {
              if (const auto* bv = std::get_if<bool>(&wv->second)) {
                want_video = *bv;
              }
            } else {
              const auto ao = map->find(flutter::EncodableValue("audioOnly"));
              if (ao != map->end()) {
                if (const auto* bv = std::get_if<bool>(&ao->second)) {
                  want_video = !(*bv);
                }
              }
            }
            const auto wa = map->find(flutter::EncodableValue("wantAudio"));
            if (wa != map->end()) {
              if (const auto* bv = std::get_if<bool>(&wa->second)) {
                want_audio = *bv;
              }
            }
            const auto sl = map->find(flutter::EncodableValue("silentLocal"));
            if (sl != map->end()) {
              if (const auto* bv = std::get_if<bool>(&sl->second)) {
                silent_local = *bv;
              }
            }
          }
          flutter::EncodableMap res;
          if (port > 0 && port <= 65535) {
            const RtmpDirectStreamInfo info = rtmp_bridge_.Start(
                static_cast<uint16_t>(port), chat_id, want_video, want_audio,
                silent_local);
            if (info.ok) {
              res[flutter::EncodableValue("streamId")] =
                  flutter::EncodableValue(info.stream_id);
              res[flutter::EncodableValue("videoTrackId")] =
                  flutter::EncodableValue(info.video_track_id);
              res[flutter::EncodableValue("audioTrackId")] =
                  flutter::EncodableValue(info.audio_track_id);
            }
          }
          result->Success(flutter::EncodableValue(std::move(res)));
          return;
        }
        if (method == "stopRtmpBridge") {
          rtmp_bridge_.Stop();
          result->Success();
          return;
        }
        if (method == "startCallRecordingLoopback") {
          HWND self_hwnd = GetHandle();
          const DWORD self_pid = GetCurrentProcessId();
          const bool ok = call_loopback_.Start(
              self_pid, true,
              [this, self_hwnd](const int16_t* pcm, size_t samples,
                                uint32_t sr, uint16_t ch) {
                if (!pcm || samples == 0 || !self_hwnd) return;
                PendingAudioChunk chunk;
                chunk.sample_rate = sr;
                chunk.channels = ch;
                const size_t byte_len = samples * sizeof(int16_t);
                chunk.pcm_bytes.resize(byte_len);
                std::memcpy(chunk.pcm_bytes.data(), pcm, byte_len);
                {
                  std::lock_guard<std::mutex> lock(call_audio_mutex_);
                  if (call_audio_queue_.size() > 24) {
                    call_audio_queue_.pop_front();
                  }
                  call_audio_queue_.push_back(std::move(chunk));
                }
                PostMessageW(self_hwnd, kCallAudioChunkMessage, 0, 0);
              });
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "stopCallRecordingLoopback") {
          call_loopback_.Stop();
          {
            std::lock_guard<std::mutex> lock(call_audio_mutex_);
            call_audio_queue_.clear();
          }
          result->Success();
          return;
        }
        if (method == "startNativeVideoTrackRecord") {
          std::string track_key;
          std::string media_track_id;
          std::wstring file_path;
          uint64_t base_pts_ms = 0;
          int target_fps = 60;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            track_key = ReadStringArg(*map, "trackKey", "");
            media_track_id = ReadStringArg(*map, "mediaTrackId", "");
            file_path = Utf8ToWide(ReadStringArg(*map, "filePath", ""));
            base_pts_ms = static_cast<uint64_t>(
                std::max(0, ReadIntArg(*map, "startMs", 0)));
            target_fps = ReadIntArg(*map, "targetFps", 60);
          }
          const bool ok = call_video_recorder_.StartTrack(
              track_key, media_track_id, file_path, base_pts_ms, target_fps);
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "stopNativeVideoTrackRecord") {
          std::string track_key;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            track_key = ReadStringArg(*map, "trackKey", "");
          }
          const NativeVideoTrackStats stats =
              call_video_recorder_.StopTrack(track_key);
          flutter::EncodableMap res;
          res[flutter::EncodableValue("ok")] = flutter::EncodableValue(stats.ok);
          res[flutter::EncodableValue("frameCount")] =
              flutter::EncodableValue(static_cast<int64_t>(stats.frame_count));
          res[flutter::EncodableValue("lastMs")] =
              flutter::EncodableValue(static_cast<int64_t>(stats.last_ms));
          res[flutter::EncodableValue("width")] =
              flutter::EncodableValue(static_cast<int64_t>(stats.width));
          res[flutter::EncodableValue("height")] =
              flutter::EncodableValue(static_cast<int64_t>(stats.height));
          result->Success(flutter::EncodableValue(std::move(res)));
          return;
        }
        if (method == "stopAllNativeVideoTrackRecords") {
          call_video_recorder_.StopAll();
          result->Success();
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::RegisterAudioChannel() {
  if (is_fullscreen_overlay_) return;
  audio_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "yunhugram/desktop_audio",
          &flutter::StandardMethodCodec::GetInstance());
  audio_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto& method = call.method_name();
        if (method == "listInputs") {
          flutter::EncodableList list;
          for (const auto& dev : WindowsAudioCapture::ListInputs()) {
            flutter::EncodableMap item;
            item[flutter::EncodableValue("id")] =
                flutter::EncodableValue(WideToUtf8(dev.id));
            item[flutter::EncodableValue("name")] =
                flutter::EncodableValue(WideToUtf8(dev.name));
            item[flutter::EncodableValue("isDefault")] =
                flutter::EncodableValue(dev.is_default);
            list.emplace_back(std::move(item));
          }
          result->Success(flutter::EncodableValue(std::move(list)));
          return;
        }
        if (method == "startCapture") {
          std::wstring dev_id;
          std::wstring out_path;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            dev_id = Utf8ToWide(ReadStringArg(*map, "deviceId", ""));
            out_path = Utf8ToWide(ReadStringArg(*map, "path", ""));
          }
          const bool ok = audio_capture_.Start(dev_id, out_path);
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "getLevel") {
          result->Success(
              flutter::EncodableValue(static_cast<double>(audio_capture_.GetLevel())));
          return;
        }
        if (method == "stopCapture") {
          std::wstring path;
          uint64_t bytes = 0;
          uint64_t ms = 0;
          audio_capture_.Stop(&path, &bytes, &ms);
          flutter::EncodableMap res;
          res[flutter::EncodableValue("path")] =
              flutter::EncodableValue(WideToUtf8(path));
          res[flutter::EncodableValue("bytes")] =
              flutter::EncodableValue(static_cast<int64_t>(bytes));
          res[flutter::EncodableValue("durationMs")] =
              flutter::EncodableValue(static_cast<int64_t>(ms));
          result->Success(flutter::EncodableValue(std::move(res)));
          return;
        }
        if (method == "cancelCapture") {
          audio_capture_.Cancel();
          result->Success();
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::RegisterCameraChannel() {
  if (is_fullscreen_overlay_) return;
  camera_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "yunhugram/camera",
          &flutter::StandardMethodCodec::GetInstance());
  camera_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto& method = call.method_name();
        if (method == "listDevices") {
          flutter::EncodableList list;
          for (const auto& dev : camera_capture_.ListDevices()) {
            flutter::EncodableMap item;
            item[flutter::EncodableValue("index")] =
                flutter::EncodableValue(dev.index);
            item[flutter::EncodableValue("name")] =
                flutter::EncodableValue(dev.name);
            list.emplace_back(std::move(item));
          }
          result->Success(flutter::EncodableValue(std::move(list)));
          return;
        }
        if (method == "start") {
          int index = 0;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            index = ReadIntArg(*map, "deviceIndex", 0);
          }
          auto raw_registrar =
              flutter_controller_->engine()->GetRegistrarForPlugin(
                  "YunhugramCamera");
          auto textures = raw_registrar
              ? FlutterDesktopRegistrarGetTextureRegistrar(raw_registrar)
              : nullptr;
          const auto started = camera_capture_.Start(textures, index);
          flutter::EncodableMap out;
          out[flutter::EncodableValue("ok")] =
              flutter::EncodableValue(started.ok);
          out[flutter::EncodableValue("textureId")] =
              flutter::EncodableValue(started.texture_id);
          out[flutter::EncodableValue("width")] =
              flutter::EncodableValue(started.width);
          out[flutter::EncodableValue("height")] =
              flutter::EncodableValue(started.height);
          out[flutter::EncodableValue("deviceCount")] =
              flutter::EncodableValue(started.device_count);
          if (!started.error.empty()) {
            out[flutter::EncodableValue("error")] =
                flutter::EncodableValue(started.error);
          }
          result->Success(flutter::EncodableValue(std::move(out)));
          return;
        }
        if (method == "captureFrame") {
          auto frame = camera_capture_.CaptureLatestFrame();
          if (!frame.ok) {
            result->Success(flutter::EncodableValue());
            return;
          }
          flutter::EncodableMap out;
          out[flutter::EncodableValue("width")] =
              flutter::EncodableValue(frame.width);
          out[flutter::EncodableValue("height")] =
              flutter::EncodableValue(frame.height);
          out[flutter::EncodableValue("rgba")] =
              flutter::EncodableValue(std::move(frame.rgba));
          result->Success(flutter::EncodableValue(std::move(out)));
          return;
        }
        if (method == "stop") {
          camera_capture_.Stop();
          result->Success();
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::RegisterTrayAndNotificationChannels() {
  if (is_secondary_window_) return;
  HWND hwnd = GetHandle();

  tray_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "yunhugram/tray",
          &flutter::StandardMethodCodec::GetInstance());

  notification_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "yunhugram/notifications",
          &flutter::StandardMethodCodec::GetInstance());

  SystemTrayManager::Callbacks tray_callbacks;
  tray_callbacks.on_toggle_notifications = [this]() {
    if (tray_channel_) {
      tray_channel_->InvokeMethod("toggleNotifications", nullptr);
    }
  };
  tray_callbacks.on_open_settings = [this]() {
    if (tray_channel_) {
      tray_channel_->InvokeMethod("openSettings", nullptr);
    }
  };
  tray_callbacks.on_quit = [this]() {
    force_quit_ = true;
    notifications_.CloseAll();
    tray_.Destroy();
    HWND h = GetHandle();
    if (h) DestroyWindow(h);
  };
  tray_callbacks.on_toast_click = [this](const std::string& chat_id,
                                         int chat_type) {
    if (notification_channel_ && !chat_id.empty()) {
      flutter::EncodableMap args;
      args[flutter::EncodableValue("chatId")] =
          flutter::EncodableValue(chat_id);
      args[flutter::EncodableValue("chatType")] =
          flutter::EncodableValue(chat_type);
      notification_channel_->InvokeMethod(
          "openChat", std::make_unique<flutter::EncodableValue>(args));
    }
  };
  tray_.Initialize(hwnd, std::move(tray_callbacks));

  notifications_.Initialize(
      [this](const std::string& chat_id, int chat_type) {
        tray_.ShowMainWindow();
        if (notification_channel_ && !chat_id.empty()) {
          flutter::EncodableMap args;
          args[flutter::EncodableValue("chatId")] =
              flutter::EncodableValue(chat_id);
          args[flutter::EncodableValue("chatType")] =
              flutter::EncodableValue(chat_type);
          notification_channel_->InvokeMethod(
              "openChat", std::make_unique<flutter::EncodableValue>(args));
        }
      });

  tray_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto& method = call.method_name();
        if (method == "syncTray") {
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            TrayConfig cfg;
            cfg.enabled = ReadBoolArg(*map, "enabled", true);
            cfg.close_to_tray = ReadBoolArg(*map, "closeToTray", true);
            cfg.notifications_enabled =
                ReadBoolArg(*map, "notificationsEnabled", true);
            cfg.unread_count = ReadIntArg(*map, "unreadCount", 0);
            cfg.open_label =
                Utf8ToWide(ReadStringArg(*map, "openLabel", "打开 Yunhugram"));
            cfg.hide_label =
                Utf8ToWide(ReadStringArg(*map, "hideLabel", "隐藏到托盘"));
            cfg.mute_label =
                Utf8ToWide(ReadStringArg(*map, "muteLabel", "关闭通知"));
            cfg.unmute_label =
                Utf8ToWide(ReadStringArg(*map, "unmuteLabel", "开启通知"));
            cfg.settings_label =
                Utf8ToWide(ReadStringArg(*map, "settingsLabel", "设置"));
            cfg.quit_label =
                Utf8ToWide(ReadStringArg(*map, "quitLabel", "退出 Yunhugram"));
            cfg.tooltip =
                Utf8ToWide(ReadStringArg(*map, "tooltip", "Yunhugram"));
            cfg.account_label =
                Utf8ToWide(ReadStringArg(*map, "accountLabel", ""));
            tray_.Sync(cfg);
          }
          result->Success();
          return;
        }
        if (method == "quitApp") {
          force_quit_ = true;
          notifications_.CloseAll();
          tray_.Destroy();
          HWND h = GetHandle();
          if (h) DestroyWindow(h);
          result->Success();
          return;
        }
        result->NotImplemented();
      });

  notification_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto& method = call.method_name();
        if (method == "hasPermission" || method == "requestPermission" ||
            method == "requestRuntimePermission") {
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "openNotificationSettings") {
          ShellExecuteW(nullptr, L"open", L"ms-settings:notifications", nullptr,
                        nullptr, SW_SHOWNORMAL);
          result->Success();
          return;
        }
        if (method == "showNotification") {
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const bool use_native = ReadBoolArg(*map, "useNative", false);
            const bool sound = ReadBoolArg(*map, "sound", true);
            const bool flash = ReadBoolArg(*map, "flashTaskbar", true);
            const std::wstring title =
                Utf8ToWide(ReadStringArg(*map, "title", "Yunhugram"));
            const std::wstring body =
                Utf8ToWide(ReadStringArg(*map, "body", ""));
            const std::wstring avatar_path =
                Utf8ToWide(ReadStringArg(*map, "avatarPath", ""));
            const uint32_t accent_rgb = static_cast<uint32_t>(
                ReadIntArg(*map, "accentRgb", 0x229AF0));
            if (flash) {
              HWND main_hwnd = GetHandle();
              if (main_hwnd && GetForegroundWindow() != main_hwnd) {
                FLASHWINFO fwi{};
                fwi.cbSize = sizeof(fwi);
                fwi.hwnd = main_hwnd;
                fwi.dwFlags = FLASHW_TRAY | FLASHW_TIMERNOFG;
                fwi.uCount = 3;
                fwi.dwTimeout = 0;
                FlashWindowEx(&fwi);
              }
            }
            if (use_native) {
              tray_.ShowNativeToast(title, body, sound, avatar_path, accent_rgb,
                                    ReadStringArg(*map, "chatId", ""),
                                    ReadIntArg(*map, "chatType", 1));
            } else {
              DesktopNotificationPayload p;
              p.chat_id = ReadStringArg(*map, "chatId", "");
              p.chat_type = ReadIntArg(*map, "chatType", 1);
              p.title = title;
              p.body = body;
              p.avatar_path = avatar_path;
              p.corner = ReadStringArg(*map, "corner", "bottomRight");
              p.max_count = ReadIntArg(*map, "maxCount", 3);
              p.dark = ReadBoolArg(*map, "dark", false);
              p.sound = sound;
              p.accent_rgb = accent_rgb;
              notifications_.Show(p);
            }
          }
          result->Success();
          return;
        }
        if (method == "cancelChat") {
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            notifications_.CancelChat(ReadStringArg(*map, "chatId", ""));
          }
          result->Success();
          return;
        }
        result->NotImplemented();
      });
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  HWND hwnd = GetHandle();
  if (hwnd) {
    if (is_fullscreen_overlay_) {
      // 无边框置顶全屏悬浮覆盖当前显示器，保持隐藏直至首帧绘制完成，避免白屏闪烁。
      SetWindowLongPtrW(hwnd, GWL_STYLE, WS_POPUP);
      SetWindowLongPtrW(hwnd, GWL_EXSTYLE, WS_EX_TOPMOST);
      POINT cursor{};
      GetCursorPos(&cursor);
      HMONITOR mon = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
      MONITORINFO mi{};
      mi.cbSize = sizeof(mi);
      RECT r{0, 0, GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN)};
      if (mon && GetMonitorInfoW(mon, &mi)) {
        r = mi.rcMonitor;
      }
      const MARGINS margins = {-1, -1, -1, -1};
      DwmExtendFrameIntoClientArea(hwnd, &margins);
      DWM_BLURBEHIND bb{};
      bb.dwFlags = DWM_BB_ENABLE | DWM_BB_BLURREGION;
      bb.fEnable = TRUE;
      bb.hRgnBlur = CreateRectRgn(0, 0, -1, -1);
      DwmEnableBlurBehindWindow(hwnd, &bb);
      if (bb.hRgnBlur) {
        DeleteObject(bb.hRgnBlur);
      }
      SetWindowPos(hwnd, HWND_TOPMOST, r.left, r.top, r.right - r.left,
                   r.bottom - r.top, SWP_FRAMECHANGED | SWP_NOACTIVATE);
      is_maximized_ = false;
    } else {
      // Extend 1px top frame for DWM shadow and rounded corners without standard caption.
      const MARGINS margins = {0, 0, 1, 0};
      DwmExtendFrameIntoClientArea(hwnd, &margins);
      SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                   SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                       SWP_NOACTIVATE);
      is_maximized_ = (IsZoomed(hwnd) != FALSE);
    }
  }

  RECT frame = GetClientArea();

  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "yunhugram/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HWND hwnd = GetHandle();
        const auto& method = call.method_name();
        if (method == "setTitleBar") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args) {
            bool dark = false;
            uint32_t caption = 0xEFEFEF;
            uint32_t text = 0x222222;
            auto it_dark = args->find(flutter::EncodableValue("dark"));
            if (it_dark != args->end()) {
              if (const auto* b = std::get_if<bool>(&it_dark->second)) {
                dark = *b;
              }
            }
            auto it_cap = args->find(flutter::EncodableValue("caption"));
            if (it_cap != args->end()) {
              if (const auto* v = std::get_if<int32_t>(&it_cap->second)) {
                caption = static_cast<uint32_t>(*v);
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&it_cap->second)) {
                caption = static_cast<uint32_t>(*v64);
              }
            }
            auto it_txt = args->find(flutter::EncodableValue("text"));
            if (it_txt != args->end()) {
              if (const auto* v = std::get_if<int32_t>(&it_txt->second)) {
                text = static_cast<uint32_t>(*v);
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&it_txt->second)) {
                text = static_cast<uint32_t>(*v64);
              }
            }
            ApplyTitleBarTheme(dark, caption, text);
          }
          result->Success();
          return;
        }
        if (method == "setTitle") {
          if (hwnd) {
            if (const auto* title = std::get_if<std::string>(call.arguments())) {
              SetWindowTextW(hwnd, Utf8ToWide(*title).c_str());
            }
          }
          result->Success();
          return;
        }
        if (method == "startDrag") {
          if (hwnd) {
            ReleaseCapture();
            SendMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          }
          result->Success();
          return;
        }
        if (method == "minimize") {
          if (hwnd) ShowWindow(hwnd, SW_MINIMIZE);
          result->Success();
          return;
        }
        if (method == "setFullscreen") {
          if (const auto* fs = std::get_if<bool>(call.arguments()); fs && hwnd) {
            if (*fs && !is_fullscreen_) {
              pre_fullscreen_placement_.length = sizeof(WINDOWPLACEMENT);
              GetWindowPlacement(hwnd, &pre_fullscreen_placement_);
              pre_fullscreen_style_ = GetWindowLongPtr(hwnd, GWL_STYLE);
              MONITORINFO mi{sizeof(MONITORINFO)};
              if (GetMonitorInfoW(
                      MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &mi)) {
                // 先置位全屏状态并移除 WS_MAXIMIZE，确保 WM_NCCALCSIZE 不再把窗口裁回工作区而露出任务栏。
                is_fullscreen_ = true;
                SetWindowLongPtr(
                    hwnd, GWL_STYLE,
                    (pre_fullscreen_style_ &
                     ~(WS_CAPTION | WS_THICKFRAME | WS_MAXIMIZE | WS_MINIMIZE)) |
                        WS_POPUP);
                SetWindowPos(
                    hwnd, HWND_TOP, mi.rcMonitor.left, mi.rcMonitor.top,
                    mi.rcMonitor.right - mi.rcMonitor.left,
                    mi.rcMonitor.bottom - mi.rcMonitor.top,
                    SWP_NOOWNERZORDER | SWP_FRAMECHANGED | SWP_SHOWWINDOW);
              }
            } else if (!*fs && is_fullscreen_) {
              is_fullscreen_ = false;
              SetWindowLongPtr(hwnd, GWL_STYLE, pre_fullscreen_style_);
              SetWindowPlacement(hwnd, &pre_fullscreen_placement_);
              SetWindowPos(
                  hwnd, nullptr, 0, 0, 0, 0,
                  SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                      SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
              NotifyMaximizedState(hwnd);
            }
          }
          result->Success();
          return;
        }
        if (method == "toggleMaximize") {
          if (hwnd) {
            ShowWindow(hwnd, IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
            NotifyMaximizedState(hwnd);
          }
          result->Success();
          return;
        }
        if (method == "close") {
          if (hwnd) PostMessage(hwnd, WM_CLOSE, 0, 0);
          result->Success();
          return;
        }
        if (method == "isMaximized") {
          result->Success(
              flutter::EncodableValue(hwnd ? (IsZoomed(hwnd) != FALSE) : false));
          return;
        }
        if (method == "isFocused") {
          const bool focused =
              hwnd && GetForegroundWindow() == hwnd && !IsIconic(hwnd);
          is_focused_ = focused;
          result->Success(flutter::EncodableValue(focused));
          return;
        }
        if (method == "openChatWindow") {
          bool ok = false;
          if (const auto* payload =
                  std::get_if<std::string>(call.arguments())) {
            ok = SpawnSecondaryWindow(L"--chat-window", *payload);
          }
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "openLiveWindow") {
          bool ok = false;
          if (const auto* payload =
                  std::get_if<std::string>(call.arguments())) {
            ok = SpawnSecondaryWindow(L"--live-window", *payload);
          }
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "setAlwaysOnTop") {
          if (hwnd) {
            const bool pinned =
                call.arguments() && std::holds_alternative<bool>(*call.arguments())
                    ? std::get<bool>(*call.arguments())
                    : false;
            SetWindowPos(hwnd, pinned ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0,
                         0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
          }
          result->Success();
          return;
        }
        if (method == "focusWindow") {
          if (hwnd) {
            if (!IsWindowVisible(hwnd)) {
              ShowWindow(hwnd, SW_SHOW);
            }
            if (IsIconic(hwnd)) {
              ShowWindow(hwnd, SW_RESTORE);
            }
            HWND fg = GetForegroundWindow();
            DWORD fg_tid = fg ? GetWindowThreadProcessId(fg, nullptr) : 0;
            DWORD cur_tid = GetCurrentThreadId();
            bool attached = false;
            if (fg_tid != 0 && fg_tid != cur_tid) {
              attached = AttachThreadInput(fg_tid, cur_tid, TRUE) != FALSE;
            }
            BringWindowToTop(hwnd);
            SetForegroundWindow(hwnd);
            SetActiveWindow(hwnd);
            if (attached) {
              AttachThreadInput(fg_tid, cur_tid, FALSE);
            }
            if (GetForegroundWindow() != hwnd) {
              SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0,
                           SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
              SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0,
                           SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
              SetForegroundWindow(hwnd);
            }
          }
          result->Success();
          return;
        }
        if (method == "resizeWindow") {
          if (hwnd && !IsZoomed(hwnd)) {
            if (const auto* map =
                    std::get_if<flutter::EncodableMap>(call.arguments())) {
              const int w = ReadIntArg(*map, "width", 420);
              const int h = ReadIntArg(*map, "height", 640);
              if (w >= 320 && h >= 360) {
                const UINT dpi = GetDpiForWindow(hwnd);
                const double scale = dpi > 0 ? (dpi / 96.0) : 1.0;
                const int pw = static_cast<int>(w * scale);
                const int ph = static_cast<int>(h * scale);
                SetWindowPos(hwnd, nullptr, 0, 0, pw, ph,
                             SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
              }
            }
          }
          result->Success();
          return;
        }
        if (method == "openMediaWindow") {
          bool ok = false;
          if (const auto* payload =
                  std::get_if<std::string>(call.arguments())) {
            ok = SpawnSecondaryWindow(L"--media-viewer", *payload);
          }
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "openMediaOverlay") {
          bool ok = false;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const int initial = ReadIntArg(*map, "initialIndex", 0);
            std::vector<MediaOverlayItem> items;
            auto it = map->find(flutter::EncodableValue("items"));
            if (it != map->end()) {
              if (const auto* list =
                      std::get_if<flutter::EncodableList>(&it->second)) {
                for (const auto& entry : *list) {
                  if (const auto* item_map =
                          std::get_if<flutter::EncodableMap>(&entry)) {
                    MediaOverlayItem m;
                    m.file_path =
                        Utf8ToWide(ReadStringArg(*item_map, "path", ""));
                    m.sender =
                        Utf8ToWide(ReadStringArg(*item_map, "sender", ""));
                    m.subtitle =
                        Utf8ToWide(ReadStringArg(*item_map, "subtitle", ""));
                    if (!m.file_path.empty()) items.push_back(std::move(m));
                  }
                }
              }
            }
            ok = media_overlay_.Show(hwnd, items, initial);
          }
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "openMediaViewer") {
          bool ok = false;
          if (const auto* payload =
                  std::get_if<std::string>(call.arguments())) {
            ok = SpawnSecondaryWindow(L"--media-viewer", *payload);
          }
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "readClipboardImage") {
          auto path = ReadClipboardImageToTempFile(hwnd);
          if (path.has_value()) {
            result->Success(flutter::EncodableValue(*path));
          } else {
            result->Success(flutter::EncodableValue());
          }
          return;
        }
        result->NotImplemented();
      });

  RegisterAudioChannel();
  RegisterLiveNativeChannel();
  RegisterCameraChannel();
  RegisterTrayAndNotificationChannels();
  deep_link_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "yunhugram/deep_link",
          &flutter::StandardMethodCodec::GetInstance());
  deep_link_channel_->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() == "getInitialLink") {
      result->Success(flutter::EncodableValue());
      return;
    }
    result->NotImplemented();
  });

  child_hwnd_ = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(child_hwnd_);
  if (child_hwnd_) {
    orig_child_proc_ = reinterpret_cast<WNDPROC>(
        GetWindowLongPtrW(child_hwnd_, GWLP_WNDPROC));
    if (orig_child_proc_) {
      SetPropW(child_hwnd_, kChildOrigProcProp,
               reinterpret_cast<HANDLE>(orig_child_proc_));
      SetWindowLongPtrW(child_hwnd_, GWLP_WNDPROC,
                        reinterpret_cast<LONG_PTR>(ChildResizeHitTestProc));
    }
  }
  RegisterFileDropTarget();

  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    this->Show();
    if (is_fullscreen_overlay_) {
      HWND hwnd = GetHandle();
      if (hwnd) {
        SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0,
                     SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
        SetForegroundWindow(hwnd);
      }
      if (child_hwnd_) {
        SetFocus(child_hwnd_);
      }
    }
  });

  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::RegisterFileDropTarget() {
  if (is_fullscreen_overlay_) return;
  FileDropTarget::Callbacks cbs;
  cbs.on_enter = [this](int count) {
    if (window_channel_) {
      window_channel_->InvokeMethod(
          "filesDragEnter", std::make_unique<flutter::EncodableValue>(count));
    }
  };
  cbs.on_leave = [this]() {
    if (window_channel_) {
      window_channel_->InvokeMethod("filesDragLeave", nullptr);
    }
  };
  cbs.on_drop = [this](std::vector<std::string> paths) {
    if (window_channel_) {
      flutter::EncodableList list;
      list.reserve(paths.size());
      for (auto& p : paths) {
        list.emplace_back(std::move(p));
      }
      window_channel_->InvokeMethod(
          "filesDropped",
          std::make_unique<flutter::EncodableValue>(std::move(list)));
    }
  };
  drop_target_ = new FileDropTarget(std::move(cbs));
  HWND main_hwnd = GetHandle();
  if (main_hwnd) {
    RevokeDragDrop(main_hwnd);
    if (SUCCEEDED(RegisterDragDrop(main_hwnd, drop_target_))) {
      main_drop_registered_ = true;
    }
  }
  if (child_hwnd_) {
    RevokeDragDrop(child_hwnd_);
    if (SUCCEEDED(RegisterDragDrop(child_hwnd_, drop_target_))) {
      child_drop_registered_ = true;
    }
  }
}

void FlutterWindow::RevokeFileDropTarget() {
  if (child_drop_registered_ && child_hwnd_) {
    RevokeDragDrop(child_hwnd_);
    child_drop_registered_ = false;
  }
  HWND main_hwnd = GetHandle();
  if (main_drop_registered_ && main_hwnd) {
    RevokeDragDrop(main_hwnd);
    main_drop_registered_ = false;
  }
  if (drop_target_) {
    drop_target_->Release();
    drop_target_ = nullptr;
  }
}

void FlutterWindow::OnDestroy() {
  RevokeFileDropTarget();
  call_video_recorder_.StopAll();
  call_loopback_.Stop();
  rtmp_bridge_.Stop();
  camera_capture_.Stop();
  audio_capture_.Cancel();
  media_overlay_.Close();
  if (!is_secondary_window_) {
    notifications_.CloseAll();
    tray_.Destroy();
  }
  if (child_hwnd_ && orig_child_proc_) {
    SetWindowLongPtrW(child_hwnd_, GWLP_WNDPROC,
                      reinterpret_cast<LONG_PTR>(orig_child_proc_));
    RemovePropW(child_hwnd_, kChildOrigProcProp);
  }
  child_hwnd_ = nullptr;
  orig_child_proc_ = nullptr;
  window_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Handle custom borderless frame non-client layout, hit-testing, and window limits first.
  switch (message) {
    case kCallAudioChunkMessage:
      DrainCallAudioChunks();
      return 0;

    case kTrayCallbackMessage:
      if (!is_secondary_window_ && tray_.HandleTrayMessage(wparam, lparam)) {
        return 0;
      }
      break;

    case WM_ERASEBKGND:
      if (is_fullscreen_overlay_) {
        // 保留 DWM 每像素透明度，避免用实色刷覆盖造成视频查看器背景不透明。
        return 1;
      }
      break;

    case WM_COPYDATA: {
      const auto* cds = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
      if (cds && cds->dwData == 0x5948444C && cds->lpData && cds->cbData > 0 && cds->cbData < 4096) {
        std::string url(reinterpret_cast<const char*>(cds->lpData), cds->cbData);
        if (deep_link_channel_) {
          deep_link_channel_->InvokeMethod(
              "openDeepLink",
              std::make_unique<flutter::EncodableValue>(url));
        }
        return TRUE;
      }
      break;
    }

    case WM_SYSCOMMAND:
      if ((wparam & 0xFFF0) == SC_KEYMENU && lparam == 0) {
        // 屏蔽单独按 Alt / F10 进入系统菜单焦点模式，保留 Alt+Space / Alt+F4 等系统快捷键。
        return 0;
      }
      break;

    case WM_MENUCHAR:
      return MAKELRESULT(0, MNC_CLOSE);

    case WM_CLOSE:
      if (!is_secondary_window_ && !force_quit_ && tray_.ShouldHideOnClose()) {
        tray_.HideMainWindow();
        return 0;
      }
      break;

    case WM_NCCALCSIZE: {
      if (wparam == TRUE) {
        if (is_fullscreen_) {
          return 0;
        }
        auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
        if (IsZoomed(hwnd)) {
          HMONITOR monitor =
              MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
          MONITORINFO info{};
          info.cbSize = sizeof(info);
          if (monitor && GetMonitorInfoW(monitor, &info)) {
            RECT work = info.rcWork;
            if (EqualRect(&info.rcMonitor, &info.rcWork)) {
              if (IsAutoHideTaskbarPresent(ABE_BOTTOM, info.rcMonitor)) {
                work.bottom -= 1;
              } else if (IsAutoHideTaskbarPresent(ABE_TOP, info.rcMonitor)) {
                work.top += 1;
              } else if (IsAutoHideTaskbarPresent(ABE_LEFT, info.rcMonitor)) {
                work.left += 1;
              } else if (IsAutoHideTaskbarPresent(ABE_RIGHT, info.rcMonitor)) {
                work.right -= 1;
              }
            }
            params->rgrc[0] = work;
          }
        }
        return 0;
      }
      break;
    }

    case WM_NCACTIVATE:
      return TRUE;

    case WM_NCHITTEST: {
      if (!IsZoomed(hwnd)) {
        RECT win_rect{};
        GetWindowRect(hwnd, &win_rect);
        const int x = GET_X_LPARAM(lparam);
        const int y = GET_Y_LPARAM(lparam);
        const UINT dpi = WindowDpi(hwnd);
        const int border = MulDiv(6, static_cast<int>(dpi), 96);
        const int top_border = MulDiv(4, static_cast<int>(dpi), 96);
        const bool left = x >= win_rect.left && x < win_rect.left + border;
        const bool right = x <= win_rect.right && x > win_rect.right - border;
        const bool top = y >= win_rect.top && y < win_rect.top + top_border;
        const bool bottom =
            y <= win_rect.bottom && y > win_rect.bottom - border;
        if (top && left) return HTTOPLEFT;
        if (top && right) return HTTOPRIGHT;
        if (bottom && left) return HTBOTTOMLEFT;
        if (bottom && right) return HTBOTTOMRIGHT;
        if (top) return HTTOP;
        if (bottom) return HTBOTTOM;
        if (left) return HTLEFT;
        if (right) return HTRIGHT;
      }
      return HTCLIENT;
    }

    case WM_GETMINMAXINFO: {
      auto* mmi = reinterpret_cast<MINMAXINFO*>(lparam);
      const UINT dpi = WindowDpi(hwnd);
      mmi->ptMinTrackSize.x = MulDiv(380, static_cast<int>(dpi), 96);
      mmi->ptMinTrackSize.y = MulDiv(480, static_cast<int>(dpi), 96);
      return 0;
    }

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      if (custom_theme_applied_) {
        return 0;
      }
      break;

    case WM_ACTIVATE: {
      const bool active =
          (LOWORD(wparam) != WA_INACTIVE) && (HIWORD(wparam) == 0);
      NotifyFocusState(active);
      if (active && child_hwnd_ != nullptr) {
        SetFocus(child_hwnd_);
      }
      break;
    }

    case WM_SETFOCUS:
      if (!IsIconic(hwnd)) {
        NotifyFocusState(true);
        if (child_hwnd_ != nullptr) {
          SetFocus(child_hwnd_);
        }
      }
      break;

    case WM_SIZE:
      NotifyMaximizedState(hwnd);
      if (wparam == SIZE_MINIMIZED) {
        NotifyFocusState(false);
      } else if ((wparam == SIZE_RESTORED || wparam == SIZE_MAXIMIZED) &&
                 GetForegroundWindow() == hwnd) {
        NotifyFocusState(true);
        if (child_hwnd_ != nullptr) {
          SetFocus(child_hwnd_);
        }
      }
      break;
  }

  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
