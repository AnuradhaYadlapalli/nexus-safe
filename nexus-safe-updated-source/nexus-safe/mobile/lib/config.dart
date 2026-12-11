/// App-wide configuration.
///
/// The backend URL can be set at build time with:
///   flutter build apk --dart-define=API_BASE_URL=https://your-backend.example
/// and changed at runtime in the Backend settings dialog.
class AppConfig {
  static const String defaultBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );

  static const String assistanceKeyword = 'help nexus';
  static const String emergencyNumber = '112';

  /// Foreground monitoring interval. Deliberately not faster: the public OSM
  /// services are shared and cached for two minutes.
  static const Duration monitorInterval = Duration(seconds: 90);
}
