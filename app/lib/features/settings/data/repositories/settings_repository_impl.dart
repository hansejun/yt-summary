import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/config/app_config.dart';
import '../../domain/entities/app_settings.dart';
import '../../domain/repositories/settings_repository.dart';

/// shared_preferences 기반 설정 저장.
class SettingsRepositoryImpl implements SettingsRepository {
  SettingsRepositoryImpl(this._prefs);
  final SharedPreferences _prefs;

  static const _kBaseUrl = 'settings.base_url';
  static const _kToken = 'settings.token';
  static const _kUseFake = 'settings.use_fake';
  static const _kTheme = 'settings.theme';

  @override
  AppSettings load() {
    final themeName = _prefs.getString(_kTheme);
    return AppSettings(
      baseUrl: _prefs.getString(_kBaseUrl) ?? AppConfig.defaultBaseUrl,
      token: _prefs.getString(_kToken) ?? '',
      useFake: _prefs.getBool(_kUseFake) ?? AppConfig.useFakeByDefault,
      theme: AppThemePreference.values.firstWhere(
        (e) => e.name == themeName,
        orElse: () => AppThemePreference.values.firstWhere(
          (e) => e.name == AppConfig.defaultTheme,
          orElse: () => AppThemePreference.dark,
        ),
      ),
    );
  }

  @override
  Future<void> save(AppSettings s) async {
    await _prefs.setString(_kBaseUrl, s.baseUrl);
    await _prefs.setString(_kToken, s.token);
    await _prefs.setBool(_kUseFake, s.useFake);
    await _prefs.setString(_kTheme, s.theme.name);
  }
}
