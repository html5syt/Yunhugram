#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <audioclient.h>
#include <mmdeviceapi.h>
#include <shobjidl.h>

#include "rtmp_bridge.h"
#include "rtmp_video_decoder.h"

#include <algorithm>
#include <atomic>
#include <condition_variable>
#include <cstdio>
#include <cstring>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace {

constexpr UINT kMsgNewFrame = WM_APP + 1;
constexpr UINT kMsgStreamClosed = WM_APP + 2;

struct AudioChunk {
  uint32_t sample_rate = 48000;
  uint32_t channels = 2;
  std::vector<int16_t> samples;
};

struct EncodedVideoUnit {
  uint8_t codec_kind = 3;  // 3 = H.264, 4 = HEVC(H.265)
  uint32_t hint_w = 0;
  uint32_t hint_h = 0;
  bool keyframe = false;
  std::vector<uint8_t> annex_b;
};

struct BridgeCanvasState {
  HWND hwnd = nullptr;
  std::mutex frame_mutex;
  uint32_t width = 0;
  uint32_t height = 0;
  std::vector<uint8_t> bgra;

  std::mutex audio_mutex;
  std::condition_variable audio_cv;
  std::deque<AudioChunk> audio_queue;

  std::mutex video_mutex;
  std::condition_variable video_cv;
  std::deque<EncodedVideoUnit> video_queue;

  std::atomic<bool> running{true};
  std::atomic<bool> paint_pending{false};
  bool audio_only = false;
  bool silent_local = true;

  HDC mem_dc = nullptr;
  HBITMAP dib_bmp = nullptr;
  HGDIOBJ old_bmp = nullptr;
  void* dib_bits = nullptr;
  uint32_t dib_w = 0;
  uint32_t dib_h = 0;
};

void ReleaseDibResources(BridgeCanvasState* st) {
  if (!st) return;
  if (st->mem_dc) {
    if (st->old_bmp) {
      SelectObject(st->mem_dc, st->old_bmp);
      st->old_bmp = nullptr;
    }
    DeleteDC(st->mem_dc);
    st->mem_dc = nullptr;
  }
  if (st->dib_bmp) {
    DeleteObject(st->dib_bmp);
    st->dib_bmp = nullptr;
  }
  st->dib_bits = nullptr;
  st->dib_w = 0;
  st->dib_h = 0;
}

bool EnsureDibSurface(BridgeCanvasState* st, HDC ref_dc, uint32_t w, uint32_t h) {
  if (!st || w == 0 || h == 0) return false;
  if (st->mem_dc && st->dib_bmp && st->dib_bits && st->dib_w == w && st->dib_h == h) {
    return true;
  }
  ReleaseDibResources(st);
  st->mem_dc = CreateCompatibleDC(ref_dc);
  if (!st->mem_dc) return false;
  BITMAPINFO bmi{};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = static_cast<LONG>(w);
  bmi.bmiHeader.biHeight = -static_cast<LONG>(h);
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;
  st->dib_bmp = CreateDIBSection(st->mem_dc, &bmi, DIB_RGB_COLORS, &st->dib_bits, nullptr, 0);
  if (!st->dib_bmp || !st->dib_bits) {
    ReleaseDibResources(st);
    return false;
  }
  st->old_bmp = SelectObject(st->mem_dc, st->dib_bmp);
  st->dib_w = w;
  st->dib_h = h;
  return true;
}

