#include "flutter_window.h"

#include <optional>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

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

  frame_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "vector/caption",
      &flutter::StandardMethodCodec::GetInstance());
  caption_.changed = [this](int value) {
    frame_channel_->InvokeMethod("state", std::make_unique<flutter::EncodableValue>(value));
  };
  frame_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "enable") {
      const auto inset = caption_.Enable(
          GetHandle(), flutter_controller_->view()->GetNativeWindow());
      result->Success(flutter::EncodableValue(inset));
      return;
    }
    if (call.method_name() == "command") {
      if (auto hit = std::get_if<int32_t>(call.arguments())) {
        caption_.Command(*hit);
        result->Success();
        return;
      }
    }
    if (call.method_name() == "gap") {
      auto args = std::get_if<std::vector<int32_t>>(call.arguments());
      if (args && args->size() == 6) {
        const auto& v = *args;
        caption_.SetGap(v[0], v[1], {v[2], v[3], v[4], v[5]});
        result->Success();
        return;
      }
    }
    result->NotImplemented();
  });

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
  caption_.changed = nullptr;
  caption_.Detach();
  if (frame_channel_) {
    frame_channel_->SetMethodCallHandler(nullptr);
    frame_channel_.reset();
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (auto result = caption_.Handle(message, wparam, lparam)) {
    return *result;
  }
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
