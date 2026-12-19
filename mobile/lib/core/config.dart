import 'dart:io' show Platform;

/// Where the backend runs.
///
/// Defaults reach Docker Compose on your Mac from an emulator or simulator.
/// For a real phone, pass the tunnel's address:
/// `fvm flutter run --dart-define=API_BASE_URL=https://your-tunnel.trycloudflare.com`
class AppConfig {
  const AppConfig._();

  static const String _override = String.fromEnvironment('API_BASE_URL');

  static String get apiBaseUrl {
    final url = _override.isNotEmpty
        ? _override
        // The Android emulator reaches the host Mac at 10.0.2.2; the iOS Simulator shares its network.
        : (Platform.isAndroid ? 'http://10.0.2.2:8000' : 'http://localhost:8000');
    return url.endsWith('/') ? url.substring(0, url.length - 1) : url;
  }
}
