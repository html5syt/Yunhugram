#include "system_tray.h"

#include <algorithm>
#include <cwchar>

#include "resource.h"
#include "wic_image.h"

namespace {
constexpr UINT kTrayIconId = 1;
constexpr UINT kCmdToggleWindow = 40001;
constexpr UINT kCmdToggleNotifications = 40002;
constexpr UINT kCmdOpenSettings = 40003;
constexpr UINT kCmdQuit = 40004;

void CopyWideString(wchar_t* dest, size_t capacity, const std::wstring& src) {
  if (capacity == 0) return;
  const size_t count = std::min(src.size(), capacity - 1);
  wmemcpy(dest, src.data(), count);
  dest[count] = L'\0';
}

std::wstring FormatUnreadBadge(int count) {
  if (count <= 0) return L"";
  if (count < 1000) return std::to_wstring(count);
  if (count < 1000000) return std::to_wstring(count / 1000) + L"K";
  return L"999K";
}

std::wstring FirstChar(const std::wstring& s) {
  for (wchar_t ch : s) {
    if (ch != L' ' && ch != L'\t') return std::wstring(1, ch);
  }
  return L"Y";
}
}  // namespace

SystemTrayManager::~SystemTrayManager() { Destroy(); }

void SystemTrayManager::Initialize(HWND owner, Callbacks callbacks) {
  owner_ = owner;
  callbacks_ = std::move(callbacks);
  initialized_ = (owner_ != nullptr);
  if (initialized_) {
    if (SUCCEEDED(CoCreateInstance(CLSID_TaskbarList, nullptr,
                                   CLSCTX_INPROC_SERVER,
                                   IID_PPV_ARGS(&taskbar_)))) {
      taskbar_->HrInit();
    }
    if (config_.enabled) {
      AddOrUpdateIcon();
    }
  }
}

void SystemTrayManager::Sync(const TrayConfig& config) {
  config_ = config;
  if (!initialized_) return;
  if (config_.enabled) {
    AddOrUpdateIcon();
  } else {
    RemoveIcon();
  }
  UpdateTaskbarBadge(config_.unread_count);
}

void SystemTrayManager::UpdateTaskbarBadge(int unread_count) {
  if (!owner_ || !taskbar_) return;
  if (unread_count == last_badge_count_) return;
  last_badge_count_ = unread_count;

  if (badge_icon_) {
    DestroyIcon(badge_icon_);
    badge_icon_ = nullptr;
  }
  if (unread_count <= 0) {
    taskbar_->SetOverlayIcon(owner_, nullptr, L"");
    return;
  }
  const std::wstring text = FormatUnreadBadge(unread_count);
  badge_icon_ = CreateTaskbarBadgeIcon(text);
  taskbar_->SetOverlayIcon(owner_, badge_icon_, text.c_str());
}

void SystemTrayManager::Destroy() {
  if (owner_ && taskbar_) {
    taskbar_->SetOverlayIcon(owner_, nullptr, L"");
  }
  if (badge_icon_) {
    DestroyIcon(badge_icon_);
    badge_icon_ = nullptr;
  }
  if (toast_icon_) {
    DestroyIcon(toast_icon_);
    toast_icon_ = nullptr;
  }
  taskbar_.Reset();
  RemoveIcon();
  initialized_ = false;
  owner_ = nullptr;
}

void SystemTrayManager::AddOrUpdateIcon() {
  if (!owner_) return;
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = owner_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  nid.uCallbackMessage = kTrayCallbackMessage;
  nid.hIcon = LoadIconW(GetModuleHandleW(nullptr),
                        MAKEINTRESOURCEW(IDI_APP_ICON));
  CopyWideString(nid.szTip, sizeof(nid.szTip) / sizeof(nid.szTip[0]),
                 config_.tooltip.empty() ? L"Yunhugram" : config_.tooltip);

  if (!icon_added_) {
    if (Shell_NotifyIconW(NIM_ADD, &nid)) {
      icon_added_ = true;
      nid.uVersion = NOTIFYICON_VERSION_4;
      Shell_NotifyIconW(NIM_SETVERSION, &nid);
    }
  } else {
    Shell_NotifyIconW(NIM_MODIFY, &nid);
  }
}

void SystemTrayManager::RemoveIcon() {
  if (!icon_added_ || !owner_) return;
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = owner_;
  nid.uID = kTrayIconId;
  Shell_NotifyIconW(NIM_DELETE, &nid);
  icon_added_ = false;
}

bool SystemTrayManager::IsMainWindowVisibleAndActive() const {
  if (!owner_ || !IsWindowVisible(owner_) || IsIconic(owner_)) {
    return false;
  }
  return GetForegroundWindow() == owner_;
}

void SystemTrayManager::ShowMainWindow() {
  if (!owner_) return;
  if (IsIconic(owner_)) {
    ShowWindow(owner_, SW_RESTORE);
  } else {
    ShowWindow(owner_, SW_SHOW);
  }
  SetForegroundWindow(owner_);
  BringWindowToTop(owner_);
}

