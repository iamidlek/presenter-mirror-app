#ifndef RUNNER_PRESENTER_MIRROR_PLUGIN_H_
#define RUNNER_PRESENTER_MIRROR_PLUGIN_H_

#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <flutter/texture_registrar.h>

#include <memory>
#include <mutex>
#include <vector>
#include <thread>
#include <atomic>
#include <windows.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <wrl/client.h>

struct DisplayInfo {
    int id;
    std::string label;
    double x, y, width, height;
    double scaleFactor;
    bool isPrimary;
};

class PresenterMirrorPlugin {
 public:
  static void Register(flutter::FlutterEngine* engine);

 private:
  PresenterMirrorPlugin(flutter::FlutterEngine* engine);
  ~PresenterMirrorPlugin();

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  // Display management
  flutter::EncodableList GetDisplays();
  void SetBDisplay(int displayId);

  // Screen capture (DXGI Desktop Duplication)
  void StartCapture(int displayId, int fps,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void StopCapture();
  void CaptureFrame();

  // Mouse forwarding
  void ForwardMouseDown(const flutter::EncodableMap& args);
  void ForwardMouseMove(const flutter::EncodableMap& args);
  void ForwardMouseUp(const flutter::EncodableMap& args);
  void ForwardScroll(const flutter::EncodableMap& args);

  // Sync mode
  void SyncEnter();
  void SyncMove(const flutter::EncodableMap& args);
  void SyncLeave();
  void SyncLeaveAtWindowPosition(double x, double y);

  // Cursor monitor
  void StartMonitor();
  void StopMonitor();
  void TriggerCursorEscape(POINT cursorPos);

  // B overlay window
  void CreateBWindow(int displayId);
  void DestroyBWindow();

  // Cursor
  void WarpCursor(double x, double y);
  void ResetForwarder();

  // Coordinate conversion
  POINT ConvertCoords(const flutter::EncodableMap& args);

  // Config
  flutter::EncodableMap GetConfig();
  void SetConfig(const flutter::EncodableMap& config);

  // Window aspect ratio
  void SetWindowAspectRatio(double ratio);

  flutter::FlutterEngine* engine_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  flutter::TextureRegistrar* texture_registrar_;

  // B display state
  int b_display_id_ = 0;
  RECT b_bounds_ = {};
  double b_scale_factor_ = 1.0;

  // Forwarder state
  int generation_ = 0;
  bool is_dragging_ = false;
  bool drag_button_pressed_ = false;
  POINT saved_a_pos_ = {};
  POINT sync_enter_pos_ = {};

  // Capture state - DXGI Desktop Duplication
  int64_t texture_id_ = -1;
  std::atomic<bool> capturing_{false};
  std::thread capture_thread_;
  std::mutex buffer_mutex_;
  std::vector<uint8_t> pixel_buffer_;
  int capture_width_ = 0;
  int capture_height_ = 0;
  FlutterDesktopPixelBuffer flutter_pixel_buffer_ = {};
  std::unique_ptr<flutter::TextureVariant> texture_variant_;
  Microsoft::WRL::ComPtr<ID3D11Device> d3d_device_;
  Microsoft::WRL::ComPtr<ID3D11DeviceContext> d3d_context_;
  Microsoft::WRL::ComPtr<IDXGIOutputDuplication> dxgi_duplication_;
  Microsoft::WRL::ComPtr<ID3D11Texture2D> staging_texture_;

  // B overlay window
  HWND b_window_ = nullptr;

  // Cursor monitor
  std::atomic<bool> monitoring_{false};
  std::thread monitor_thread_;
  RECT monitor_b_bounds_ = {};
  RECT panel_bounds_ = {};
};

#endif  // RUNNER_PRESENTER_MIRROR_PLUGIN_H_
