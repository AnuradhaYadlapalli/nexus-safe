import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';

/// Persists the backend URL. No user account and no journey data is stored.
class SettingsStore {
  static const _key = 'backend_base_url';

  Future<String> loadBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    if (saved == null || saved.trim().isEmpty) return AppConfig.defaultBaseUrl;
    return saved.trim();
  }

  Future<void> saveBaseUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, url.trim());
  }
}
