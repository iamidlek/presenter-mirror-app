import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:provider/provider.dart';
import '../models/mouse_payload.dart';
import '../providers/app_state.dart';

class MirrorPanel extends StatelessWidget {
  const MirrorPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    final display = state.selectedDisplay;
    final aspectRatio = display != null
        ? display.bounds.width / display.bounds.height
        : 16.0 / 9.0;

    return state.isCapturing && state.textureId != null
        ? _CaptureView(textureId: state.textureId!, aspectRatio: aspectRatio)
        : _PlaceholderView(error: state.captureError);
  }
}

class _CaptureView extends StatefulWidget {
  final int textureId;
  final double aspectRatio;

  const _CaptureView({required this.textureId, required this.aspectRatio});

  @override
  State<_CaptureView> createState() => _CaptureViewState();
}

class _CaptureViewState extends State<_CaptureView> {
  bool _isDragging = false;

  MousePayload _makePayload(
    Offset localPosition,
    Size size, {
    String? button,
    double? scrollDelta,
  }) {
    return MousePayload(
      x: localPosition.dx,
      y: localPosition.dy,
      previewW: size.width,
      previewH: size.height,
      button: button,
      scrollDelta: scrollDelta,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);

        return MouseRegion(
          onEnter: (_) => state.onMouseEnter(size.width, size.height),
          onExit: (event) {
            if (_isDragging) {
              _isDragging = false;
            }
            if (state.isSynced) {
              // event.position is in FlutterView (window) coordinates
              state.onMouseLeaveWithPosition(
                event.position.dx,
                event.position.dy,
              );
            }
          },
          onHover: (event) {
            if (state.isSynced) {
              state.onMouseMove(
                _makePayload(event.localPosition, size),
              );
            }
          },
          child: Listener(
            onPointerDown: (event) {
              final button = event.buttons == kSecondaryMouseButton
                  ? 'right'
                  : 'left';
              _isDragging = true;
              state.onMouseDown(
                _makePayload(event.localPosition, size, button: button),
              );
            },
            onPointerMove: (event) {
              if (_isDragging) {
                state.onMouseMove(
                  _makePayload(event.localPosition, size),
                );
              }
            },
            onPointerUp: (event) {
              _isDragging = false;
              state.onMouseUp(
                _makePayload(event.localPosition, size),
              );
            },
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                final delta = event.scrollDelta.dy > 0 ? 3.0 : -3.0;
                state.onScroll(
                  _makePayload(
                    event.localPosition,
                    size,
                    scrollDelta: delta,
                  ),
                );
              }
            },
            child: Container(
              color: Colors.black,
              width: double.infinity,
              height: double.infinity,
              child: FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: widget.aspectRatio * 1000,
                  height: 1000,
                  child: Texture(textureId: widget.textureId),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PlaceholderView extends StatelessWidget {
  final String? error;

  const _PlaceholderView({this.error});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black,
      child: Center(
        child: Text(
          error ?? 'Select a target display to begin',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.5),
            fontSize: 14,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
