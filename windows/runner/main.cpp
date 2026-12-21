#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <ole2.h>
#include <windows.h>

#include <algorithm>
#include <string>
#include <vector>

#include "flutter_window.h"
#include "rtmp_bridge.h"
#include "utils.h"

namespace {
constexpr ULONG_PTR kYunhuDeepLinkCopyDataId = 0x5948444C;  // 'YHDL'

void RegisterYunhuProtocol() {
  wchar_t exe_path[MAX_PATH] = {0};
  const DWORD len = GetModuleFileNameW(nullptr, exe_path, MAX_PATH);
  if (len == 0 || len >= MAX_PATH) return;

  HKEY root_key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\Classes\\yunhu", 0,
                      nullptr, 0, KEY_WRITE, nullptr, &root_key,
                      nullptr) == ERROR_SUCCESS) {
    const std::wstring desc = L"URL:Yunhugram Protocol";
    RegSetValueExW(root_key, nullptr, 0, REG_SZ,
                   reinterpret_cast<const BYTE*>(desc.c_str()),
                   static_cast<DWORD>((desc.size() + 1) * sizeof(wchar_t)));
    const std::wstring empty;
    RegSetValueExW(root_key, L"URL Protocol", 0, REG_SZ,
                   reinterpret_cast<const BYTE*>(empty.c_str()),
                   sizeof(wchar_t));
    RegCloseKey(root_key);
  }

  HKEY icon_key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER,
                      L"Software\\Classes\\yunhu\\DefaultIcon", 0,
                      nullptr, 0, KEY_WRITE, nullptr, &icon_key,
                      nullptr) == ERROR_SUCCESS) {
    const std::wstring icon = std::wstring(L"\"") + exe_path + L"\",0";
    RegSetValueExW(icon_key, nullptr, 0, REG_SZ,
                   reinterpret_cast<const BYTE*>(icon.c_str()),
                   static_cast<DWORD>((icon.size() + 1) * sizeof(wchar_t)));
    RegCloseKey(icon_key);
  }

  HKEY cmd_key = nullptr;
  if (RegCreateKeyExW(
          HKEY_CURRENT_USER,
          L"Software\\Classes\\yunhu\\shell\\open\\command", 0,
          nullptr, 0, KEY_WRITE, nullptr, &cmd_key, nullptr) == ERROR_SUCCESS) {
    const std::wstring cmd = std::wstring(L"\"") + exe_path + L"\" \"%1\"";
    RegSetValueExW(cmd_key, nullptr, 0, REG_SZ,
                   reinterpret_cast<const BYTE*>(cmd.c_str()),
                   static_cast<DWORD>((cmd.size() + 1) * sizeof(wchar_t)));
    RegCloseKey(cmd_key);
  }
}

bool ForwardDeepLinkToExistingWindow(const std::string& url) {
  HWND target = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Yunhugram");
  if (!target) return false;
  COPYDATASTRUCT cds{};
  cds.dwData = kYunhuDeepLinkCopyDataId;
  cds.cbData = static_cast<DWORD>(url.size());
  cds.lpData = const_cast<char*>(url.data());
  const LRESULT res = SendMessageTimeoutW(
      target, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&cds),
      SMTO_ABORTIFHUNG, 2000, nullptr);
  if (res == 0) return false;
  if (IsIconic(target)) {
    ShowWindow(target, SW_RESTORE);
  }
  SetForegroundWindow(target);
  return true;
}
}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  ::OleInitialize(nullptr);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  uint16_t rtmp_bridge_port = 0;
  std::string rtmp_bridge_chat;
  bool rtmp_bridge_audio_only = false;
  bool rtmp_bridge_silent_local = true;
  for (const auto& arg : command_line_arguments) {
    if (arg.rfind("--rtmp-bridge=", 0) == 0) {
      try {
        const auto val = std::stoul(arg.substr(14));
        if (val > 0 && val <= 65535) {
          rtmp_bridge_port = static_cast<uint16_t>(val);
        }
      } catch (...) {}
    } else if (arg.rfind("--chat=", 0) == 0) {
      rtmp_bridge_chat = arg.substr(7);
    } else if (arg == "--audio-only") {
      rtmp_bridge_audio_only = true;
    } else if (arg == "--silent-local") {
      rtmp_bridge_silent_local = true;
    } else if (arg == "--audible-local") {
      rtmp_bridge_silent_local = false;
    }
  }
  if (rtmp_bridge_port > 0) {
    const int code = RunRtmpBridgeHelper(rtmp_bridge_port, rtmp_bridge_chat,
                                         rtmp_bridge_audio_only,
                                         rtmp_bridge_silent_local);
    ::OleUninitialize();
    return code;
  }

  const bool detached_chat = std::any_of(
      command_line_arguments.begin(), command_line_arguments.end(),
      [](const std::string& arg) {
        return arg.rfind("--chat-window=", 0) == 0;
      });
  const bool media_viewer = std::any_of(
      command_line_arguments.begin(), command_line_arguments.end(),
      [](const std::string& arg) {
        return arg.rfind("--media-viewer=", 0) == 0;
      });
  const bool live_window = std::any_of(
      command_line_arguments.begin(), command_line_arguments.end(),
      [](const std::string& arg) {
        return arg.rfind("--live-window=", 0) == 0;
      });
  const bool is_secondary = detached_chat || media_viewer || live_window;
  if (!is_secondary) {
    RegisterYunhuProtocol();
    for (const auto& arg : command_line_arguments) {
      if (arg.rfind("yunhu://", 0) == 0 || arg.rfind("YUNHU://", 0) == 0) {
        if (ForwardDeepLinkToExistingWindow(arg)) {
          ::OleUninitialize();
          return EXIT_SUCCESS;
        }
        break;
      }
    }
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, is_secondary, media_viewer);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  std::wstring title = L"Yunhugram";
  if (detached_chat) {
    origin = Win32Window::Point(96, 72);
    size = Win32Window::Size(720, 620);
  } else if (live_window) {
    origin = Win32Window::Point(160, 88);
    size = Win32Window::Size(420, 640);
    title = L"Yunhugram Video Chat";
  } else if (media_viewer) {
    POINT cursor{};
    GetCursorPos(&cursor);
    HMONITOR mon = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
    MONITORINFO mi{};
    mi.cbSize = sizeof(mi);
    if (mon && GetMonitorInfoW(mon, &mi)) {
      origin = Win32Window::Point(mi.rcMonitor.left, mi.rcMonitor.top);
      size = Win32Window::Size(mi.rcMonitor.right - mi.rcMonitor.left,
                               mi.rcMonitor.bottom - mi.rcMonitor.top);
    } else {
      origin = Win32Window::Point(0, 0);
      size = Win32Window::Size(GetSystemMetrics(SM_CXSCREEN),
                               GetSystemMetrics(SM_CYSCREEN));
    }
    title = L"Yunhugram Media Viewer";
  }

  if (!window.Create(title, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::OleUninitialize();
  return EXIT_SUCCESS;
}
