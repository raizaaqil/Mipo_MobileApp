import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_colors.dart';
import '../core/app_strings.dart';
import '../services/mipo_api_service.dart';

/// Pengaturan: bahasa, mode gelap, notifikasi.
/// Disimpan di perangkat (SharedPreferences) dan disinkronkan ke MySQL (`users`).
class SettingsProvider extends ChangeNotifier {
  static const _kLang = 'settings.language';
  static const _kDark = 'settings.dark_mode';
  static const _kNotif = 'settings.notifications';
  static const _kRingtone = 'settings.alarm_ringtone';
  static const _kUserId = 'auth.user_id';

  SharedPreferences? _prefs;
  String _language = 'id';
  bool _darkMode = false;
  bool _notifications = true;
  String _alarmRingtone = 'alarm_lembut';

  String get language => _language;
  bool get darkMode => _darkMode;
  bool get notifications => _notifications;
  String get alarmRingtone => _alarmRingtone;

  ThemeMode get themeMode => _darkMode ? ThemeMode.dark : ThemeMode.light;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final deviceLang =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    _language = _prefs!.getString(_kLang) ?? (deviceLang == 'id' ? 'id' : 'en');
    _darkMode = _prefs!.getBool(_kDark) ?? false;
    _notifications = _prefs!.getBool(_kNotif) ?? true;
    _alarmRingtone = _prefs!.getString(_kRingtone) ?? 'alarm_lembut';
    _publish();
  }

  void _publish() {
    AppColors.dark = _darkMode;
    AppStrings.lang = _language;
  }

  Future<void> setLanguage(String code) async {
    if (code != 'id' && code != 'en') return;
    _language = code;
    _publish();
    notifyListeners();
    await _prefs?.setString(_kLang, code);
    await _syncRemote();
  }

  Future<void> setDarkMode(bool value) async {
    _darkMode = value;
    _publish();
    notifyListeners();
    await _prefs?.setBool(_kDark, value);
    await _syncRemote();
  }

  Future<void> setNotifications(bool value) async {
    _notifications = value;
    notifyListeners();
    await _prefs?.setBool(_kNotif, value);
    await _syncRemote();
  }
    Future<void> setAlarmRingtone(String ringtoneId) async {
    _alarmRingtone = ringtoneId;
    notifyListeners();
    await _prefs?.setString(_kRingtone, ringtoneId);
  }

  void applyRemote(Map<String, dynamic> row) {
    final lang = row['language'];
    if (lang == 'id' || lang == 'en') _language = lang as String;
    if (row['dark_mode'] is bool) _darkMode = row['dark_mode'] as bool;
    if (row['notifications_enabled'] is bool) {
      _notifications = row['notifications_enabled'] as bool;
    }
    _prefs?.setString(_kLang, _language);
    _prefs?.setBool(_kDark, _darkMode);
    _prefs?.setBool(_kNotif, _notifications);
    _publish();
    notifyListeners();
  }

  Future<void> _syncRemote() async {
    try {
      final uid = _prefs?.getInt(_kUserId);
      if (uid == null || uid <= 0) return;
      await MipoApiService.authPost({
        'action': 'update_profile',
        'user_id': uid,
        'language': _language,
        'dark_mode': _darkMode,
        'notifications_enabled': _notifications,
      });
    } catch (_) {}
  }
}
