#include "presenter_mirror_plugin.h"
#include "flutter_window.h"

#include <flutter/encodable_value.h>
#include <ShellScalingApi.h>
#include <dwmapi.h>

#include <cmath>
#include <string>
#include <sstream>
#include <chrono>

#pragma comment(lib, "Shcore.lib")
#pragma comment(lib, "d3d11.lib")
#pragma comment(lib, "dxgi.lib")

using flutter::EncodableMap;
using flutter::EncodableValue;
using flutter::EncodableList;
using Microsoft::WRL::ComPtr;

// ── Helper functions ──

static double GetDouble(const EncodableMap& map, const char* key) {
    auto it = map.find(EncodableValue(std::string(key)));
    if (it == map.end()) return 0.0;
    if (auto* d = std::get_if<double>(&it->second)) return *d;
    if (auto* i = std::get_if<int32_t>(&it->second)) return static_cast<double>(*i);
    if (auto* l = std::get_if<int64_t>(&it->second)) return static_cast<double>(*l);
    return 0.0;
}

static std::string GetString(const EncodableMap& map, const char* key) {
    auto it = map.find(EncodableValue(std::string(key)));
    if (it == map.end()) return "";
    if (auto* s = std::get_if<std::string>(&it->second)) return *s;
    return "";
}

static int GetInt(const EncodableMap& map, const char* key) {
    auto it = map.find(EncodableValue(std::string(key)));
    if (it == map.end()) return 0;
    if (auto* i = std::get_if<int32_t>(&it->second)) return *i;
    if (auto* l = std::get_if<int64_t>(&it->second)) return static_cast<int>(*l);
    if (auto* d = std::get_if<double>(&it->second)) return static_cast<int>(*d);
    return 0;
}

// ── Display enumeration ──

struct EnumDisplayData {
    std::vector<DisplayInfo> displays;
    int index = 0;
};

static BOOL CALLBACK MonitorEnumProc(HMONITOR hMonitor, HDC, LPRECT, LPARAM lParam) {
    auto* data = reinterpret_cast<EnumDisplayData*>(lParam);
    MONITORINFOEX info = {};
    info.cbSize = sizeof(info);
    GetMonitorInfo(hMonitor, &info);

    UINT dpiX = 96, dpiY = 96;
    GetDpiForMonitor(hMonitor, MDT_EFFECTIVE_DPI, &dpiX, &dpiY);

    DisplayInfo di;
    di.id = data->index;
    int w = info.rcMonitor.right - info.rcMonitor.left;
    int h = info.rcMonitor.bottom - info.rcMonitor.top;
    std::ostringstream label;
    label << "Display " << (data->index + 1) << " (" << w << "x" << h << ")";
    di.label = label.str();
    di.x = info.rcMonitor.left;
    di.y = info.rcMonitor.top;
    di.width = w;
    di.height = h;
    di.scaleFactor = dpiX / 96.0;
    di.isPrimary = (info.dwFlags & MONITORINFOF_PRIMARY) != 0;

    data->displays.push_back(di);
    data->index++;
    return TRUE;
}

// ── B overlay window class ──

static HCURSOR g_blank_cursor = nullptr;

static HCURSOR GetBlankCursor() {
    if (!g_blank_cursor) {
        int w = GetSystemMetrics(SM_CXCURSOR);
        int h = GetSystemMetrics(SM_CYCURSOR);
        std::vector<BYTE> andMask((w * h + 7) / 8, 0xFF);
        std::vector<BYTE> xorMask((w * h + 7) / 8, 0x00);
        g_blank_cursor = CreateCursor(
            GetModuleHandle(nullptr), 0, 0, w, h,
            andMask.data(), xorMask.data());
    }
    return g_blank_cursor;
}

static LRESULT CALLBACK OverlayWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
        case WM_SETCURSOR:
            SetCursor(GetBlankCursor());
            return TRUE;
        case WM_NCHITTEST:
            return HTTRANSPARENT;
    }
    return DefWindowProc(hwnd, msg, wp, lp);
}

static bool g_overlay_class_registered = false;

