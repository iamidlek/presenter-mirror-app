class DisplayBounds {
  final double x;
  final double y;
  final double width;
  final double height;

  const DisplayBounds({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  factory DisplayBounds.fromMap(Map<String, dynamic> map) {
    return DisplayBounds(
      x: (map['x'] as num).toDouble(),
      y: (map['y'] as num).toDouble(),
      width: (map['width'] as num).toDouble(),
      height: (map['height'] as num).toDouble(),
    );
  }

  Map<String, dynamic> toMap() => {
        'x': x,
        'y': y,
        'width': width,
        'height': height,
      };
}

class DisplayInfo {
  final int id;
  final String label;
  final DisplayBounds bounds;
  final double scaleFactor;
  final bool isPrimary;

  const DisplayInfo({
    required this.id,
    required this.label,
    required this.bounds,
    required this.scaleFactor,
    required this.isPrimary,
  });

  factory DisplayInfo.fromMap(Map<String, dynamic> map) {
    return DisplayInfo(
      id: map['id'] as int,
      label: map['label'] as String,
      bounds: DisplayBounds.fromMap(Map<String, dynamic>.from(map['bounds'])),
      scaleFactor: (map['scaleFactor'] as num).toDouble(),
      isPrimary: map['isPrimary'] as bool,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'label': label,
        'bounds': bounds.toMap(),
        'scaleFactor': scaleFactor,
        'isPrimary': isPrimary,
      };
}
