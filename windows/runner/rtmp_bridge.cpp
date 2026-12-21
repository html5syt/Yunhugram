#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <audioclient.h>
#include <mmdeviceapi.h>
#include <shobjidl.h>

#include "rtmp_bridge.h"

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

struct BridgeCanvasState {
  HWND hwnd = nullptr;
  std::mutex frame_mutex;
  uint32_t width = 0;
  uint32_t height = 0;
  std::vector<uint8_t> bgra;

  std::mutex audio_mutex;
  std::condition_variable audio_cv;
  std::deque<AudioChunk> audio_queue;
  std::atomic<bool> running{true};
  std::atomic<bool> paint_pending{false};
  bool audio_only = false;
  bool silent_local = true;

  // 持久 DIBSection + MemoryDC，用于 60fps 零重分配高速 BitBlt 绘制。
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
  bmi.bmiHeader.biHeight = -static_cast<LONG>(h);  // top-down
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
          // 保持推流原始分辨率，不做 1280x720 缩限，确保远端看到清晰原画。
          const int tw = static_cast<int>(w);
          const int th = static_cast<int>(h);
          RECT rc{};
          GetClientRect(hwnd, &rc);
          if ((rc.right - rc.left) != tw || (rc.bottom - rc.top) != th) {
            SetWindowPos(hwnd, nullptr, 0, 0, tw, th,
                         SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
          }
        }
        InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    }
    case kMsgStreamClosed:
      DestroyWindow(hwnd);
      return 0;
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC hdc = BeginPaint(hwnd, &ps);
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
      EndPaint(hwnd, &ps);
      return 0;
    }
    case WM_DESTROY:
      ReleaseDibResources(st);
      PostQuitMessage(0);
      return 0;
    default:
      return DefWindowProcW(hwnd, msg, wp, lp);
  }
}