static void RegisterOverlayClass() {
    if (g_overlay_class_registered) return;
    WNDCLASS wc = {};
    wc.lpfnWndProc = OverlayWndProc;
    wc.hInstance = GetModuleHandle(nullptr);
    wc.lpszClassName = L"PresenterMirrorOverlay";
    RegisterClass(&wc);
    g_overlay_class_registered = true;
}

// ── Plugin registration ──

void PresenterMirrorPlugin::Register(flutter::FlutterEngine* engine) {
    auto plugin = std::make_unique<PresenterMirrorPlugin>(engine);
    plugin.release();
}

PresenterMirrorPlugin::PresenterMirrorPlugin(flutter::FlutterEngine* engine)
    : engine_(engine),
      texture_registrar_(engine->texture_registrar()) {
    channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
        engine->messenger(), "com.presenter.mirror/native",
        &flutter::StandardMethodCodec::GetInstance());

    channel_->SetMethodCallHandler(
        [this](const auto& call, auto result) {
            HandleMethodCall(call, std::move(result));
        });
}

PresenterMirrorPlugin::~PresenterMirrorPlugin() {
    StopCapture();
    StopMonitor();
    DestroyBWindow();
}

// ── Method call handler ──

void PresenterMirrorPlugin::HandleMethodCall(
    const flutter::MethodCall<EncodableValue>& method_call,
    std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {

    const auto& method = method_call.method_name();
    const auto* args_ptr = method_call.arguments();

    if (method == "getDisplays") {
        result->Success(EncodableValue(GetDisplays()));
    }
    else if (method == "setBDisplay") {
        if (auto* map = std::get_if<EncodableMap>(args_ptr)) {
            SetBDisplay(GetInt(*map, "displayId"));
        }
        result->Success();
    }
    else if (method == "startCapture") {
        if (auto* map = std::get_if<EncodableMap>(args_ptr)) {
            int displayId = GetInt(*map, "displayId");
            int fps = GetInt(*map, "fps");
            if (fps <= 0) fps = 30;
            StartCapture(displayId, fps, std::move(result));
        } else {
            result->Error("ARGS", "Missing args");
        }
        return;
    }
    else if (method == "stopCapture") {
        StopCapture();
        result->Success();
    }
    else if (method == "forwardMouseDown") {
        if (auto* map = std::get_if<EncodableMap>(args_ptr)) ForwardMouseDown(*map);
        result->Success();
    }
    else if (method == "forwardMouseMove") {
        if (auto* map = std::get_if<EncodableMap>(args_ptr)) ForwardMouseMove(*map);
        result->Success();
    }
    else if (method == "forwardMouseUp") {
        if (auto* map = std::get_if<EncodableMap>(args_ptr)) ForwardMouseUp(*map);
        result->Success();
    }
    else if (method == "forwardScroll") {
        if (auto* map = std::get_if<EncodableMap>(args_ptr)) ForwardScroll(*map);
        result->Success();
    }
    else if (method == "syncEnter") {
        SyncEnter();
        result->Success();
    }
    else if (method == "syncMove") {
        if (auto* map = std::get_if<EncodableMap>(args_ptr)) SyncMove(*map);
        result->Success();
    }
    else if (method == "syncLeave") {
        SyncLeave();
        result->Success();
    }
    else if (method == "syncLeaveAtWindowPosition") {
        if (auto* map = std::get_if<EncodableMap>(args_ptr)) {
            SyncLeaveAtWindowPosition(GetDouble(*map, "x"), GetDouble(*map, "y"));
        }
        result->Success();
    }
    else if (method == "syncStartMonitor") {
        StartMonitor();
        result->Success();
    }
    else if (method == "syncStopMonitor") {
        StopMonitor();
        result->Success();
    }
    else if (method == "warpCursor") {
        if (auto* map = std::get_if<EncodableMap>(args_ptr)) {
            WarpCursor(GetDouble(*map, "x"), GetDouble(*map, "y"));
        }
        result->Success();
    }
    else if (method == "resetForwarder") {
        ResetForwarder();
        result->Success();
    }
    else if (method == "startMirror") {
        if (auto* map = std::get_if<EncodableMap>(args_ptr)) {
            CreateBWindow(GetInt(*map, "displayId"));
        }
        result->Success();
    }
    else if (method == "stopMirror") {
        DestroyBWindow();
        result->Success();
    }
    else if (method == "getConfig") {
        result->Success(EncodableValue(GetConfig()));
    }
    else if (method == "setConfig") {
        if (auto* map = std::get_if<EncodableMap>(args_ptr)) SetConfig(*map);
        result->Success();
    }
    else if (method == "setWindowAspectRatio") {
        if (auto* map = std::get_if<EncodableMap>(args_ptr)) {
            SetWindowAspectRatio(GetDouble(*map, "ratio"));
        }
        result->Success();
    }
    else if (method == "checkPermissions") {
        result->Success();
    }
    else {
        result->NotImplemented();
    }
}

// ── Display management ──

EncodableList PresenterMirrorPlugin::GetDisplays() {
    EnumDisplayData data;
    EnumDisplayMonitors(nullptr, nullptr, MonitorEnumProc, reinterpret_cast<LPARAM>(&data));

    EncodableList list;
    for (const auto& d : data.displays) {
        EncodableMap bounds;
        bounds[EncodableValue("x")] = EncodableValue(d.x);
        bounds[EncodableValue("y")] = EncodableValue(d.y);
        bounds[EncodableValue("width")] = EncodableValue(d.width);
        bounds[EncodableValue("height")] = EncodableValue(d.height);

        EncodableMap display;
        display[EncodableValue("id")] = EncodableValue(d.id);
        display[EncodableValue("label")] = EncodableValue(d.label);
        display[EncodableValue("bounds")] = EncodableValue(bounds);
        display[EncodableValue("scaleFactor")] = EncodableValue(d.scaleFactor);
        display[EncodableValue("isPrimary")] = EncodableValue(d.isPrimary);
        list.push_back(EncodableValue(display));
    }
    return list;
}

void PresenterMirrorPlugin::SetBDisplay(int displayId) {
    b_display_id_ = displayId;

    EnumDisplayData data;
    EnumDisplayMonitors(nullptr, nullptr, MonitorEnumProc, reinterpret_cast<LPARAM>(&data));

    for (const auto& d : data.displays) {
        if (d.id == displayId) {
            b_bounds_ = {
                static_cast<LONG>(d.x),
                static_cast<LONG>(d.y),
                static_cast<LONG>(d.x + d.width),
                static_cast<LONG>(d.y + d.height)
            };
            b_scale_factor_ = d.scaleFactor;
            break;
        }
    }
}

// ── Coordinate conversion ──

POINT PresenterMirrorPlugin::ConvertCoords(const EncodableMap& args) {
    double x = GetDouble(args, "x");
    double y = GetDouble(args, "y");
    double previewW = GetDouble(args, "previewW");
    double previewH = GetDouble(args, "previewH");

    if (previewW <= 0 || previewH <= 0) return {0, 0};

    double sf = b_scale_factor_;
    double bw = b_bounds_.right - b_bounds_.left;
    double bh = b_bounds_.bottom - b_bounds_.top;

    LONG realX = static_cast<LONG>(b_bounds_.left * sf + (x / previewW) * bw * sf);
    LONG realY = static_cast<LONG>(b_bounds_.top * sf + (y / previewH) * bh * sf);

    return {realX, realY};
}

// ── Screen capture (DXGI Desktop Duplication) ──

void PresenterMirrorPlugin::StartCapture(int displayId, int fps,
    std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
    StopCapture();

    // Find display bounds
    EnumDisplayData data;
    EnumDisplayMonitors(nullptr, nullptr, MonitorEnumProc, reinterpret_cast<LPARAM>(&data));

    if (displayId < 0 || displayId >= static_cast<int>(data.displays.size())) {
        result->Success(EncodableValue());
        return;
    }

    const auto& display = data.displays[displayId];
    capture_width_ = static_cast<int>(display.width);
    capture_height_ = static_cast<int>(display.height);
    RECT displayRect = {
        static_cast<LONG>(display.x), static_cast<LONG>(display.y),
        static_cast<LONG>(display.x + display.width),
        static_cast<LONG>(display.y + display.height)
    };

    // Find the DXGI adapter and output matching the target display
    ComPtr<IDXGIFactory1> factory;
    if (FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&factory)))) {
        result->Success(EncodableValue());
        return;
    }

    ComPtr<IDXGIAdapter1> matchedAdapter;
    ComPtr<IDXGIOutput> matchedOutput;

    ComPtr<IDXGIAdapter1> adapter;
    for (UINT i = 0; factory->EnumAdapters1(i, &adapter) != DXGI_ERROR_NOT_FOUND; ++i) {
        ComPtr<IDXGIOutput> output;
        for (UINT j = 0; adapter->EnumOutputs(j, &output) != DXGI_ERROR_NOT_FOUND; ++j) {
            DXGI_OUTPUT_DESC desc;
            output->GetDesc(&desc);
            if (desc.DesktopCoordinates.left == displayRect.left &&
                desc.DesktopCoordinates.top == displayRect.top &&
                desc.DesktopCoordinates.right == displayRect.right &&
                desc.DesktopCoordinates.bottom == displayRect.bottom) {
                matchedAdapter = adapter;
                matchedOutput = output;
                break;
            }
            output.Reset();
        }
        if (matchedOutput) break;
        adapter.Reset();
    }

    if (!matchedOutput || !matchedAdapter) {
        result->Success(EncodableValue());
        return;
    }

    // Create D3D11 device on the matched adapter
    D3D_FEATURE_LEVEL featureLevel;
    HRESULT hr = D3D11CreateDevice(
        matchedAdapter.Get(), D3D_DRIVER_TYPE_UNKNOWN, nullptr,
        D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0, D3D11_SDK_VERSION,
        &d3d_device_, &featureLevel, &d3d_context_);
    if (FAILED(hr)) {
        result->Success(EncodableValue());
        return;
    }

    // Get IDXGIOutput1 for DuplicateOutput
    ComPtr<IDXGIOutput1> output1;
    hr = matchedOutput.As(&output1);
    if (FAILED(hr)) {
        result->Success(EncodableValue());
        return;
    }

    hr = output1->DuplicateOutput(d3d_device_.Get(), &dxgi_duplication_);
    if (FAILED(hr)) {
        result->Success(EncodableValue());
        return;
    }

    // Create staging texture for CPU read
    D3D11_TEXTURE2D_DESC stagingDesc = {};
    stagingDesc.Width = capture_width_;
    stagingDesc.Height = capture_height_;
    stagingDesc.MipLevels = 1;
    stagingDesc.ArraySize = 1;
    stagingDesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    stagingDesc.SampleDesc.Count = 1;
    stagingDesc.Usage = D3D11_USAGE_STAGING;
    stagingDesc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;

    hr = d3d_device_->CreateTexture2D(&stagingDesc, nullptr, &staging_texture_);
    if (FAILED(hr)) {
        dxgi_duplication_.Reset();
        result->Success(EncodableValue());
        return;
    }

    // Allocate pixel buffer (RGBA format for Flutter)
    {
        std::lock_guard<std::mutex> lock(buffer_mutex_);
        pixel_buffer_.resize(static_cast<size_t>(capture_width_) * capture_height_ * 4);
    }

    // Register Flutter pixel buffer texture
    auto callback = [this](size_t width, size_t height)
        -> const FlutterDesktopPixelBuffer* {
        std::lock_guard<std::mutex> lock(buffer_mutex_);
        if (pixel_buffer_.empty()) return nullptr;
        flutter_pixel_buffer_.buffer = pixel_buffer_.data();
        flutter_pixel_buffer_.width = static_cast<size_t>(capture_width_);
        flutter_pixel_buffer_.height = static_cast<size_t>(capture_height_);
        return &flutter_pixel_buffer_;
    };

    texture_variant_ = std::make_unique<flutter::TextureVariant>(
        flutter::PixelBufferTexture(callback));
    texture_id_ = texture_registrar_->RegisterTexture(texture_variant_.get());

    // Start capture thread
    capturing_ = true;
    int frameIntervalMs = 1000 / fps;

    capture_thread_ = std::thread([this, frameIntervalMs]() {
        while (capturing_) {
            CaptureFrame();
            std::this_thread::sleep_for(std::chrono::milliseconds(frameIntervalMs));
        }
    });

    result->Success(EncodableValue(texture_id_));
}