bool PaintLatestFrameToDc(BridgeCanvasState* st, HDC hdc, HWND hwnd) {
  if (!hdc || !hwnd) return false;
  RECT rc{};
  GetClientRect(hwnd, &rc);
  const int cw = std::max<int>(1, rc.right - rc.left);
  const int ch = std::max<int>(1, rc.bottom - rc.top);
  bool painted = false;
  if (st) {
    std::lock_guard<std::mutex> lock(st->frame_mutex);
    if (st->width > 0 && st->height > 0 &&
        st->bgra.size() >= static_cast<size_t>(st->width) * st->height * 4 &&
        EnsureDibSurface(st, hdc, st->width, st->height)) {
      std::memcpy(st->dib_bits, st->bgra.data(),
                  static_cast<size_t>(st->width) * st->height * 4);
      if (cw == static_cast<int>(st->width) &&
          ch == static_cast<int>(st->height)) {
        BitBlt(hdc, 0, 0, cw, ch, st->mem_dc, 0, 0, SRCCOPY);
      } else {
        SetStretchBltMode(hdc, COLORONCOLOR);
        StretchBlt(hdc, 0, 0, cw, ch, st->mem_dc, 0, 0,
                   static_cast<int>(st->width),
                   static_cast<int>(st->height), SRCCOPY);
      }
      painted = true;
    }
  }
  if (!painted) {
    HBRUSH brush = CreateSolidBrush(RGB(14, 19, 25));
    FillRect(hdc, &rc, brush);
    DeleteObject(brush);
  }
  return painted;
}

