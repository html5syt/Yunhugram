#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <ole2.h>
#include <windows.h>

#include <algorithm>
#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  ::OleInitialize(nullptr);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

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