void PresenterMirrorPlugin::CaptureFrame() {
    if (!dxgi_duplication_) return;

    ComPtr<IDXGIResource> resource;
    DXGI_OUTDUPL_FRAME_INFO frameInfo;
    HRESULT hr = dxgi_duplication_->AcquireNextFrame(100, &frameInfo, &resource);

    if (hr == DXGI_ERROR_WAIT_TIMEOUT) return;
    if (FAILED(hr)) {
        // Access lost (display mode change, lock screen, etc.)
        // Stop capture gracefully; Flutter side will handle reconnection
        capturing_ = false;
        return;
    }

    ComPtr<ID3D11Texture2D> desktopTexture;
    hr = resource.As(&desktopTexture);
    if (SUCCEEDED(hr)) {
        // Copy desktop texture to staging texture for CPU access
        d3d_context_->CopyResource(staging_texture_.Get(), desktopTexture.Get());

        D3D11_MAPPED_SUBRESOURCE mapped;
        hr = d3d_context_->Map(staging_texture_.Get(), 0, D3D11_MAP_READ, 0, &mapped);
        if (SUCCEEDED(hr)) {
            std::lock_guard<std::mutex> lock(buffer_mutex_);

            // Convert BGRA (DXGI) to RGBA (Flutter) using 32-bit word operations
            for (int y = 0; y < capture_height_; y++) {
                const uint32_t* srcRow = reinterpret_cast<const uint32_t*>(
                    static_cast<const uint8_t*>(mapped.pData) + y * mapped.RowPitch);
                uint32_t* dstRow = reinterpret_cast<uint32_t*>(
                    pixel_buffer_.data() + y * capture_width_ * 4);

                for (int x = 0; x < capture_width_; x++) {
                    uint32_t pixel = srcRow[x];
                    // BGRA word (LE): 0xAARRGGBB → RGBA word (LE): 0xAABBGGRR
                    dstRow[x] = (pixel & 0xFF00FF00) |
                                ((pixel & 0x00FF0000) >> 16) |
                                ((pixel & 0x000000FF) << 16);
                }
            }

            d3d_context_->Unmap(staging_texture_.Get(), 0);
        }
    }

    dxgi_duplication_->ReleaseFrame();

    // Notify Flutter that a new frame is available
    if (texture_id_ >= 0) {
        texture_registrar_->MarkTextureFrameAvailable(texture_id_);
    }
}