void RunWasapiRenderThread(BridgeCanvasState* st) {
  CoInitializeEx(nullptr, COINIT_MULTITHREADED);

  IMMDeviceEnumerator* enumerator = nullptr;
  IMMDevice* device = nullptr;
  IAudioClient* audio_client = nullptr;
  IAudioRenderClient* render_client = nullptr;
  uint32_t active_sr = 0;
  uint32_t active_ch = 0;
  UINT32 buffer_frames = 0;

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
    if (enumerator) {
      enumerator->Release();
      enumerator = nullptr;
    }
    active_sr = 0;
    active_ch = 0;
    buffer_frames = 0;
  };

  auto ensure_audio = [&](uint32_t sr, uint32_t ch) -> bool {
    ch = (ch == 1) ? 1u : 2u;
    if (sr < 8000 || sr > 96000) sr = 48000;
    if (audio_client && render_client && active_sr == sr && active_ch == ch) {
      return true;
    }
    release_audio();
    auto try_init_on_device = [&](IMMDevice* cand) -> bool {
      if (!cand) return false;
      IAudioClient* client = nullptr;
      HRESULT ihr = cand->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                                   reinterpret_cast<void**>(&client));
      if (FAILED(ihr) || !client) return false;
      WAVEFORMATEX wf{};
      wf.wFormatTag = WAVE_FORMAT_PCM;
      wf.nChannels = static_cast<WORD>(ch);
      wf.nSamplesPerSec = sr;
      wf.wBitsPerSample = 16;
      wf.nBlockAlign = static_cast<WORD>((ch * 16) / 8);
      wf.nAvgBytesPerSec = sr * wf.nBlockAlign;
      ihr = client->Initialize(
          AUDCLNT_SHAREMODE_SHARED,
          AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
              AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
          1000000, 0, &wf, nullptr);
      if (FAILED(ihr)) {
        client->Release();
        return false;
      }
      cand->AddRef();
      device = cand;
      audio_client = client;
      return true;
    };

    HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                  CLSCTX_ALL, IID_PPV_ARGS(&enumerator));
    bool initialized = false;
    if (SUCCEEDED(hr) && enumerator) {
      // 当启用“本地静音传输”时，优先选择非默认输出设备进行渲染：
      // 本地扬声器与 OBS 默认桌面音频均完全无声（杜绝循环啸叫），
      // 而 Windows Process Loopback 仍可完整采集本辅助进程的全部音频发往通话房间。
      if (st->silent_local) {
        std::wstring default_id;
        IMMDevice* def_dev = nullptr;
        if (SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eRender, eConsole,
                                                          &def_dev)) &&
            def_dev) {
          LPWSTR raw_id = nullptr;
          if (SUCCEEDED(def_dev->GetId(&raw_id)) && raw_id) {
            default_id = raw_id;
            CoTaskMemFree(raw_id);
          }
          def_dev->Release();
        }
        IMMDeviceCollection* col = nullptr;
        if (SUCCEEDED(enumerator->EnumAudioEndpoints(
                eRender, DEVICE_STATE_ACTIVE, &col)) &&
            col) {
          UINT count = 0;
          col->GetCount(&count);
          for (UINT i = 0; i < count && !initialized; ++i) {
            IMMDevice* cand = nullptr;
            if (SUCCEEDED(col->Item(i, &cand)) && cand) {
              LPWSTR cid = nullptr;
              bool is_default = false;
              if (SUCCEEDED(cand->GetId(&cid)) && cid) {
                is_default = (!default_id.empty() && default_id == cid);
                CoTaskMemFree(cid);
              }
              if (!is_default) {
                initialized = try_init_on_device(cand);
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
    }
    hr = initialized ? S_OK : E_FAIL;
    if (SUCCEEDED(hr) && audio_client) {
      hr = audio_client->GetBufferSize(&buffer_frames);
    }
    if (SUCCEEDED(hr) && audio_client) {
      hr = audio_client->GetService(IID_PPV_ARGS(&render_client));
    }
    if (SUCCEEDED(hr) && audio_client) {
      hr = audio_client->Start();
    }
    if (FAILED(hr) || !render_client) {
      release_audio();
      return false;
    }
    active_sr = sr;
    active_ch = ch;
    return true;
  };

  while (st->running.load(std::memory_order_acquire)) {
    AudioChunk chunk;
    {
      std::unique_lock<std::mutex> lock(st->audio_mutex);
      st->audio_cv.wait_for(lock, std::chrono::milliseconds(50), [&]() {
        return !st->running.load(std::memory_order_acquire) ||
               !st->audio_queue.empty();
      });
      if (!st->running.load(std::memory_order_acquire)) break;
      if (st->audio_queue.empty()) continue;
      chunk = std::move(st->audio_queue.front());
      st->audio_queue.pop_front();
    }
    if (chunk.samples.empty() || chunk.channels == 0) continue;
    if (!ensure_audio(chunk.sample_rate, chunk.channels)) continue;

    const size_t total_frames = chunk.samples.size() / active_ch;
    size_t offset = 0;
    while (offset < total_frames && st->running.load(std::memory_order_acquire)) {
      UINT32 padding = 0;
      if (FAILED(audio_client->GetCurrentPadding(&padding))) break;
      if (padding >= buffer_frames) {
        Sleep(5);
        continue;
      }
      const UINT32 avail = buffer_frames - padding;
      const UINT32 to_write =
          static_cast<UINT32>(std::min<size_t>(avail, total_frames - offset));
      BYTE* dst = nullptr;
      if (FAILED(render_client->GetBuffer(to_write, &dst)) || !dst) break;
      std::memcpy(dst, chunk.samples.data() + offset * active_ch,
                  static_cast<size_t>(to_write) * active_ch * sizeof(int16_t));
      render_client->ReleaseBuffer(to_write, 0);
      offset += to_write;
    }
  }

  release_audio();
  CoUninitialize();
}

void RunTcpReaderThread(BridgeCanvasState* st, uint16_t port,
                        std::string chat_id) {
  WSADATA wsa{};
  if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
    PostMessageW(st->hwnd, kMsgStreamClosed, 0, 0);
    return;
  }

  SOCKET sock = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (sock == INVALID_SOCKET) {
    WSACleanup();
    PostMessageW(st->hwnd, kMsgStreamClosed, 0, 0);
    return;
  }

  sockaddr_in addr{};
  addr.sin_family = AF_INET;
  addr.sin_port = htons(port);
  inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr);

  const int nodelay = 1;
  setsockopt(sock, IPPROTO_TCP, TCP_NODELAY,
             reinterpret_cast<const char*>(&nodelay), sizeof(nodelay));
  const int rcvbuf = 4 * 1024 * 1024;
  setsockopt(sock, SOL_SOCKET, SO_RCVBUF,
             reinterpret_cast<const char*>(&rcvbuf), sizeof(rcvbuf));

  if (connect(sock, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) {
    closesocket(sock);
    WSACleanup();
    PostMessageW(st->hwnd, kMsgStreamClosed, 0, 0);
    return;
  }

  const std::string hello = chat_id + "\n";
  send(sock, hello.data(), static_cast<int>(hello.size()), 0);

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
      if (!st->audio_only && a > 0 && b > 0 &&
          len >= static_cast<size_t>(a) * b * 4) {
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
    } else if (kind == 2) {
      AudioChunk chunk;
      chunk.sample_rate = a;
      chunk.channels = b;
      chunk.samples.resize(len / 2);
      std::memcpy(chunk.samples.data(), body.data(), (len / 2) * 2);
      {
        std::lock_guard<std::mutex> lock(st->audio_mutex);
        if (st->audio_queue.size() > 16) {
          st->audio_queue.pop_front();
        }
        st->audio_queue.push_back(std::move(chunk));
      }
      st->audio_cv.notify_one();
    }
  }

  closesocket(sock);
  WSACleanup();
  st->running.store(false, std::memory_order_release);
  st->audio_cv.notify_all();
  if (st->hwnd) {
    PostMessageW(st->hwnd, kMsgStreamClosed, 0, 0);
  }
}

}  // namespace

