#include "window_audio_capture.h"

#include <audioclient.h>
#include <audiopolicy.h>
#include <avrt.h>
#include <mmdeviceapi.h>
#include <psapi.h>
#include <roapi.h>

#include <algorithm>
#include <cmath>
#include <cstring>

#ifndef AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK
typedef enum AUDIOCLIENT_ACTIVATION_TYPE {
  AUDIOCLIENT_ACTIVATION_TYPE_DEFAULT = 0,
  AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK = 1,
} AUDIOCLIENT_ACTIVATION_TYPE;

typedef enum PROCESS_LOOPBACK_MODE {
  PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE = 0,
  PROCESS_LOOPBACK_MODE_EXCLUDE_TARGET_PROCESS_TREE = 1,
} PROCESS_LOOPBACK_MODE;

typedef struct AUDIOCLIENT_PROCESS_LOOPBACK_PARAMS {
  DWORD TargetProcessId;
  PROCESS_LOOPBACK_MODE ProcessLoopbackMode;
} AUDIOCLIENT_PROCESS_LOOPBACK_PARAMS;

typedef struct AUDIOCLIENT_ACTIVATION_PARAMS {
  AUDIOCLIENT_ACTIVATION_TYPE ActivationType;
  union {
    AUDIOCLIENT_PROCESS_LOOPBACK_PARAMS ProcessLoopbackParams;
  };
} AUDIOCLIENT_ACTIVATION_PARAMS;

#define VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK L"VAD\\Process_Loopback"
#endif

namespace {

std::wstring QueryProcessBaseName(DWORD pid) {
  if (pid == 0) return {};
  HANDLE proc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!proc) return {};
  wchar_t buf[MAX_PATH * 2] = {0};
  DWORD size = MAX_PATH * 2;
  std::wstring out;
  if (QueryFullProcessImageNameW(proc, 0, buf, &size) && size > 0) {
    std::wstring full(buf, size);
    const size_t pos = full.find_last_of(L"\\/");
    out = (pos == std::wstring::npos) ? full : full.substr(pos + 1);
  }
  CloseHandle(proc);
  return out;
}

std::wstring ToLower(std::wstring s) {
  std::transform(s.begin(), s.end(), s.begin(), [](wchar_t c) {
    return (c >= L'A' && c <= L'Z') ? static_cast<wchar_t>(c + 32) : c;
  });
  return s;
}

struct CoreWindowSearch {
  DWORD parent_pid = 0;
  HWND found_hwnd = nullptr;
  DWORD found_pid = 0;
};

BOOL CALLBACK EnumCoreWindowProc(HWND child, LPARAM lparam) {
  auto* ctx = reinterpret_cast<CoreWindowSearch*>(lparam);
  DWORD child_pid = 0;
  GetWindowThreadProcessId(child, &child_pid);
  if (child_pid == 0 || child_pid == ctx->parent_pid) {
    return TRUE;
  }
  wchar_t cls[128] = {0};
  GetClassNameW(child, cls, 128);
  if (wcscmp(cls, L"Windows.UI.Core.CoreWindow") == 0) {
    ctx->found_hwnd = child;
    ctx->found_pid = child_pid;
    return FALSE;
  }
  if (!ctx->found_hwnd) {
    ctx->found_hwnd = child;
    ctx->found_pid = child_pid;
  }
  return TRUE;
}

struct PidWindowSearch {
  DWORD target_pid = 0;
  HWND found = nullptr;
};

BOOL CALLBACK EnumTopWindowForPid(HWND hwnd, LPARAM lparam) {
  auto* ctx = reinterpret_cast<PidWindowSearch*>(lparam);
  if (!IsWindowVisible(hwnd)) return TRUE;
  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  if (pid == ctx->target_pid) {
    ctx->found = hwnd;
    return FALSE;
  }
  return TRUE;
}

// 枚举当前默认渲染设备上的活跃 WASAPI 音频会话 PID。
std::vector<DWORD> CollectActiveAudioSessionPids() {
  std::vector<DWORD> pids;
  IMMDeviceEnumerator* enumerator = nullptr;
  IMMDevice* device = nullptr;
  IAudioSessionManager2* manager = nullptr;
  IAudioSessionEnumerator* sessions = nullptr;

  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                CLSCTX_ALL, IID_PPV_ARGS(&enumerator));
  if (SUCCEEDED(hr) && enumerator) {
    hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
  }
  if (SUCCEEDED(hr) && device) {
    hr = device->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL, nullptr,
                          reinterpret_cast<void**>(&manager));
  }
  if (SUCCEEDED(hr) && manager) {
    hr = manager->GetSessionEnumerator(&sessions);
  }
  if (SUCCEEDED(hr) && sessions) {
    int count = 0;
    if (SUCCEEDED(sessions->GetCount(&count))) {
      for (int i = 0; i < count; ++i) {
        IAudioSessionControl* ctrl = nullptr;
        if (FAILED(sessions->GetSession(i, &ctrl)) || !ctrl) continue;
        AudioSessionState state = AudioSessionStateInactive;
        ctrl->GetState(&state);
        IAudioSessionControl2* ctrl2 = nullptr;
        if (SUCCEEDED(ctrl->QueryInterface(IID_PPV_ARGS(&ctrl2))) && ctrl2) {
          DWORD spid = 0;
          if (SUCCEEDED(ctrl2->GetProcessId(&spid)) && spid != 0 &&
              state != AudioSessionStateExpired) {
            pids.push_back(spid);
          }
          ctrl2->Release();
        }
        ctrl->Release();
      }
    }
  }
  if (sessions) sessions->Release();
  if (manager) manager->Release();
  if (device) device->Release();
  if (enumerator) enumerator->Release();
  return pids;
}