bool RecvExact(SOCKET sock, void* buf, size_t len) {
  auto* p = static_cast<char*>(buf);
  size_t got = 0;
  while (got < len) {
    const int n = recv(sock, p + got, static_cast<int>(len - got), 0);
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

SOCKET ConnectLoopbackChannel(uint16_t port, const std::string& hello_line,
                              int rcvbuf_bytes) {
  SOCKET sock = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (sock == INVALID_SOCKET) return INVALID_SOCKET;

  sockaddr_in addr{};
  addr.sin_family = AF_INET;
  addr.sin_port = htons(port);
  inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr);

  const int nodelay = 1;
  setsockopt(sock, IPPROTO_TCP, TCP_NODELAY,
             reinterpret_cast<const char*>(&nodelay), sizeof(nodelay));
  setsockopt(sock, SOL_SOCKET, SO_RCVBUF,
             reinterpret_cast<const char*>(&rcvbuf_bytes), sizeof(rcvbuf_bytes));

  if (connect(sock, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) {
    closesocket(sock);
    return INVALID_SOCKET;
  }
  send(sock, hello_line.data(), static_cast<int>(hello_line.size()), 0);
  return sock;
}

void HideFromTaskbar(HWND hwnd) {
  ITaskbarList* taskbar = nullptr;
  if (SUCCEEDED(CoCreateInstance(CLSID_TaskbarList, nullptr, CLSCTX_INPROC_SERVER,
                                 IID_PPV_ARGS(&taskbar))) &&
      taskbar) {
    if (SUCCEEDED(taskbar->HrInit())) {
      taskbar->DeleteTab(hwnd);
    }
    taskbar->Release();
  }
}

LRESULT CALLBACK BridgeWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  auto* st =
      reinterpret_cast<BridgeCanvasState*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  switch (msg) {
    case kMsgNewFrame: {
      if (st) {
        st->paint_pending.store(false, std::memory_order_release);
        if (st->audio_only) return 0;
        uint32_t w = 0;
        uint32_t h = 0;
        {
          std::lock_guard<std::mutex> lock(st->frame_mutex);
          w = st->width;
          h = st->height;
        }
        if (w >= 16 && h >= 16) {
          const int tw = static_cast<int>(w);
          const int th = static_cast<int>(h);
          RECT rc{};
          GetClientRect(hwnd, &rc);
          if ((rc.right - rc.left) != tw || (rc.bottom - rc.top) != th) {
            SetWindowPos(hwnd, HWND_BOTTOM, 0, 0, tw, th,
                         SWP_NOMOVE | SWP_NOACTIVATE);
          }
        }
        // 直接向窗口 DC 刷新 DWM 重定向表面，确保离屏窗口在 Windows 跳过 WM_PAINT 时仍有最新画面。
        HDC hdc = GetDC(hwnd);
        if (hdc) {
          PaintLatestFrameToDc(st, hdc, hwnd);
          ReleaseDC(hwnd, hdc);
        }
        InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    }
    case kMsgStreamClosed:
      DestroyWindow(hwnd);
      return 0;
    case WM_PRINTCLIENT: {
      HDC hdc = reinterpret_cast<HDC>(wp);
      if (hdc) PaintLatestFrameToDc(st, hdc, hwnd);
      return 0;
    }
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC hdc = BeginPaint(hwnd, &ps);
      PaintLatestFrameToDc(st, hdc, hwnd);
      EndPaint(hwnd, &ps);
      return 0;
    }
    case WM_ERASEBKGND:
      return 1;
    case WM_DESTROY:
      ReleaseDibResources(st);
      PostQuitMessage(0);
      return 0;
    default:
      return DefWindowProcW(hwnd, msg, wp, lp);
  }
}

void RunWasapiRenderThread(BridgeCanvasState* st) {
  SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_TIME_CRITICAL);
  CoInitializeEx(nullptr, COINIT_MULTITHREADED);

  IMMDeviceEnumerator* enumerator = nullptr;
  IMMDevice* device = nullptr;
  IAudioClient* audio_client = nullptr;
  IAudioRenderClient* render_client = nullptr;
  uint32_t active_sr = 0;
  uint32_t active_ch = 0;
  UINT32 buffer_frames = 0;
  bool force_default_endpoint = false;
  bool using_non_default = false;

  auto release_audio = [&]() {
    if (audio_client) audio_client->Stop();
    if (render_client) {
      render_client->Release();
      render_client = nullptr;
    }
    if (audio_client) {
      audio_client->Release();
      audio_client = nullptr;
    }
    if (device) {
      device->Release();
      device = nullptr;
    }
    active_sr = 0;
    active_ch = 0;
    buffer_frames = 0;
  };

  CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                   IID_PPV_ARGS(&enumerator));

  while (st->running.load(std::memory_order_acquire)) {
    AudioChunk chunk;
    {
      std::unique_lock<std::mutex> lock(st->audio_mutex);
      st->audio_cv.wait(lock, [&]() {
        return !st->running.load(std::memory_order_acquire) ||
               !st->audio_queue.empty();
      });
      if (!st->running.load(std::memory_order_acquire)) break;
      chunk = std::move(st->audio_queue.front());
      st->audio_queue.pop_front();
    }

    if (chunk.samples.empty() || chunk.channels == 0 || !enumerator) continue;

    if (!audio_client || active_sr != chunk.sample_rate ||
        active_ch != chunk.channels) {
      release_audio();

      WAVEFORMATEX wfx{};
      wfx.wFormatTag = WAVE_FORMAT_PCM;
      wfx.nChannels = static_cast<WORD>(chunk.channels);
      wfx.nSamplesPerSec = chunk.sample_rate;
      wfx.wBitsPerSample = 16;
      wfx.nBlockAlign = wfx.nChannels * 2;
      wfx.nAvgBytesPerSec = wfx.nSamplesPerSec * wfx.nBlockAlign;

      auto try_init_on_device = [&](IMMDevice* candidate) -> bool {
        if (!candidate) return false;
        IAudioClient* ac = nullptr;
        if (FAILED(candidate->Activate(__uuidof(IAudioClient), CLSCTX_ALL,
                                       nullptr,
                                       reinterpret_cast<void**>(&ac))) ||
            !ac) {
          return false;
        }
        const DWORD flags = AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
                            AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY;
        if (FAILED(ac->Initialize(AUDCLNT_SHAREMODE_SHARED, flags, 1200000, 0,
                                  &wfx, nullptr))) {
          ac->Release();
          return false;
        }
        UINT32 bf = 0;
        IAudioRenderClient* rc = nullptr;
        if (FAILED(ac->GetBufferSize(&bf)) ||
            FAILED(ac->GetService(IID_PPV_ARGS(&rc))) || !rc ||
            FAILED(ac->Start())) {
          if (rc) rc->Release();
          ac->Release();
          return false;
        }
        candidate->AddRef();
        device = candidate;
        audio_client = ac;
        render_client = rc;
        buffer_frames = bf;
        active_sr = chunk.sample_rate;
        active_ch = chunk.channels;
        return true;
      };

      bool initialized = false;
      using_non_default = false;
      if (st->silent_local && !force_default_endpoint) {
        std::wstring default_id;
        IMMDevice* def_dev = nullptr;
        if (SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eRender, eConsole,
                                                          &def_dev)) &&
            def_dev) {
          LPWSTR id_str = nullptr;
          if (SUCCEEDED(def_dev->GetId(&id_str)) && id_str) {
            default_id = id_str;
            CoTaskMemFree(id_str);
          }
          def_dev->Release();
        }
        IMMDeviceCollection* col = nullptr;
        if (SUCCEEDED(enumerator->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE,
                                                     &col)) &&
            col) {
          UINT count = 0;
          col->GetCount(&count);
          for (UINT i = 0; i < count && !initialized; ++i) {
            IMMDevice* cand = nullptr;
            if (SUCCEEDED(col->Item(i, &cand)) && cand) {
              bool is_default = false;
              LPWSTR cid = nullptr;
              if (SUCCEEDED(cand->GetId(&cid)) && cid) {
                is_default = (!default_id.empty() && default_id == cid);
                CoTaskMemFree(cid);
              }
              if (!is_default) {
                initialized = try_init_on_device(cand);
                if (initialized) using_non_default = true;
              }
              cand->Release();
            }
          }
          col->Release();
        }
      }

      if (!initialized) {
        IMMDevice* def_dev = nullptr;
        if (SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eRender, eConsole,
                                                          &def_dev)) &&
            def_dev) {
          initialized = try_init_on_device(def_dev);
          def_dev->Release();
        }
      }

      if (!initialized) {
        Sleep(20);
        continue;
      }
    }

    const size_t total_frames = chunk.samples.size() / active_ch;
    size_t offset = 0;
    int stall_ticks = 0;
    while (offset < total_frames && st->running.load(std::memory_order_acquire)) {
      UINT32 padding = 0;
      if (FAILED(audio_client->GetCurrentPadding(&padding))) {
        if (using_non_default) force_default_endpoint = true;
        release_audio();
        break;
      }
      if (padding >= buffer_frames) {
        if (++stall_ticks >= 80 && using_non_default) {
          force_default_endpoint = true;
          release_audio();
          break;
        }
        Sleep(3);
        continue;
      }
      stall_ticks = 0;
      const UINT32 avail = buffer_frames - padding;
      const UINT32 to_write =
          static_cast<UINT32>(std::min<size_t>(avail, total_frames - offset));
      BYTE* dst = nullptr;
      if (FAILED(render_client->GetBuffer(to_write, &dst)) || !dst) {
        if (using_non_default) force_default_endpoint = true;
        release_audio();
        break;
      }
      std::memcpy(dst, chunk.samples.data() + offset * active_ch,
                  static_cast<size_t>(to_write) * active_ch * sizeof(int16_t));
      render_client->ReleaseBuffer(to_write, 0);
      offset += to_write;
    }
  }

  release_audio();
  if (enumerator) enumerator->Release();
  CoUninitialize();
}