void PresenterMirrorPlugin::StopCapture() {
    capturing_ = false;
    if (capture_thread_.joinable()) {
        capture_thread_.join();
    }

    if (texture_id_ >= 0) {
        texture_registrar_->UnregisterTexture(texture_id_);
        texture_id_ = -1;
    }

    dxgi_duplication_.Reset();
    staging_texture_.Reset();
    d3d_context_.Reset();
    d3d_device_.Reset();
    texture_variant_.reset();

    std::lock_guard<std::mutex> lock(buffer_mutex_);
    pixel_buffer_.clear();
    capture_width_ = 0;
    capture_height_ = 0;
}

// ── Mouse forwarding ──

void PresenterMirrorPlugin::ForwardMouseDown(const EncodableMap& args) {
    generation_++;
    POINT target = ConvertCoords(args);
    std::string button = GetString(args, "button");

    GetCursorPos(&saved_a_pos_);
    SetCursorPos(target.x, target.y);

    INPUT input = {};
    input.type = INPUT_MOUSE;
    input.mi.dwFlags = (button == "right") ? MOUSEEVENTF_RIGHTDOWN : MOUSEEVENTF_LEFTDOWN;
    SendInput(1, &input, sizeof(INPUT));

    is_dragging_ = true;
    drag_button_pressed_ = true;
}