void SystemTrayManager::HideMainWindow() {
  if (!owner_) return;
  ShowWindow(owner_, SW_HIDE);
}

void SystemTrayManager::ToggleMainWindow() {
  if (!owner_) return;
  if (IsWindowVisible(owner_) && !IsIconic(owner_) &&
      GetForegroundWindow() == owner_) {
    HideMainWindow();
  } else {
    ShowMainWindow();
  }
}

void SystemTrayManager::ShowNativeToast(const std::wstring& title,
                                        const std::wstring& body, bool sound,
                                        const std::wstring& avatar_path,
                                        uint32_t accent_rgb,
                                        const std::string& chat_id,
                                        int chat_type) {
  last_toast_chat_id_ = chat_id;
  last_toast_chat_type_ = chat_type;
  if (!owner_) return;
  if (!icon_added_) {
    AddOrUpdateIcon();
  }
  if (!icon_added_) return;

  if (toast_icon_) {
    DestroyIcon(toast_icon_);
    toast_icon_ = nullptr;
  }
  toast_icon_ = CreateCircularAvatarIcon(avatar_path, 64, accent_rgb,
                                         FirstChar(title));

  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = owner_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_INFO;
  nid.dwInfoFlags =
      NIIF_USER | NIIF_LARGE_ICON | (sound ? 0 : NIIF_NOSOUND);
  nid.hBalloonIcon = toast_icon_;
  CopyWideString(nid.szInfoTitle,
                 sizeof(nid.szInfoTitle) / sizeof(nid.szInfoTitle[0]), title);
  CopyWideString(nid.szInfo, sizeof(nid.szInfo) / sizeof(nid.szInfo[0]), body);
  Shell_NotifyIconW(NIM_MODIFY, &nid);
}

void SystemTrayManager::ShowContextMenu() {
  if (!owner_) return;
  HMENU menu = CreatePopupMenu();
  if (!menu) return;

  const bool visible = IsWindowVisible(owner_) && !IsIconic(owner_);
  if (!config_.account_label.empty()) {
    AppendMenuW(menu, MF_STRING | MF_DISABLED | MF_GRAYED, 0,
                config_.account_label.c_str());
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  }
  AppendMenuW(menu, MF_STRING, kCmdToggleWindow,
              (visible ? config_.hide_label : config_.open_label).c_str());
  SetMenuDefaultItem(menu, kCmdToggleWindow, FALSE);

  AppendMenuW(menu, MF_STRING, kCmdToggleNotifications,
              (config_.notifications_enabled ? config_.mute_label
                                             : config_.unmute_label)
                  .c_str());
  AppendMenuW(menu, MF_STRING, kCmdOpenSettings,
              config_.settings_label.c_str());
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kCmdQuit, config_.quit_label.c_str());

  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(owner_);
  const UINT cmd = TrackPopupMenu(
      menu, TPM_RIGHTBUTTON | TPM_BOTTOMALIGN | TPM_RETURNCMD | TPM_NONOTIFY,
      pt.x, pt.y, 0, owner_, nullptr);
  DestroyMenu(menu);
  PostMessageW(owner_, WM_NULL, 0, 0);
  if (cmd != 0) {
    HandleCommand(cmd);
  }
}

bool SystemTrayManager::HandleTrayMessage(WPARAM /*wparam*/, LPARAM lparam) {
  const UINT event = LOWORD(lparam);
  switch (event) {
    case WM_LBUTTONUP:
    case NIN_SELECT: {
      const DWORD now = GetTickCount();
      if (now - last_click_tick_ < GetDoubleClickTime() / 2) {
        return true;
      }
      last_click_tick_ = now;
      ToggleMainWindow();
      return true;
    }
    case WM_RBUTTONUP:
    case WM_CONTEXTMENU:
      ShowContextMenu();
      return true;
    case NIN_BALLOONUSERCLICK:
      ShowMainWindow();
      if (callbacks_.on_toast_click && !last_toast_chat_id_.empty()) {
        callbacks_.on_toast_click(last_toast_chat_id_, last_toast_chat_type_);
      }
      return true;
    default:
      return false;
  }
}

bool SystemTrayManager::HandleCommand(UINT command_id) {
  switch (command_id) {
    case kCmdToggleWindow:
      if (IsWindowVisible(owner_) && !IsIconic(owner_)) {
        HideMainWindow();
      } else {
        ShowMainWindow();
      }
      return true;
    case kCmdToggleNotifications:
      if (callbacks_.on_toggle_notifications) {
        callbacks_.on_toggle_notifications();
      }
      return true;
    case kCmdOpenSettings:
      ShowMainWindow();
      if (callbacks_.on_open_settings) {
        callbacks_.on_open_settings();
      }
      return true;
    case kCmdQuit:
      if (callbacks_.on_quit) {
        callbacks_.on_quit();
      }
      return true;
    default:
      return false;
  }
}
