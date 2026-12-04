import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/mipo_store.dart';
import '../services/mipo_api_service.dart';
import 'settings_provider.dart';

class AuthResult {
  final String? errorKey;
  final bool needsEmailConfirm;
  const AuthResult.ok()
      : errorKey = null,
        needsEmailConfirm = false;
  const AuthResult.error(String key)
      : errorKey = key,
        needsEmailConfirm = false;
  const AuthResult.needsConfirm()
      : errorKey = null,
        needsEmailConfirm = true;
  bool get isOk => errorKey == null;
}

class AuthProvider extends ChangeNotifier {
  static const _kUserId = 'auth.user_id';

  AuthProvider(this._settings) {
    _restoreSession();
  }

  final SettingsProvider _settings;
  bool _loadingProfile = false;
  int? _userId;

  Map<String, dynamic>? profile;
  String? profileErrorKey;

  bool get isLoggedIn => _userId != null && _userId! > 0;
  bool get profileLoaded => profile != null;
  int? get userId => _userId;

  String get name => (profile?['name'] as String?) ?? '';
  String get email => (profile?['email'] as String?) ?? '';
  int? get age => profile?['age'] as int?;
  String get education => (profile?['education_level'] as String?) ?? '';
  String get petName => (profile?['pet_name'] as String?) ?? 'Mipo';
  String? get photoUrl {
    final p = profile?['photo_url'] as String?;
    if (p == null || p.isEmpty) return null;
    final fileName = p.split('/').last;
    return '${MipoApiService.baseUrl}/api_auth.php?action=photo&file=${Uri.encodeComponent(fileName)}';
  }

