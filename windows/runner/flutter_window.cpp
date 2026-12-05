#include "flutter_window.h"
#include "clipboard_image.h"

#include <dwmapi.h>

#include <cstdint>
#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr DWORD kDwmwaUseImmersiveDarkMode = 20;
constexpr DWORD kDwmwaCaptionColor = 35;
constexpr DWORD kDwmwaTextColor = 36;

COLORREF RgbToColorRef(uint32_t rgb) {
  const BYTE r = static_cast<BYTE>((rgb >> 16) & 0xFF);
  const BYTE g = static_cast<BYTE>((rgb >> 8) & 0xFF);
  const BYTE b = static_cast<BYTE>(rgb & 0xFF);
  return RGB(r, g, b);
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::ApplyTitleBarTheme(bool dark, uint32_t caption_rgb,
                                       uint32_t text_rgb) {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  const BOOL use_dark = dark ? TRUE : FALSE;
  DwmSetWindowAttribute(hwnd, kDwmwaUseImmersiveDarkMode, &use_dark,
                        sizeof(use_dark));
  const COLORREF caption = RgbToColorRef(caption_rgb);
  DwmSetWindowAttribute(hwnd, kDwmwaCaptionColor, &caption, sizeof(caption));
  const COLORREF text = RgbToColorRef(text_rgb);
  DwmSetWindowAttribute(hwnd, kDwmwaTextColor, &text, sizeof(text));
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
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
        if (call.method_name() == "setTitleBar") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args) {
            bool dark = false;
            uint32_t caption = 0xFFFFFF;
            uint32_t text = 0x000000;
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
        if (call.method_name() == "readClipboardImage") {
          auto path = ReadClipboardImageToTempFile(GetHandle());
          if (path.has_value()) {
            result->Success(flutter::EncodableValue(*path));
          } else {
            result->Success(flutter::EncodableValue());
          }
          return;
        }
        result->NotImplemented();
      });

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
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
  // Give Flutter, including plugins, an opportunity to handle window messages.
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
