#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "presenter_mirror_plugin.h"

// Static members for aspect ratio enforcement
double FlutterWindow::target_aspect_ratio = 0.0;
double FlutterWindow::header_height = 44.0;
int FlutterWindow::min_width = 640;
int FlutterWindow::min_height = 400;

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

  // Register our custom plugin
  PresenterMirrorPlugin::Register(flutter_controller_->engine());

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

    case WM_SIZING: {
      if (target_aspect_ratio <= 0) break;

      RECT* rect = reinterpret_cast<RECT*>(lparam);

      // Calculate non-client area (title bar, borders)
      RECT cr, wr;
      GetClientRect(hwnd, &cr);
      GetWindowRect(hwnd, &wr);
      int ncW = (wr.right - wr.left) - (cr.right - cr.left);
      int ncH = (wr.bottom - wr.top) - (cr.bottom - cr.top);

      int clientW = (rect->right - rect->left) - ncW;
      int clientH = (rect->bottom - rect->top) - ncH;

      bool heightDriven = (wparam == WMSZ_TOP || wparam == WMSZ_BOTTOM);

      if (heightDriven) {
        // Height changed → adjust width
        double mirrorH = clientH - header_height;
        if (mirrorH < 1) mirrorH = 1;
        double mirrorW = mirrorH * target_aspect_ratio;
        rect->right = rect->left + static_cast<int>(mirrorW) + ncW;
      } else {
        // Width changed → adjust height
        double mirrorH = static_cast<double>(clientW) / target_aspect_ratio;
        int newTotalH = static_cast<int>(mirrorH + header_height) + ncH;

        bool adjustTop = (wparam == WMSZ_TOPLEFT || wparam == WMSZ_TOPRIGHT);
        if (adjustTop) {
          rect->top = rect->bottom - newTotalH;
        } else {
          rect->bottom = rect->top + newTotalH;
        }
      }
      return TRUE;
    }

    case WM_GETMINMAXINFO: {
      if (target_aspect_ratio <= 0) break;
      MINMAXINFO* mmi = reinterpret_cast<MINMAXINFO*>(lparam);
      mmi->ptMinTrackSize.x = min_width;
      mmi->ptMinTrackSize.y = min_height;
      return 0;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
