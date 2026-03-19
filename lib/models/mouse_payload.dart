class MousePayload {
  final double x;
  final double y;
  final double previewW;
  final double previewH;
  final String? button;
  final double? scrollDelta;

  const MousePayload({
    required this.x,
    required this.y,
    required this.previewW,
    required this.previewH,
    this.button,
    this.scrollDelta,
  });

  Map<String, dynamic> toMap() => {
        'x': x,
        'y': y,
        'previewW': previewW,
        'previewH': previewH,
        if (button != null) 'button': button,
        if (scrollDelta != null) 'scrollDelta': scrollDelta,
      };
}
