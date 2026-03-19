import 'package:flutter/material.dart';
import '../models/display_info.dart';
import '../models/app_config.dart';
import '../models/mouse_payload.dart';
import '../services/platform_service.dart';

class AppState extends ChangeNotifier {
  final PlatformService _platform = PlatformService();

  List<DisplayInfo> _displays = [];
  int? _selectedBId;
  bool _isSynced = false;
  bool _isCapturing = false;
  int? _textureId;
  String? _captureError;
  bool _loading = true;
  AppConfig _config = const AppConfig();

  // Grace period for sync mode
  DateTime? _syncGraceUntil;
  static const _syncGraceMs = 400;

  // Throttle for mouse move
  DateTime _lastMoveTime = DateTime(0);
  static const _moveThrottleMs = 16;

  // Getters
  List<DisplayInfo> get displays => _displays;
  int? get selectedBId => _selectedBId;
  bool get isSynced => _isSynced;
  bool get isCapturing => _isCapturing;
  int? get textureId => _textureId;
  String? get captureError => _captureError;
  bool get loading => _loading;
  AppConfig get config => _config;
  bool get isMac => _platform.isMac;

  DisplayInfo? get selectedDisplay {
    if (_selectedBId == null) return null;
    try {
      return _displays.firstWhere((d) => d.id == _selectedBId);
    } catch (_) {
      return null;
    }
  }

  AppState() {
    _platform.onDisplaysUpdated = _onDisplaysUpdated;
    _platform.onCursorEscaped = _onCursorEscaped;
    _init();
  }

  Future<void> _init() async {
    try {
      _config = await _platform.getConfig();
      _displays = await _platform.getDisplays();

      if (_config.bDisplayId != 0 &&
          _displays.any((d) => d.id == _config.bDisplayId)) {
        _selectedBId = _config.bDisplayId;
      }

      await _platform.checkPermissions();
    } catch (e) {
      debugPrint('Init error: $e');
    } finally {
      _loading = false;
      notifyListeners();
    }

    if (_selectedBId != null) {
      // Set aspect ratio for restored display (same as selectBDisplay does)
      final display = selectedDisplay;
      if (display != null) {
        final ratio = display.bounds.width / display.bounds.height;
        await _platform.setWindowAspectRatio(ratio);
      }
      await _startCapture();
    }
  }

  void _onDisplaysUpdated(List<DisplayInfo> displays) {
    _displays = displays;
    if (_selectedBId != null && !displays.any((d) => d.id == _selectedBId)) {
      final primary = displays.where((d) => d.isPrimary).firstOrNull;
      _selectedBId = primary?.id;

      // Update aspect ratio for the fallback display
      if (_selectedBId != null) {
        final display = selectedDisplay;
        if (display != null) {
          final ratio = display.bounds.width / display.bounds.height;
          _platform.setWindowAspectRatio(ratio);
        }
      }
    }
    notifyListeners();
  }

  void _onCursorEscaped(double x, double y) {
    if (_isSynced) {
      _isSynced = false;
      _platform.syncStopMonitor();
      // Cursor warp is already handled on the native side
      _platform.resetForwarder();
      notifyListeners();
    }
  }

  // ── Display selection ──

  Future<void> selectBDisplay(int displayId) async {
    if (_selectedBId == displayId) return;

    // Stop existing capture
    if (_isCapturing) {
      await _platform.stopCapture();
      await _platform.stopMirror();
      _isCapturing = false;
      _textureId = null;
    }

    // Turn off sync mode
    if (_isSynced) {
      _isSynced = false;
      await _platform.syncStopMonitor();
      await _platform.syncLeave();
    }

    _selectedBId = displayId;
    _captureError = null;

    // Save config
    _config = _config.copyWith(bDisplayId: displayId);
    await _platform.setConfig(_config);

    // Set aspect ratio
    final display = selectedDisplay;
    if (display != null) {
      final ratio = display.bounds.width / display.bounds.height;
      await _platform.setWindowAspectRatio(ratio);
    }

    notifyListeners();
    await _startCapture();
  }

  Future<void> _startCapture() async {
    if (_selectedBId == null) return;

    try {
      await _platform.setBDisplay(_selectedBId!);
      await _platform.startMirror(_selectedBId!);

      final texId = await _platform.startCapture(
        _selectedBId!,
        fps: _config.captureFps,
      );

      if (texId != null) {
        _textureId = texId;
        _isCapturing = true;
        _captureError = null;
      } else {
        _captureError = 'Failed to start capture';
      }
    } catch (e) {
      _captureError = e.toString();
    }
    notifyListeners();
  }

  // ── Sync mode ──

  Future<void> toggleSync() async {
    if (_isSynced) {
      await _syncOff();
    } else {
      await _syncOn();
    }
  }

  Future<void> _syncOn() async {
    if (_selectedBId == null) return;

    await _platform.resetForwarder();

    final display = selectedDisplay;
    if (display != null) {
      final centerX = display.bounds.x + display.bounds.width / 2;
      final centerY = display.bounds.y + display.bounds.height / 2;
      await _platform.warpCursor(centerX, centerY);
    }

    _isSynced = true;
    _syncGraceUntil = DateTime.now().add(
      const Duration(milliseconds: _syncGraceMs),
    );

    // Start cursor monitor immediately (bounds calculated on native side)
    await _platform.syncStartMonitor();

    notifyListeners();
  }

  Future<void> _syncOff() async {
    _isSynced = false;
    await _platform.syncStopMonitor();
    await _platform.syncLeave();
    await _platform.resetForwarder();
    notifyListeners();
  }

  Future<void> onSyncOff() async {
    if (!_isSynced) return;
    await _syncOff();
  }

  Future<void> onWindowBlur() async {
    if (_isSynced) {
      await _syncOff();
    }
  }

  // ── Mouse forwarding ──

  bool get _inGracePeriod =>
      _syncGraceUntil != null && DateTime.now().isBefore(_syncGraceUntil!);

  Future<void> onMouseEnter(double previewW, double previewH) async {
    if (_isSynced) {
      await _platform.syncEnter();
    }
  }

  Future<void> onMouseDown(MousePayload payload) async {
    if (!_isSynced) return;
    await _platform.forwardMouseDown(payload);
  }

  Future<void> onMouseMove(MousePayload payload) async {
    if (!_isSynced) return;
    final now = DateTime.now();
    if (now.difference(_lastMoveTime).inMilliseconds < _moveThrottleMs) return;
    _lastMoveTime = now;

    await _platform.syncMove(payload);
  }

  Future<void> onMouseUp(MousePayload payload) async {
    if (!_isSynced) return;
    await _platform.forwardMouseUp(payload);
  }

  Future<void> onMouseLeave() async {
    // Handled by onMouseLeaveWithPosition when synced
  }

  Future<void> onMouseLeaveWithPosition(double windowX, double windowY) async {
    if (!_isSynced || _inGracePeriod) return;
    _isSynced = false;
    await _platform.syncStopMonitor();
    await _platform.syncLeaveAtWindowPosition(windowX, windowY);
    await _platform.resetForwarder();
    notifyListeners();
  }

  Future<void> onScroll(MousePayload payload) async {
    if (!_isSynced) return;
    await _platform.forwardScroll(payload);
  }

  @override
  void dispose() {
    _platform.onDisplaysUpdated = null;
    _platform.onCursorEscaped = null;
    if (_isCapturing) {
      _platform.stopCapture();
      _platform.stopMirror();
    }
    super.dispose();
  }
}