void RunAudioTcpThread(BridgeCanvasState* st, uint16_t port,
                       std::string chat_id) {
  SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_TIME_CRITICAL);
  SOCKET sock =
      ConnectLoopbackChannel(port, chat_id + " audio\n", 1 * 1024 * 1024);
  if (sock == INVALID_SOCKET) {
    if (st->audio_only && st->hwnd) {
      PostMessageW(st->hwnd, kMsgStreamClosed, 0, 0);
    }
    return;
  }

  uint8_t hdr[14];
  std::vector<uint8_t> body;
  while (st->running.load(std::memory_order_acquire)) {
    if (!RecvExact(sock, hdr, sizeof(hdr))) break;
    if (hdr[0] != 0x59) break;
    const uint8_t kind = hdr[1];
    const uint32_t a = ReadU32LE(hdr + 2);
    const uint32_t b = ReadU32LE(hdr + 6);
    const uint32_t len = ReadU32LE(hdr + 10);
    if (len == 0 || len > 16 * 1024 * 1024) break;
    body.resize(len);
    if (!RecvExact(sock, body.data(), len)) break;

    if (kind == 2) {
      AudioChunk chunk;
      chunk.sample_rate = a;
      chunk.channels = b;
      chunk.samples.resize(len / 2);
      std::memcpy(chunk.samples.data(), body.data(), (len / 2) * 2);
      {
        std::lock_guard<std::mutex> lock(st->audio_mutex);
        if (st->audio_queue.size() > 48) {
          st->audio_queue.pop_front();
        }
        st->audio_queue.push_back(std::move(chunk));
      }
      st->audio_cv.notify_one();
    }
  }

  closesocket(sock);
  if (st->audio_only) {
    st->running.store(false, std::memory_order_release);
    st->audio_cv.notify_all();
    if (st->hwnd) PostMessageW(st->hwnd, kMsgStreamClosed, 0, 0);
  }
}