void PresenterMirrorPlugin::ForwardMouseMove(const EncodableMap& args) {
    if (!is_dragging_) return;
    POINT target = ConvertCoords(args);
    SetCursorPos(target.x, target.y);
}

void PresenterMirrorPlugin::ForwardMouseUp(const EncodableMap& args) {
    POINT target = ConvertCoords(args);

    if (drag_button_pressed_) {
        INPUT input = {};
        input.type = INPUT_MOUSE;
        input.mi.dwFlags = MOUSEEVENTF_LEFTUP;
        SendInput(1, &input, sizeof(INPUT));
    }

    is_dragging_ = false;
    drag_button_pressed_ = false;
    SetCursorPos(saved_a_pos_.x, saved_a_pos_.y);
}

void PresenterMirrorPlugin::ForwardScroll(const EncodableMap& args) {
    POINT target = ConvertCoords(args);
    double scrollDelta = GetDouble(args, "scrollDelta");

    POINT savedPos;
    GetCursorPos(&savedPos);
    SetCursorPos(target.x, target.y);

    INPUT input = {};
    input.type = INPUT_MOUSE;
    input.mi.dwFlags = MOUSEEVENTF_WHEEL;
    input.mi.mouseData = static_cast<DWORD>(-scrollDelta * WHEEL_DELTA / 3);
    SendInput(1, &input, sizeof(INPUT));

    SetCursorPos(savedPos.x, savedPos.y);
}