int RunRtmpBridgeHelper(uint16_t port, const std::string& chat_id,
                        bool audio_only, bool silent_local) {
  HINSTANCE hinst = GetModuleHandleW(nullptr);
  constexpr wchar_t kClassName[] = L"YunhugramRtmpCanvas";

  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = BridgeWndProc;
  wc.hInstance = hinst;
  wc.lpszClassName = kClassName;
  RegisterClassExW(&wc);

  const int off_x = GetSystemMetrics(SM_XVIRTUALSCREEN) +
                    GetSystemMetrics(SM_CXVIRTUALSCREEN) + 64;
  const int init_w = audio_only ? 64 : 1280;
  const int init_h = audio_only ? 64 : 720;
  HWND hwnd = CreateWindowExW(
      WS_EX_NOACTIVATE, kClassName, L"Yunhugram RTMP Stream",
      WS_POPUP | WS_VISIBLE, off_x, 0, init_w, init_h, nullptr, nullptr, hinst,
      nullptr);
  if (!hwnd) return 1;

  HideFromTaskbar(hwnd);

  BridgeCanvasState state;
  state.hwnd = hwnd;
  state.audio_only = audio_only;
  state.silent_local = silent_local;
  SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(&state));
  ShowWindow(hwnd, SW_SHOWNOACTIVATE);
  UpdateWindow(hwnd);

  // 将十进制 HWND 输出给父进程（stdout 管道），供 WebRTC / LiveKit 采集该窗口。
  const unsigned long long hwnd_val =
      static_cast<unsigned long long>(reinterpret_cast<uintptr_t>(hwnd));
  char line[64];
  const int n = std::snprintf(line, sizeof(line), "HWND=%llu\n", hwnd_val);
  HANDLE h_out = GetStdHandle(STD_OUTPUT_HANDLE);
  if (h_out && h_out != INVALID_HANDLE_VALUE && n > 0) {
    DWORD written = 0;
    WriteFile(h_out, line, static_cast<DWORD>(n), &written, nullptr);
  }

  std::thread audio_thread(RunWasapiRenderThread, &state);
  std::thread net_thread(RunTcpReaderThread, &state, port, chat_id);

  MSG msg;
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }

  state.running.store(false, std::memory_order_release);
  state.audio_cv.notify_all();
  if (net_thread.joinable()) net_thread.join();
  if (audio_thread.joinable()) audio_thread.join();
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

  // 等待辅助进程输出 HWND=<decimal>\n（最长 3 秒）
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
