#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"
#include "media_session.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  auto* messenger = flutter_controller_->engine()->messenger();
  const auto& codec = flutter::StandardMethodCodec::GetInstance();
  now_playing_channel_ = std::make_unique<Channel>(messenger, "lyricscreen/now_playing", &codec);
  now_playing_channel_->SetMethodCallHandler(
      [this](const Call& call, Result result) { HandleNowPlaying(call, std::move(result)); });
  window_channel_ = std::make_unique<Channel>(messenger, "lyricscreen/window", &codec);
  window_channel_->SetMethodCallHandler(
      [this](const Call& call, Result result) { HandleWindow(call, std::move(result)); });
  lsm_start();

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
  lsm_stop();
  SetKeepAwake(false);
  now_playing_channel_ = nullptr;
  window_channel_ = nullptr;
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

namespace {

double DoubleArg(const flutter::EncodableValue* args, double fallback) {
  if (args == nullptr) return fallback;
  if (const auto* d = std::get_if<double>(args)) return *d;
  if (const auto* i = std::get_if<int32_t>(args)) return static_cast<double>(*i);
  if (const auto* l = std::get_if<int64_t>(args)) return static_cast<double>(*l);
  return fallback;
}

bool BoolArg(const flutter::EncodableValue* args, bool fallback) {
  if (args == nullptr) return fallback;
  if (const auto* b = std::get_if<bool>(args)) return *b;
  return fallback;
}

}  // namespace

void FlutterWindow::HandleNowPlaying(const Call& call, Result result) {
  const std::string& method = call.method_name();
  if (method == "read") {
    LsmSnapshot snap;
    if (!lsm_snapshot(&snap)) {
      result->Success();
      return;
    }
    flutter::EncodableMap map;
    map[flutter::EncodableValue("app")] = flutter::EncodableValue(std::string(snap.app));
    map[flutter::EncodableValue("title")] = flutter::EncodableValue(std::string(snap.title));
    map[flutter::EncodableValue("artist")] = flutter::EncodableValue(std::string(snap.artist));
    map[flutter::EncodableValue("album")] = flutter::EncodableValue(std::string(snap.album));
    map[flutter::EncodableValue("duration")] = flutter::EncodableValue(snap.duration);
    map[flutter::EncodableValue("position")] = flutter::EncodableValue(snap.position);
    map[flutter::EncodableValue("playing")] = flutter::EncodableValue(snap.playing != 0);
    result->Success(flutter::EncodableValue(map));
  } else if (method == "artwork") {
    unsigned char* data = nullptr;
    const int size = lsm_artwork(&data);
    if (size <= 0 || data == nullptr) {
      result->Success();
      return;
    }
    std::vector<uint8_t> bytes(data, data + size);
    lsm_free(data);
    result->Success(flutter::EncodableValue(bytes));
  } else if (method == "access") {
    result->Success(flutter::EncodableValue(std::string("granted")));
  } else if (method == "requestAccess") {
    result->Success();
  } else if (method == "playPause") {
    lsm_command(0, 0);
    result->Success();
  } else if (method == "next") {
    lsm_command(1, 0);
    result->Success();
  } else if (method == "previous") {
    lsm_command(2, 0);
    result->Success();
  } else if (method == "seek") {
    lsm_command(3, DoubleArg(call.arguments(), 0));
    result->Success();
  } else {
    result->NotImplemented();
  }
}

void FlutterWindow::HandleWindow(const Call& call, Result result) {
  const std::string& method = call.method_name();
  if (method == "setFullScreen") {
    SetFullScreen(BoolArg(call.arguments(), !full_screen_));
    result->Success(flutter::EncodableValue(full_screen_));
  } else if (method == "isFullScreen") {
    result->Success(flutter::EncodableValue(full_screen_));
  } else if (method == "keepAwake") {
    SetKeepAwake(BoolArg(call.arguments(), false));
    result->Success();
  } else if (method == "setAlwaysOnTop") {
    const bool on = BoolArg(call.arguments(), false);
    SetWindowPos(GetHandle(), on ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    result->Success();
  } else {
    result->NotImplemented();
  }
}

void FlutterWindow::SetFullScreen(bool on) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr || on == full_screen_) return;
  if (on) {
    saved_style_ = GetWindowLongPtr(hwnd, GWL_STYLE);
    saved_placement_.length = static_cast<UINT>(sizeof(WINDOWPLACEMENT));
    GetWindowPlacement(hwnd, &saved_placement_);
    MONITORINFO info;
    info.cbSize = static_cast<DWORD>(sizeof(MONITORINFO));
    GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &info);
    SetWindowLongPtr(hwnd, GWL_STYLE, saved_style_ & ~static_cast<LONG_PTR>(WS_OVERLAPPEDWINDOW));
    SetWindowPos(hwnd, HWND_TOP, info.rcMonitor.left, info.rcMonitor.top,
                 info.rcMonitor.right - info.rcMonitor.left, info.rcMonitor.bottom - info.rcMonitor.top,
                 SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    SetWindowLongPtr(hwnd, GWL_STYLE, saved_style_);
    SetWindowPlacement(hwnd, &saved_placement_);
    SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  }
  full_screen_ = on;
}

void FlutterWindow::SetKeepAwake(bool on) {
  if (on == keep_awake_) return;
  keep_awake_ = on;
  SetThreadExecutionState(on ? (ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED) : ES_CONTINUOUS);
}