class LoopbackActivationHandler
    : public IActivateAudioInterfaceCompletionHandler {
 public:
  LoopbackActivationHandler()
      : event_(CreateEventW(nullptr, FALSE, FALSE, nullptr)) {}
  ~LoopbackActivationHandler() {
    if (event_) CloseHandle(event_);
    if (client_) client_->Release();
  }

  HRESULT STDMETHODCALLTYPE
  ActivateCompleted(IActivateAudioInterfaceAsyncOperation* op) override {
    IUnknown* unk = nullptr;
    op->GetActivateResult(&result_, &unk);
    if (SUCCEEDED(result_) && unk) {
      unk->QueryInterface(IID_PPV_ARGS(&client_));
      unk->Release();
    }
    if (event_) SetEvent(event_);
    return S_OK;
  }

  ULONG STDMETHODCALLTYPE AddRef() override {
    return InterlockedIncrement(&ref_);
  }

  ULONG STDMETHODCALLTYPE Release() override {
    const ULONG r = InterlockedDecrement(&ref_);
    if (r == 0) delete this;
    return r;
  }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
    static const GUID kIAgileObject = {
        0x94ea2b94,
        0xe9cc,
        0x49e0,
        {0xc0, 0xff, 0xee, 0x64, 0xca, 0x8f, 0x5b, 0x90}};
    if (riid == IID_IUnknown ||
        riid == __uuidof(IActivateAudioInterfaceCompletionHandler) ||
        riid == kIAgileObject) {
      *ppv = static_cast<IActivateAudioInterfaceCompletionHandler*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  HANDLE event_ = nullptr;
  IAudioClient* client_ = nullptr;
  HRESULT result_ = E_FAIL;

 private:
  LONG ref_ = 1;
};

int16_t FloatToI16(float v) {
  if (v > 1.0f) v = 1.0f;
  if (v < -1.0f) v = -1.0f;
  return static_cast<int16_t>(v * 32767.0f);
}

}  // namespace

WindowAudioTarget ResolveWindowAudioTarget(HWND hwnd) {
  WindowAudioTarget info;
  if (!hwnd || !IsWindow(hwnd)) return info;

  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  info.top_pid = pid;
  info.resolved_pid = pid;
  info.resolved_hwnd = hwnd;
  info.process_name = QueryProcessBaseName(pid);

  wchar_t cls[128] = {0};
  GetClassNameW(hwnd, cls, 128);
  // RTMP 独立桥接画布进程自身负责渲染伴音（含非默认设备静音传输），绝不重定向到主界面同名的 yunhugram.exe。
  if (wcscmp(cls, L"YunhugramRtmpCanvas") == 0) {
    info.has_active_session = true;
    info.needs_custom_bridge = false;
    return info;
  }
  const std::wstring lower_exe = ToLower(info.process_name);
  if (wcscmp(cls, L"ApplicationFrameWindow") == 0 ||
      lower_exe == L"applicationframehost.exe") {
    CoreWindowSearch search;
    search.parent_pid = pid;
    EnumChildWindows(hwnd, EnumCoreWindowProc,
                     reinterpret_cast<LPARAM>(&search));
    if (search.found_pid != 0) {
      info.is_uwp = true;
      info.resolved_pid = search.found_pid;
      info.resolved_hwnd = search.found_hwnd ? search.found_hwnd : hwnd;
      const std::wstring uwp_name = QueryProcessBaseName(search.found_pid);
      if (!uwp_name.empty()) {
        info.process_name = uwp_name;
      }
    }
  }

  const auto active_pids = CollectActiveAudioSessionPids();
  for (DWORD spid : active_pids) {
    if (spid == info.resolved_pid) {
      info.has_active_session = true;
      break;
    }
  }

  // 若顶层窗口自身进程暂无活跃音频会话，尝试匹配同可执行文件名的兄弟发声进程。
  if (!info.has_active_session && !info.process_name.empty()) {
    const std::wstring target_exe = ToLower(info.process_name);
    for (DWORD spid : active_pids) {
      if (ToLower(QueryProcessBaseName(spid)) == target_exe) {
        info.resolved_pid = spid;
        info.has_active_session = true;
        PidWindowSearch ws;
        ws.target_pid = spid;
        EnumWindows(EnumTopWindowForPid, reinterpret_cast<LPARAM>(&ws));
        if (ws.found) {
          info.resolved_hwnd = ws.found;
        }
        break;
      }
    }
  }

  info.needs_custom_bridge =
      (info.resolved_pid != 0 && info.resolved_pid != info.top_pid);
  return info;
}