void RunVideoDecodeThread(BridgeCanvasState* st) {
  rtmp_detail::MfVideoDecoder decoder;
  std::vector<uint8_t> decoded_bgra;

  while (st->running.load(std::memory_order_acquire)) {
    EncodedVideoUnit unit;
    {
      std::unique_lock<std::mutex> lock(st->video_mutex);
      st->video_cv.wait(lock, [&]() {
        return !st->running.load(std::memory_order_acquire) ||
               !st->video_queue.empty();
      });
      if (!st->running.load(std::memory_order_acquire)) break;
      unit = std::move(st->video_queue.front());
      st->video_queue.pop_front();
    }

    uint32_t dw = 0, dh = 0;
    if (decoder.Decode(unit.codec_kind, unit.annex_b.data(),
                       unit.annex_b.size(), unit.hint_w, unit.hint_h,
                       unit.keyframe, &dw, &dh, &decoded_bgra) &&
        dw > 0 && dh > 0) {
      {
        std::lock_guard<std::mutex> lock(st->frame_mutex);
        st->width = dw;
        st->height = dh;
        st->bgra.swap(decoded_bgra);
      }
      if (!st->paint_pending.exchange(true, std::memory_order_acq_rel)) {
        PostMessageW(st->hwnd, kMsgNewFrame, 0, 0);
      }
    }
  }
}

void RunVideoTcpThread(BridgeCanvasState* st, uint16_t port,
                       std::string chat_id) {
  SOCKET sock =
      ConnectLoopbackChannel(port, chat_id + " video\n", 8 * 1024 * 1024);
  if (sock == INVALID_SOCKET) {
    if (st->hwnd) PostMessageW(st->hwnd, kMsgStreamClosed, 0, 0);
    return;
  }

  uint8_t hdr[14];
  std::vector<uint8_t> body;
  while (st->running.load(std::memory_order_acquire)) {
    if (!RecvExact(sock, hdr, sizeof(hdr))) break;
    if (hdr[0] != 0x59) break;
    const uint8_t kind = hdr[1];
    const uint32_t a = ReadU32LE(hdr + 2);
    const uint32_t b = ReadU32LE(hdr + 6);
    const uint32_t len = ReadU32LE(hdr + 10);
    if (len == 0 || len > 256 * 1024 * 1024) break;
    body.resize(len);
    if (!RecvExact(sock, body.data(), len)) break;

    if (kind == 1) {
      if (a > 0 && b > 0 && len >= static_cast<size_t>(a) * b * 4) {
        {
          std::lock_guard<std::mutex> lock(st->frame_mutex);
          st->width = a;
          st->height = b;
          st->bgra.swap(body);
        }
        if (!st->paint_pending.exchange(true, std::memory_order_acq_rel)) {
          PostMessageW(st->hwnd, kMsgNewFrame, 0, 0);
        }
      }
    } else if (kind == 3 || kind == 4) {
      EncodedVideoUnit unit;
      unit.codec_kind = kind;
      unit.hint_w = a;
      unit.keyframe = (b & 0x80000000u) != 0;
      unit.hint_h = b & 0x7fffffffu;
      unit.annex_b.swap(body);
      {
        std::lock_guard<std::mutex> lock(st->video_mutex);
        if (unit.keyframe && st->video_queue.size() > 16) {
          st->video_queue.clear();
        }
        st->video_queue.push_back(std::move(unit));
      }
      st->video_cv.notify_one();
    }
  }

  closesocket(sock);
  st->running.store(false, std::memory_order_release);
  st->audio_cv.notify_all();
  st->video_cv.notify_all();
  if (st->hwnd) PostMessageW(st->hwnd, kMsgStreamClosed, 0, 0);
}

}  // namespace