  Future<void> _restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final savedId = prefs.getInt(_kUserId);
    if (savedId != null && savedId > 0) {
      _userId = savedId;
      notifyListeners();
      await loadProfile();
    }
  }

  Future<void> loadProfile() async {
    if (_loadingProfile || _userId == null) return;
    _loadingProfile = true;
    profileErrorKey = null;
    notifyListeners();
    try {
      final res = await MipoApiService.authPost({
        'action': 'profile',
        'user_id': _userId,
      });
      if (res['status'] == 'success' && res['user'] != null) {
        profile = Map<String, dynamic>.from(res['user'] as Map);
        _settings.applyRemote(profile!);
        await MipoStore.instance.loadFromBackend(_userId!);
      } else {
        profileErrorKey = (res['error_key'] as String?) ?? 'err_generic';
      }
    } catch (e) {
      profileErrorKey = _mapGeneric(e);
    } finally {
      _loadingProfile = false;
      notifyListeners();
    }
  }

  Future<AuthResult> signIn(String email, String password) async {
    try {
      final res = await MipoApiService.authPost({
        'action': 'login',
        'email': email.trim(),
        'password': password,
      });
      if (res['status'] == 'success' && res['user'] != null) {
        profile = Map<String, dynamic>.from(res['user'] as Map);
        _userId = (profile!['id'] as num).toInt();
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(_kUserId, _userId!);
        _settings.applyRemote(profile!);
        await MipoStore.instance.loadFromBackend(_userId!);
        notifyListeners();
        return const AuthResult.ok();
      }
      return AuthResult.error((res['error_key'] as String?) ?? 'err_invalid_credentials');
    } catch (e) {
      return AuthResult.error(_mapGeneric(e));
    }
  }

  Future<AuthResult> signUp({
    required String email,
    required String password,
    required String name,
    required int age,
    required String education,
    required String petName,
    Uint8List? photoBytes,
    String? photoName,
  }) async {
    try {
      final res = await MipoApiService.authPost({
        'action': 'register',
        'email': email.trim(),
        'password': password,
        'name': name.trim(),
        'age': age,
        'education_level': education.trim(),
        'pet_name': petName.trim(),
        'language': _settings.language,
      });
      if (res['status'] == 'success' && res['user'] != null) {
        profile = Map<String, dynamic>.from(res['user'] as Map);
        _userId = (profile!['id'] as num).toInt();
        if (photoBytes != null) {
          try {
            final up = await MipoApiService.uploadProfilePhoto(
              userId: _userId!,
              bytes: photoBytes,
              fileName: photoName ?? 'avatar.jpg',
            );
            if (up['status'] == 'success' && up['user'] != null) {
              profile = Map<String, dynamic>.from(up['user'] as Map);
            }
          } catch (_) {}
        }
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(_kUserId, _userId!);
        _settings.applyRemote(profile!);
        await MipoStore.instance.loadFromBackend(_userId!);
        notifyListeners();
        return const AuthResult.ok();
      }
      return AuthResult.error((res['error_key'] as String?) ?? 'err_generic');
    } catch (e) {
      return AuthResult.error(_mapGeneric(e));
    }
  }

  Future<void> signOut() async {
    _userId = null;
    profile = null;
    profileErrorKey = null;
    MipoStore.instance.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kUserId);
    notifyListeners();
  }

  Future<AuthResult> sendResetEmail(String email) async {
    return const AuthResult.ok();
  }

  Future<AuthResult> changePassword(String oldPass, String newPass) async {
    if (_userId == null) return const AuthResult.error('err_generic');
    try {
      final res = await MipoApiService.authPost({
        'action': 'change_password',
        'user_id': _userId,
        'old_password': oldPass,
        'new_password': newPass,
      });
      if (res['status'] == 'success') return const AuthResult.ok();
      return AuthResult.error((res['error_key'] as String?) ?? 'err_generic');
    } catch (e) {
      return AuthResult.error(_mapGeneric(e));
    }
  }

  Future<AuthResult> updateProfile({
    String? name,
    int? age,
    String? education,
    String? petName,
  }) async {
    if (_userId == null) return const AuthResult.error('err_generic');
    try {
      final res = await MipoApiService.authPost({
        'action': 'update_profile',
        'user_id': _userId,
        if (name != null) 'name': name.trim(),
        if (age != null) 'age': age,
        if (education != null) 'education_level': education.trim(),
        if (petName != null) 'pet_name': petName.trim(),
      });
      if (res['status'] == 'success' && res['user'] != null) {
        profile = Map<String, dynamic>.from(res['user'] as Map);
        notifyListeners();
        return const AuthResult.ok();
      }
      return AuthResult.error((res['error_key'] as String?) ?? 'err_generic');
    } catch (e) {
      return AuthResult.error(_mapGeneric(e));
    }
  }


  Future<AuthResult> uploadPhoto(Uint8List bytes, String fileName) async {
    if (_userId == null) return const AuthResult.error('err_generic');
    try {
      final res = await MipoApiService.uploadProfilePhoto(
        userId: _userId!,
        bytes: bytes,
        fileName: fileName,
      );
      if (res['status'] == 'success' && res['user'] != null) {
        profile = Map<String, dynamic>.from(res['user'] as Map);
        notifyListeners();
        return const AuthResult.ok();
      }
      return AuthResult.error((res['error_key'] as String?) ?? 'err_generic');
    } catch (e) {
      return AuthResult.error(_mapGeneric(e));
    }
  }

  Future<AuthResult> deleteAccount() async {
    if (_userId == null) return const AuthResult.error('err_generic');
    try {
      final res = await MipoApiService.authPost({
        'action': 'delete_account',
        'user_id': _userId,
      });
      if (res['status'] == 'success') {
        await signOut();
        return const AuthResult.ok();
      }
      return const AuthResult.error('err_generic');
    } catch (e) {
      return AuthResult.error(_mapGeneric(e));
    }
  }

  String _mapGeneric(Object e) {
    final s = e.toString();
    if (e is TimeoutException ||
        s.contains('SocketException') ||
        s.contains('Failed host lookup') ||
        s.contains('ClientException')) {
      return 'err_network';
    }
    return 'err_generic';
  }
}
