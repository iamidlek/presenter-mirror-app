import 'dart:io';
import 'package:flutter/services.dart';
import '../models/display_info.dart';
import '../models/mouse_payload.dart';
import '../models/app_config.dart';

class PlatformService {
  static const _channel = MethodChannel('com.presenter.mirror/native');

  static final PlatformService _instance = PlatformService._();
  factory PlatformService() => _instance;
  PlatformService._() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  // Callbacks from native
  void Function(List<DisplayInfo>)? onDisplaysUpdated;
  void Function(double x, double y)? onCursorEscaped;

  bool get isMac => Platform.isMacOS;

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'displaysUpdated':
        final list = (call.arguments as List)
            .map((e) => DisplayInfo.fromMap(Map<String, dynamic>.from(e)))
            .toList();
        onDisplaysUpdated?.call(list);
        break;
      case 'cursorEscaped':
        final args = Map<String, dynamic>.from(call.arguments);
        onCursorEscaped?.call(
          (args['x'] as num).toDouble(),
          (args['y'] as num).toDouble(),
        );
        break;
    }
  }

  // ── Display management ──

  Future<List<DisplayInfo>> getDisplays() async {
    final result = await _channel.invokeMethod('getDisplays');
    final list = (result as List).cast<Map>();
    return list
        .map((e) => DisplayInfo.fromMap(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> setBDisplay(int displayId) async {
    await _channel.invokeMethod('setBDisplay', {'displayId': displayId});
  }

  // ── Screen capture (returns texture ID) ──

  Future<int?> startCapture(int displayId, {int fps = 30}) async {
    final result = await _channel.invokeMethod('startCapture', {
      'displayId': displayId,
      'fps': fps,
    });
    return result as int?;
  }

  Future<void> stopCapture() async {
    await _channel.invokeMethod('stopCapture');
  }

  // ── Mouse forwarding (Forward mode) ──

  Future<void> forwardMouseDown(MousePayload payload) async {
    await _channel.invokeMethod('forwardMouseDown', payload.toMap());
  }

  Future<void> forwardMouseMove(MousePayload payload) async {
    await _channel.invokeMethod('forwardMouseMove', payload.toMap());
  }

  Future<void> forwardMouseUp(MousePayload payload) async {
    await _channel.invokeMethod('forwardMouseUp', payload.toMap());
  }

  Future<void> forwardScroll(MousePayload payload) async {
    await _channel.invokeMethod('forwardScroll', payload.toMap());
  }

  // ── Sync mode ──

  Future<void> syncEnter() async {
    await _channel.invokeMethod('syncEnter');
  }

  Future<void> syncMove(MousePayload payload) async {
    await _channel.invokeMethod('syncMove', payload.toMap());
  }

  Future<void> syncLeave() async {
    await _channel.invokeMethod('syncLeave');
  }

  Future<void> syncLeaveAtWindowPosition(double x, double y) async {
    await _channel.invokeMethod('syncLeaveAtWindowPosition', {'x': x, 'y': y});
  }

  Future<void> syncStartMonitor() async {
    await _channel.invokeMethod('syncStartMonitor');
  }

  Future<void> syncStopMonitor() async {
    await _channel.invokeMethod('syncStopMonitor');
  }

  // ── Cursor control ──

  Future<void> warpCursor(double x, double y) async {
    await _channel.invokeMethod('warpCursor', {'x': x, 'y': y});
  }

  Future<void> resetForwarder() async {
    await _channel.invokeMethod('resetForwarder');
  }

  // ── B overlay window ──

  Future<void> startMirror(int displayId) async {
    await _channel.invokeMethod('startMirror', {'displayId': displayId});
  }

  Future<void> stopMirror() async {
    await _channel.invokeMethod('stopMirror');
  }

  // ── Config ──

  Future<AppConfig> getConfig() async {
    final result = await _channel.invokeMethod('getConfig');
    if (result == null) return const AppConfig();
    return AppConfig.fromMap(Map<String, dynamic>.from(result));
  }

  Future<void> setConfig(AppConfig config) async {
    await _channel.invokeMethod('setConfig', config.toMap());
  }

  // ── Window ──

  Future<void> setWindowAspectRatio(double ratio) async {
    await _channel.invokeMethod('setWindowAspectRatio', {'ratio': ratio});
  }

  Future<void> checkPermissions() async {
    await _channel.invokeMethod('checkPermissions');
  }
}