int RunRtmpBridgeHelper(uint16_t port, const std::string& chat_id,
                        bool audio_only, bool silent_local) {
  if (HMODULE u32 = GetModuleHandleW(L"user32.dll")) {
    using SetDpiFn = BOOL(WINAPI*)(DPI_AWARENESS_CONTEXT);
    if (auto fn = reinterpret_cast<SetDpiFn>(
            GetProcAddress(u32, "SetProcessDpiAwarenessContext"))) {
      fn(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    }
  }
  WSADATA wsa{};
  if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) return 1;

  HINSTANCE hinst = GetModuleHandleW(nullptr);
  constexpr wchar_t kClassName[] = L"YunhugramRtmpCanvas";

  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = BridgeWndProc;
  wc.hInstance = hinst;
  wc.lpszClassName = kClassName;
  RegisterClassExW(&wc);

  // 将无边框采集窗置于屏幕内底层（不抢焦点、不在任务栏显示），
  // 避免 Windows 11 DWM 停止合成完全处于虚拟桌面外的窗口导致远程只有声音没有视频。
  const int screen_x = GetSystemMetrics(SM_XVIRTUALSCREEN);
  const int screen_y = GetSystemMetrics(SM_YVIRTUALSCREEN);
  const int init_w = audio_only ? 64 : 1280;
  const int init_h = audio_only ? 64 : 720;
  HWND hwnd = CreateWindowExW(
      WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT, kClassName,
      L"Yunhugram RTMP Stream", WS_POPUP | WS_VISIBLE, screen_x, screen_y,
      init_w, init_h, nullptr, nullptr, hinst, nullptr);
  if (hwnd) {
    SetWindowPos(hwnd, HWND_BOTTOM, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
  }
  if (!hwnd) {
    WSACleanup();
    return 1;
  }

  HideFromTaskbar(hwnd);

  BridgeCanvasState state;
  state.hwnd = hwnd;
  state.audio_only = audio_only;
  state.silent_local = silent_local;
  SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(&state));
  ShowWindow(hwnd, SW_SHOWNOACTIVATE);
  UpdateWindow(hwnd);

  const unsigned long long hwnd_val =
      static_cast<unsigned long long>(reinterpret_cast<uintptr_t>(hwnd));
  char line[64];
  const int n = std::snprintf(line, sizeof(line), "HWND=%llu\n", hwnd_val);
  HANDLE h_out = GetStdHandle(STD_OUTPUT_HANDLE);
  if (h_out && h_out != INVALID_HANDLE_VALUE && n > 0) {
    DWORD written = 0;
    WriteFile(h_out, line, static_cast<DWORD>(n), &written, nullptr);
  }

  std::thread audio_render_thread(RunWasapiRenderThread, &state);
  std::thread audio_net_thread(RunAudioTcpThread, &state, port, chat_id);
  std::thread video_decode_thread;
  std::thread video_net_thread;
  if (!audio_only) {
    video_decode_thread = std::thread(RunVideoDecodeThread, &state);
    video_net_thread = std::thread(RunVideoTcpThread, &state, port, chat_id);
  }

  MSG msg;
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }

  state.running.store(false, std::memory_order_release);
  state.audio_cv.notify_all();
  state.video_cv.notify_all();
  if (video_net_thread.joinable()) video_net_thread.join();
  if (video_decode_thread.joinable()) video_decode_thread.join();
  if (audio_net_thread.joinable()) audio_net_thread.join();
  if (audio_render_thread.joinable()) audio_render_thread.join();
  WSACleanup();
  return 0;
}

RtmpBridgeManager::~RtmpBridgeManager() { Stop(); }

