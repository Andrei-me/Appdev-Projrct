import 'package:shared_preferences/shared_preferences.dart';

class ApiConfig {
  static const _compileTimeBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const _defaultBaseUrl = 'http://localhost/projexia_backend/api/v1';
  static const baseUrlPreferenceKey = 'projexia_api_base_url';

  static Future<String> getBaseUrl() async {
    if (_compileTimeBaseUrl.trim().isNotEmpty) {
      return _normalize(_compileTimeBaseUrl);
    }
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString(baseUrlPreferenceKey)?.trim();
    return (saved == null || saved.isEmpty)
        ? _defaultBaseUrl
        : _normalize(saved);
  }

  static Future<void> setBaseUrl(String value) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(baseUrlPreferenceKey, _normalize(value));
  }

  static String _normalize(String value) =>
      value.trim().replaceFirst(RegExp(r'/+$'), '');
}