// ── Sync mode ──

void PresenterMirrorPlugin::SyncEnter() {
    GetCursorPos(&sync_enter_pos_);
}

void PresenterMirrorPlugin::SyncMove(const EncodableMap& args) {
    POINT target = ConvertCoords(args);
    SetCursorPos(target.x, target.y);
}

void PresenterMirrorPlugin::SyncLeave() {
    SetCursorPos(sync_enter_pos_.x, sync_enter_pos_.y);
}

void PresenterMirrorPlugin::SyncLeaveAtWindowPosition(double x, double y) {
    HWND hwnd = FindWindow(L"FLUTTER_RUNNER_WIN32_WINDOW", nullptr);
    if (!hwnd) return;

    // Convert Flutter client-area coordinates to screen coordinates
    POINT clientOrigin = {0, 0};
    ClientToScreen(hwnd, &clientOrigin);

    int screenX = clientOrigin.x + static_cast<int>(x);
    int screenY = clientOrigin.y + static_cast<int>(y);
    SetCursorPos(screenX, screenY);
}

// ── Cursor monitor ──

void PresenterMirrorPlugin::StartMonitor() {
    StopMonitor();

    HWND hwnd = FindWindow(L"FLUTTER_RUNNER_WIN32_WINDOW", nullptr);
    if (!hwnd) return;

    // Calculate mirror panel bounds in screen coordinates
    RECT clientRect;
    GetClientRect(hwnd, &clientRect);
    POINT clientOrigin = {0, 0};
    ClientToScreen(hwnd, &clientOrigin);

    double headerH = FlutterWindow::header_height;
    panel_bounds_ = {
        clientOrigin.x,
        static_cast<LONG>(clientOrigin.y + headerH),
        clientOrigin.x + (clientRect.right - clientRect.left),
        clientOrigin.y + (clientRect.bottom - clientRect.top)
    };

    // Copy B display bounds for monitor thread
    monitor_b_bounds_ = b_bounds_;

    monitoring_ = true;
    monitor_thread_ = std::thread([this]() {
        // Grace period before starting monitor (matches macOS: 400ms)
        std::this_thread::sleep_for(std::chrono::milliseconds(400));
        if (!monitoring_) return;

        static constexpr int kEdgeThresholdPx = 2;
        static constexpr int kEdgeFramesToEscape = 12;  // ~200ms at 16ms tick
        int edgeFrameCount = 0;

        while (monitoring_) {
            POINT cursorPos;
            GetCursorPos(&cursorPos);

            bool isOutside = cursorPos.x < monitor_b_bounds_.left ||
                             cursorPos.x > monitor_b_bounds_.right ||
                             cursorPos.y < monitor_b_bounds_.top ||
                             cursorPos.y > monitor_b_bounds_.bottom;

            bool isAtEdge = cursorPos.x <= monitor_b_bounds_.left + kEdgeThresholdPx ||
                            cursorPos.x >= monitor_b_bounds_.right - kEdgeThresholdPx ||
                            cursorPos.y <= monitor_b_bounds_.top + kEdgeThresholdPx ||
                            cursorPos.y >= monitor_b_bounds_.bottom - kEdgeThresholdPx;

            if (isOutside) {
                TriggerCursorEscape(cursorPos);
                return;
            }

            if (isAtEdge) {
                edgeFrameCount++;
                if (edgeFrameCount >= kEdgeFramesToEscape) {
                    TriggerCursorEscape(cursorPos);
                    return;
                }
            } else {
                edgeFrameCount = 0;
            }

            std::this_thread::sleep_for(std::chrono::milliseconds(16));
        }
    });
}

