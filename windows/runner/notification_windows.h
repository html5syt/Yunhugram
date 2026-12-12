#ifndef RUNNER_NOTIFICATION_WINDOWS_H_
#define RUNNER_NOTIFICATION_WINDOWS_H_

#include <windows.h>

#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <vector>

struct DesktopNotificationPayload {
  std::string chat_id;
  int chat_type = 1;
  std::wstring title;
  std::wstring body;
  std::wstring avatar_path;
  std::string corner = "bottomRight";
  int max_count = 3;
  bool dark = false;
  bool sound = true;
  uint32_t accent_rgb = 0x229AF0;
};

/// 复刻 Telegram Desktop 的独立置顶悬浮通知窗口组（脱离主窗口，主窗口最小化或隐入托盘时仍可在屏幕角落弹出）。
class DesktopNotificationManager {
 public:
  using ClickCallback = std::function<void(const std::string&, int)>;

  DesktopNotificationManager();
  ~DesktopNotificationManager();

  void Initialize(ClickCallback on_click);
  void Show(const DesktopNotificationPayload& payload);
  void CancelChat(const std::string& chat_id);
  void CloseAll();

 private:
  struct PopupWindow;

  static LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wparam,
                                  LPARAM lparam);
  void EnsureWindowClass();
  void Relayout(const std::string& corner);
  void DismissPopup(PopupWindow* popup);

  ClickCallback on_click_;
  bool class_registered_ = false;
  std::vector<std::unique_ptr<PopupWindow>> popups_;
};

#endif  // RUNNER_NOTIFICATION_WINDOWS_H_