std::string RtmpBridgeManager::Start(uint16_t port,
                                     const std::string& chat_id,
                                     bool audio_only,
                                     bool silent_local) {
  Stop();
  if (port == 0) return {};

  std::lock_guard<std::mutex> lock(mutex_);
  wchar_t exe_path[MAX_PATH] = {0};
  const DWORD len = GetModuleFileNameW(nullptr, exe_path, MAX_PATH);
  if (len == 0 || len >= MAX_PATH) return {};

  SECURITY_ATTRIBUTES sa{};
  sa.nLength = sizeof(sa);
  sa.bInheritHandle = TRUE;
  HANDLE read_pipe = nullptr;
  HANDLE write_pipe = nullptr;
  if (!CreatePipe(&read_pipe, &write_pipe, &sa, 0)) {
    return {};
  }
  SetHandleInformation(read_pipe, HANDLE_FLAG_INHERIT, 0);

  std::wstring wide_chat(chat_id.begin(), chat_id.end());
  std::wstring cmd = std::wstring(L"\"") + exe_path + L"\" --rtmp-bridge=" +
                     std::to_wstring(port) + L" --chat=" + wide_chat +
                     (audio_only ? L" --audio-only" : L"") +
                     (silent_local ? L" --silent-local" : L" --audible-local");
  std::vector<wchar_t> cmd_buf(cmd.begin(), cmd.end());
  cmd_buf.push_back(L'\0');

  STARTUPINFOW si{};
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESTDHANDLES;
  si.hStdOutput = write_pipe;
  si.hStdError = write_pipe;
  si.hStdInput = nullptr;

  PROCESS_INFORMATION pi{};
  const BOOL ok = CreateProcessW(exe_path, cmd_buf.data(), nullptr, nullptr,
                                 TRUE, CREATE_NO_WINDOW, nullptr, nullptr, &si,
                                 &pi);
  CloseHandle(write_pipe);
  if (!ok) {
    CloseHandle(read_pipe);
    return {};
  }
  CloseHandle(pi.hThread);

  HANDLE job = CreateJobObjectW(nullptr, nullptr);
  if (job) {
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION jeli{};
    jeli.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    SetInformationJobObject(job, JobObjectExtendedLimitInformation, &jeli,
                            sizeof(jeli));
    AssignProcessToJobObject(job, pi.hProcess);
  }

  std::string acc;
  const ULONGLONG deadline = GetTickCount64() + 3000;
  while (GetTickCount64() < deadline) {
    DWORD avail = 0;
    if (PeekNamedPipe(read_pipe, nullptr, 0, nullptr, &avail, nullptr) &&
        avail > 0) {
      char buf[128];
      DWORD got = 0;
      if (ReadFile(read_pipe, buf,
                   static_cast<DWORD>(std::min<DWORD>(avail, sizeof(buf))),
                   &got, nullptr) &&
          got > 0) {
        acc.append(buf, got);
        const size_t pos = acc.find("HWND=");
        if (pos != std::string::npos) {
          const size_t nl = acc.find('\n', pos);
          if (nl != std::string::npos) {
            std::string hwnd = acc.substr(pos + 5, nl - (pos + 5));
            while (!hwnd.empty() &&
                   (hwnd.back() == '\r' || hwnd.back() == ' ')) {
              hwnd.pop_back();
            }
            CloseHandle(read_pipe);
            job_ = job;
            process_ = pi.hProcess;
            active_hwnd_ = hwnd;
            return hwnd;
          }
        }
      }
    } else {
      if (WaitForSingleObject(pi.hProcess, 25) == WAIT_OBJECT_0) {
        break;
      }
    }
  }

  CloseHandle(read_pipe);
  TerminateProcess(pi.hProcess, 0);
  CloseHandle(pi.hProcess);
  if (job) CloseHandle(job);
  return {};
}

void RtmpBridgeManager::Stop() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (process_) {
    TerminateProcess(process_, 0);
    CloseHandle(process_);
    process_ = nullptr;
  }
  if (job_) {
    CloseHandle(job_);
    job_ = nullptr;
  }
  active_hwnd_.clear();
}