void PresenterMirrorPlugin::StopMonitor() {
    monitoring_ = false;
    if (monitor_thread_.joinable()) {
        monitor_thread_.join();
    }
}

void PresenterMirrorPlugin::TriggerCursorEscape(POINT cursorPos) {
    monitoring_ = false;

    // Map B display cursor position back to panel coordinates
    double bw = static_cast<double>(monitor_b_bounds_.right - monitor_b_bounds_.left);
    double bh = static_cast<double>(monitor_b_bounds_.bottom - monitor_b_bounds_.top);
    double pw = static_cast<double>(panel_bounds_.right - panel_bounds_.left);
    double ph = static_cast<double>(panel_bounds_.bottom - panel_bounds_.top);

    double ratioX = (cursorPos.x - monitor_b_bounds_.left) / bw;
    double ratioY = (cursorPos.y - monitor_b_bounds_.top) / bh;

    double panelX = panel_bounds_.left + ratioX * pw;
    double panelY = panel_bounds_.top + ratioY * ph;

    // Warp cursor to mapped position
    SetCursorPos(static_cast<int>(panelX), static_cast<int>(panelY));

    // Notify Flutter to update sync state
    EncodableMap args;
    args[EncodableValue("x")] = EncodableValue(panelX);
    args[EncodableValue("y")] = EncodableValue(panelY);
    channel_->InvokeMethod("cursorEscaped",
        std::make_unique<EncodableValue>(EncodableValue(args)));
}

// ── B overlay window ──

void PresenterMirrorPlugin::CreateBWindow(int displayId) {
    DestroyBWindow();

    EnumDisplayData data;
    EnumDisplayMonitors(nullptr, nullptr, MonitorEnumProc, reinterpret_cast<LPARAM>(&data));

    if (displayId < 0 || displayId >= static_cast<int>(data.displays.size())) return;

    const auto& display = data.displays[displayId];

    RegisterOverlayClass();

    // Create a transparent, topmost, input-transparent overlay window
    b_window_ = CreateWindowEx(
        WS_EX_TOPMOST | WS_EX_LAYERED | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW,
        L"PresenterMirrorOverlay",
        L"",
        WS_POPUP | WS_VISIBLE,
        static_cast<int>(display.x), static_cast<int>(display.y),
        static_cast<int>(display.width), static_cast<int>(display.height),
        nullptr, nullptr, GetModuleHandle(nullptr), nullptr);

    if (b_window_) {
        // Make almost fully transparent (alpha=1) but present for cursor hiding
        SetLayeredWindowAttributes(b_window_, 0, 1, LWA_ALPHA);
        ShowWindow(b_window_, SW_SHOWNOACTIVATE);
    }
}

void PresenterMirrorPlugin::DestroyBWindow() {
    if (b_window_) {
        DestroyWindow(b_window_);
        b_window_ = nullptr;
    }
}

// ── Cursor control ──

void PresenterMirrorPlugin::WarpCursor(double x, double y) {
    SetCursorPos(static_cast<int>(x), static_cast<int>(y));
}

void PresenterMirrorPlugin::ResetForwarder() {
    generation_++;
    is_dragging_ = false;
    drag_button_pressed_ = false;
}

// ── Window aspect ratio ──