WindowsLoopbackCapture::~WindowsLoopbackCapture() { Stop(); }

bool WindowsLoopbackCapture::Start(DWORD target_pid, bool include_tree,
                                   ChunkCallback on_chunk) {
  Stop();
  if (target_pid == 0 || !on_chunk) return false;
  std::lock_guard<std::mutex> lock(mutex_);
  stop_event_ = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (!stop_event_) return false;
  running_.store(true, std::memory_order_release);
  thread_ = std::thread(&WindowsLoopbackCapture::RunLoop, this, target_pid,
                        include_tree, std::move(on_chunk));
  return true;
}

void WindowsLoopbackCapture::Stop() {
  running_.store(false, std::memory_order_release);
  {
    std::lock_guard<std::mutex> lock(mutex_);
    if (stop_event_) {
      SetEvent(stop_event_);
    }
  }
  if (thread_.joinable()) {
    thread_.join();
  }
  std::lock_guard<std::mutex> lock(mutex_);
  if (stop_event_) {
    CloseHandle(stop_event_);
    stop_event_ = nullptr;
  }
}

void WindowsLoopbackCapture::RunLoop(DWORD target_pid, bool include_tree,
                                     ChunkCallback on_chunk) {
  const HRESULT ro_hr = RoInitialize(RO_INIT_MULTITHREADED);
  const bool ro_inited = SUCCEEDED(ro_hr);

  auto* handler = new LoopbackActivationHandler();
  AUDIOCLIENT_ACTIVATION_PARAMS ap{};
  ap.ActivationType = AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK;
  ap.ProcessLoopbackParams.TargetProcessId = target_pid;
  ap.ProcessLoopbackParams.ProcessLoopbackMode =
      include_tree ? PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE
                   : PROCESS_LOOPBACK_MODE_EXCLUDE_TARGET_PROCESS_TREE;

  PROPVARIANT pv;
  PropVariantInit(&pv);
  pv.vt = VT_BLOB;
  pv.blob.cbSize = sizeof(ap);
  pv.blob.pBlobData = reinterpret_cast<BYTE*>(&ap);

  IActivateAudioInterfaceAsyncOperation* async_op = nullptr;
  IAudioClient* audio_client = nullptr;
  IAudioCaptureClient* capture_client = nullptr;
  HANDLE sample_event = nullptr;

  HRESULT hr = ActivateAudioInterfaceAsync(
      VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK, __uuidof(IAudioClient), &pv,
      handler, &async_op);
  if (SUCCEEDED(hr) && handler->event_) {
    WaitForSingleObject(handler->event_, 4000);
    if (SUCCEEDED(handler->result_) && handler->client_) {
      audio_client = handler->client_;
      audio_client->AddRef();
    }
  }
  if (async_op) async_op->Release();
  handler->Release();

  if (!audio_client) {
    // 若系统不支持按进程回环捕获，自动回退到默认输出设备回环采集。
    IMMDeviceEnumerator* fb_enum = nullptr;
    IMMDevice* fb_dev = nullptr;
    if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                   CLSCTX_ALL, IID_PPV_ARGS(&fb_enum))) &&
        fb_enum) {
      if (SUCCEEDED(fb_enum->GetDefaultAudioEndpoint(eRender, eConsole,
                                                     &fb_dev)) &&
          fb_dev) {
        fb_dev->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                         reinterpret_cast<void**>(&audio_client));
        fb_dev->Release();
      }
      fb_enum->Release();
    }
  }

  if (!audio_client) {
    running_.store(false, std::memory_order_release);
    if (ro_inited) RoUninitialize();
    return;
  }

  // 进程回环接口固定请求 48kHz 立体声 16-bit PCM，简化跨模块录音混音。
  WAVEFORMATEX wf{};
  wf.wFormatTag = WAVE_FORMAT_PCM;
  wf.nChannels = 2;
  wf.nSamplesPerSec = 48000;
  wf.wBitsPerSample = 16;
  wf.nBlockAlign = (wf.nChannels * wf.wBitsPerSample) / 8;
  wf.nAvgBytesPerSec = wf.nSamplesPerSec * wf.nBlockAlign;

  bool is_float = false;
  hr = audio_client->Initialize(
      AUDCLNT_SHAREMODE_SHARED,
      AUDCLNT_STREAMFLAGS_LOOPBACK | AUDCLNT_STREAMFLAGS_EVENTCALLBACK |
          AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
          AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
      200000, 0, &wf, nullptr);
  if (FAILED(hr)) {
    // 回退 IEEE Float 48kHz 立体声
    WAVEFORMATEXTENSIBLE wfe{};
    wfe.Format.wFormatTag = WAVE_FORMAT_EXTENSIBLE;
    wfe.Format.nChannels = 2;
    wfe.Format.nSamplesPerSec = 48000;
    wfe.Format.wBitsPerSample = 32;
    wfe.Format.nBlockAlign = 8;
    wfe.Format.nAvgBytesPerSec = 48000 * 8;
    wfe.Format.cbSize = sizeof(WAVEFORMATEXTENSIBLE) - sizeof(WAVEFORMATEX);
    wfe.Samples.wValidBitsPerSample = 32;
    wfe.dwChannelMask = SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT;
    wfe.SubFormat = KSDATAFORMAT_SUBTYPE_IEEE_FLOAT;
    is_float = true;
    hr = audio_client->Initialize(
        AUDCLNT_SHAREMODE_SHARED,
        AUDCLNT_STREAMFLAGS_LOOPBACK | AUDCLNT_STREAMFLAGS_EVENTCALLBACK |
            AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
            AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
        200000, 0, reinterpret_cast<WAVEFORMATEX*>(&wfe), nullptr);
  }

  sample_event = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  if (SUCCEEDED(hr) && sample_event) {
    hr = audio_client->SetEventHandle(sample_event);
  }
  if (SUCCEEDED(hr)) {
    hr = audio_client->GetService(IID_PPV_ARGS(&capture_client));
  }
  if (SUCCEEDED(hr)) {
    hr = audio_client->Start();
  }

  if (SUCCEEDED(hr) && capture_client) {
    std::vector<int16_t> batch;
    batch.reserve(4800 * 2);
    const size_t flush_threshold = 4800 * 2;  // 100ms 48kHz stereo
    HANDLE waits[2] = {stop_event_, sample_event};
    ULONGLONG last_emit_ms = GetTickCount64();

    while (running_.load(std::memory_order_acquire)) {
      const DWORD wr = WaitForMultipleObjects(2, waits, FALSE, 80);
      if (wr == WAIT_OBJECT_0 || !running_.load(std::memory_order_acquire)) {
        break;
      }
      UINT32 pkt_frames = 0;
      bool got_packet = false;
      while (SUCCEEDED(capture_client->GetNextPacketSize(&pkt_frames)) &&
             pkt_frames > 0) {
        got_packet = true;
        BYTE* data = nullptr;
        UINT32 num_frames = 0;
        DWORD flags = 0;
        if (FAILED(capture_client->GetBuffer(&data, &num_frames, &flags,
                                             nullptr, nullptr))) {
          break;
        }
        const size_t total_samples = static_cast<size_t>(num_frames) * 2;
        if ((flags & AUDCLNT_BUFFERFLAGS_SILENT) || !data) {
          batch.insert(batch.end(), total_samples, 0);
        } else if (is_float) {
          const auto* fptr = reinterpret_cast<const float*>(data);
          for (size_t i = 0; i < total_samples; ++i) {
            batch.push_back(FloatToI16(fptr[i]));
          }
        } else {
          const auto* iptr = reinterpret_cast<const int16_t*>(data);
          batch.insert(batch.end(), iptr, iptr + total_samples);
        }
        capture_client->ReleaseBuffer(num_frames);

        if (batch.size() >= flush_threshold) {
          on_chunk(batch.data(), batch.size(), 48000, 2);
          batch.clear();
          last_emit_ms = GetTickCount64();
        }
      }
      if (!got_packet) {
        const ULONGLONG now_ms = GetTickCount64();
        if (now_ms >= last_emit_ms + 100) {
          const size_t missing = flush_threshold > batch.size()
                                     ? (flush_threshold - batch.size())
                                     : 0;
          if (missing > 0) {
            batch.insert(batch.end(), missing, 0);
          }
          on_chunk(batch.data(), batch.size(), 48000, 2);
          batch.clear();
          last_emit_ms = now_ms;
        }
      }
    }
    if (!batch.empty()) {
      on_chunk(batch.data(), batch.size(), 48000, 2);
    }
    audio_client->Stop();
  }

  if (capture_client) capture_client->Release();
  if (sample_event) CloseHandle(sample_event);
  audio_client->Release();
  running_.store(false, std::memory_order_release);
  if (ro_inited) RoUninitialize();
}
