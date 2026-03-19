class AppConfig {
  final int aDisplayId;
  final int bDisplayId;
  final int captureFps;
  final int previewSize;
  final int clickDelay;
  final String theme;

  const AppConfig({
    this.aDisplayId = 0,
    this.bDisplayId = 0,
    this.captureFps = 30,
    this.previewSize = 25,
    this.clickDelay = 50,
    this.theme = 'dark',
  });

  AppConfig copyWith({
    int? aDisplayId,
    int? bDisplayId,
    int? captureFps,
    int? previewSize,
    int? clickDelay,
    String? theme,
  }) {
    return AppConfig(
      aDisplayId: aDisplayId ?? this.aDisplayId,
      bDisplayId: bDisplayId ?? this.bDisplayId,
      captureFps: captureFps ?? this.captureFps,
      previewSize: previewSize ?? this.previewSize,
      clickDelay: clickDelay ?? this.clickDelay,
      theme: theme ?? this.theme,
    );
  }

  factory AppConfig.fromMap(Map<String, dynamic> map) {
    return AppConfig(
      aDisplayId: map['aDisplayId'] as int? ?? 0,
      bDisplayId: map['bDisplayId'] as int? ?? 0,
      captureFps: map['captureFps'] as int? ?? 30,
      previewSize: map['previewSize'] as int? ?? 25,
      clickDelay: map['clickDelay'] as int? ?? 50,
      theme: map['theme'] as String? ?? 'dark',
    );
  }

  Map<String, dynamic> toMap() => {
        'aDisplayId': aDisplayId,
        'bDisplayId': bDisplayId,
        'captureFps': captureFps,
        'previewSize': previewSize,
        'clickDelay': clickDelay,
        'theme': theme,
      };
}