void PresenterMirrorPlugin::SetWindowAspectRatio(double ratio) {
    if (ratio <= 0) {
        FlutterWindow::target_aspect_ratio = 0;
        return;
    }

    FlutterWindow::target_aspect_ratio = ratio;

    HWND hwnd = FindWindow(L"FLUTTER_RUNNER_WIN32_WINDOW", nullptr);
    if (!hwnd) return;

    // Calculate non-client area dimensions (title bar, borders)
    RECT cr, wr;
    GetClientRect(hwnd, &cr);
    GetWindowRect(hwnd, &wr);
    int ncW = (wr.right - wr.left) - (cr.right - cr.left);
    int ncH = (wr.bottom - wr.top) - (cr.bottom - cr.top);

    int clientW = cr.right - cr.left;
    double headerH = FlutterWindow::header_height;

    // Calculate new height to match aspect ratio
    double mirrorH = static_cast<double>(clientW) / ratio;
    int newWindowH = static_cast<int>(mirrorH + headerH) + ncH;

    // Update minimum window size
    double minClientW = 640.0;
    double minMirrorH = minClientW / ratio;
    FlutterWindow::min_width = static_cast<int>(minClientW) + ncW;
    FlutterWindow::min_height = static_cast<int>(minMirrorH + headerH) + ncH;

    // Adjust current window, keeping top edge fixed
    SetWindowPos(hwnd, nullptr, 0, 0,
        wr.right - wr.left, newWindowH,
        SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
}

// ── Config (Windows Registry) ──

EncodableMap PresenterMirrorPlugin::GetConfig() {
    EncodableMap config;
    HKEY hKey;
    if (RegOpenKeyEx(HKEY_CURRENT_USER, L"Software\\PresenterMirror", 0, KEY_READ, &hKey) == ERROR_SUCCESS) {
        DWORD value = 0, size = sizeof(DWORD);
        if (RegQueryValueEx(hKey, L"bDisplayId", nullptr, nullptr, (LPBYTE)&value, &size) == ERROR_SUCCESS)
            config[EncodableValue("bDisplayId")] = EncodableValue(static_cast<int>(value));
        if (RegQueryValueEx(hKey, L"aDisplayId", nullptr, nullptr, (LPBYTE)&value, &size) == ERROR_SUCCESS)
            config[EncodableValue("aDisplayId")] = EncodableValue(static_cast<int>(value));
        if (RegQueryValueEx(hKey, L"captureFps", nullptr, nullptr, (LPBYTE)&value, &size) == ERROR_SUCCESS)
            config[EncodableValue("captureFps")] = EncodableValue(static_cast<int>(value));
        RegCloseKey(hKey);
    }
    // Defaults
    if (config.find(EncodableValue("bDisplayId")) == config.end())
        config[EncodableValue("bDisplayId")] = EncodableValue(0);
    if (config.find(EncodableValue("aDisplayId")) == config.end())
        config[EncodableValue("aDisplayId")] = EncodableValue(0);
    if (config.find(EncodableValue("captureFps")) == config.end())
        config[EncodableValue("captureFps")] = EncodableValue(30);
    if (config.find(EncodableValue("previewSize")) == config.end())
        config[EncodableValue("previewSize")] = EncodableValue(25);
    if (config.find(EncodableValue("clickDelay")) == config.end())
        config[EncodableValue("clickDelay")] = EncodableValue(50);
    if (config.find(EncodableValue("theme")) == config.end())
        config[EncodableValue("theme")] = EncodableValue(std::string("dark"));
    return config;
}

void PresenterMirrorPlugin::SetConfig(const EncodableMap& config) {
    HKEY hKey;
    if (RegCreateKeyEx(HKEY_CURRENT_USER, L"Software\\PresenterMirror", 0, nullptr,
            0, KEY_WRITE, nullptr, &hKey, nullptr) == ERROR_SUCCESS) {
        int val;
        val = GetInt(config, "bDisplayId");
        RegSetValueEx(hKey, L"bDisplayId", 0, REG_DWORD, (const BYTE*)&val, sizeof(DWORD));
        val = GetInt(config, "aDisplayId");
        RegSetValueEx(hKey, L"aDisplayId", 0, REG_DWORD, (const BYTE*)&val, sizeof(DWORD));
        val = GetInt(config, "captureFps");
        RegSetValueEx(hKey, L"captureFps", 0, REG_DWORD, (const BYTE*)&val, sizeof(DWORD));
        RegCloseKey(hKey);
    }
}
