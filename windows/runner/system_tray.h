#ifndef RUNNER_SYSTEM_TRAY_H_
#define RUNNER_SYSTEM_TRAY_H_

#include <windows.h>
#include <shellapi.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <cstdint>
#include <functional>
#include <string>

constexpr UINT kTrayCallbackMessage = WM_APP + 101;

struct TrayConfig {
  bool enabled = true;
  bool close_to_tray = true;
  bool notifications_enabled = true;
  int unread_count = 0;
  std::wstring open_label = L"打开 Yunhugram";
  std::wstring hide_label = L"隐藏到托盘";
  std::wstring mute_label = L"关闭通知";
  std::wstring unmute_label = L"开启通知";
  std::wstring settings_label = L"设置";
  std::wstring quit_label = L"退出 Yunhugram";
  std::wstring tooltip = L"Yunhugram";
  std::wstring account_label;
};

/// 复刻 Telegram Desktop 的 Windows 系统托盘图标、右键菜单、任务栏未读数角标与聊天头像系统通知。
class SystemTrayManager {
 public:
  struct Callbacks {
    std::function<void()> on_toggle_notifications;
    std::function<void()> on_open_settings;
    std::function<void()> on_quit;
    std::function<void(const std::string&, int)> on_toast_click;
  };

  SystemTrayManager() = default;
  ~SystemTrayManager();

  void Initialize(HWND owner, Callbacks callbacks);
  void Sync(const TrayConfig& config);
  void Destroy();

  void ShowMainWindow();
  void HideMainWindow();
  void ToggleMainWindow();
  void ShowNativeToast(const std::wstring& title, const std::wstring& body,
                       bool sound, const std::wstring& avatar_path = L"",
                       uint32_t accent_rgb = 0x229AF0,
                       const std::string& chat_id = "", int chat_type = 1);

  bool HandleTrayMessage(WPARAM wparam, LPARAM lparam);
  bool HandleCommand(UINT command_id);
  bool ShouldHideOnClose() const {
    return initialized_ && config_.enabled && config_.close_to_tray;
  }

 private:
  void AddOrUpdateIcon();
  void RemoveIcon();
  void UpdateTaskbarBadge(int unread_count);
  void ShowContextMenu();
  bool IsMainWindowVisibleAndActive() const;

  HWND owner_ = nullptr;
  Callbacks callbacks_;
  TrayConfig config_;
  bool initialized_ = false;
  bool icon_added_ = false;
  DWORD last_click_tick_ = 0;
  Microsoft::WRL::ComPtr<ITaskbarList3> taskbar_;
  HICON badge_icon_ = nullptr;
  HICON toast_icon_ = nullptr;
  int last_badge_count_ = -1;
  std::string last_toast_chat_id_;
  int last_toast_chat_type_ = 1;
};

#endif  // RUNNER_SYSTEM_TRAY_H_
