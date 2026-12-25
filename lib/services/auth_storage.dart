import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Isolated credential and API session storage for NutriScan AI.
///
/// Intentionally separate from GymMane's `Store` (`gymmane_v1` / ZIP backups) so
/// authentication tokens and private user credentials are never exported in
/// workout backups.
class AuthStorage {
  AuthStorage._();

  static final AuthStorage instance = AuthStorage._();

  static const MethodChannel _channel = MethodChannel('nutriscan/auth_storage');

  static const String _kTokenKey = 'access_token';
  static const String _kRefreshTokenKey = 'refresh_token';
  static const String _kSessionIdKey = 'session_id';
  static const String _kUserIdKey = 'user_id';
  static const String _kEmailKey = 'user_email';
  static const String _kNameKey = 'user_name';
  static const String _kServerUrlKey = 'server_url';

  final Map<String, String?> _mem = <String, String?>{};

  static const String _envServerUrl = String.fromEnvironment('NUTRISCAN_API_URL');
  static const String physicalAndroidDefaultUrl = 'http://10.70.9.111:8000';
  static const String emulatorAndroidUrl = 'http://10.0.2.2:8000';
  static const String desktopDefaultUrl = 'http://127.0.0.1:8000';

  @visibleForTesting
  static bool? isAndroidOverride;

  @visibleForTesting
  static bool? isEmulatorOverride;

  @visibleForTesting
  static bool? isReleaseOverride;

  static bool? _cachedIsEmulator;

  @visibleForTesting
  static void resetForTesting() {
    isAndroidOverride = null;
    isEmulatorOverride = null;
    isReleaseOverride = null;
    _cachedIsEmulator = null;
    instance._mem.clear();
  }

  static bool get _isRelease => isReleaseOverride ?? kReleaseMode;

  static bool get _isAndroid {
    if (isAndroidOverride != null) return isAndroidOverride!;
    if (kIsWeb) return false;
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  static String _normalizeUrl(String raw, {bool? releaseMode}) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return '';
    if (!trimmed.contains('://')) {
      return '${(releaseMode ?? _isRelease) ? 'https' : 'http'}://$trimmed';
    }
    return trimmed;
  }

  static bool isPrivateOrLocalHost(String host) {
    final h = host.trim().toLowerCase();
    if (h.isEmpty ||
        h == 'localhost' ||
        h == '127.0.0.1' ||
        h == '10.0.2.2' ||
        h == '0.0.0.0' ||
        h == '::1') {
      return true;
    }
    if (h.startsWith('10.') || h.startsWith('192.168.')) return true;
    final parts = h.split('.');
    if (parts.length == 4 && parts[0] == '172') {
      final second = int.tryParse(parts[1]);
      if (second != null && second >= 16 && second <= 31) return true;
    }
    return false;
  }

  static bool isValidServerUrl(String url, {bool? releaseMode}) {
    final release = releaseMode ?? _isRelease;
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.host.trim().isEmpty) return false;
    if (release) {
      return uri.scheme.toLowerCase() == 'https' && !isPrivateOrLocalHost(uri.host);
    }
    final scheme = uri.scheme.toLowerCase();
    return scheme == 'http' || scheme == 'https';
  }

  static bool get hasCompileTimeApiUrl {
    final envUrl = _normalizeUrl(_envServerUrl);
    return envUrl.isNotEmpty && isValidServerUrl(envUrl);
  }

  /// Returns `true` when running on an Android emulator, `false` on physical
  /// Android phones and non-Android targets.
  Future<bool> isAndroidEmulator() async {
    if (!_isAndroid) return false;
    if (isEmulatorOverride != null) return isEmulatorOverride!;
    if (_cachedIsEmulator != null) return _cachedIsEmulator!;
    try {
      final result = await _channel.invokeMethod<bool>('isEmulator');
      _cachedIsEmulator = result ?? false;
      return _cachedIsEmulator!;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Synchronous default server URL for initial UI state and hints.
  ///
  /// Uses [_cachedIsEmulator] once [resolveDefaultServerUrl] / [getServerUrl]
  /// has completed; prior to that on Android it defaults to
  /// [physicalAndroidDefaultUrl], and on desktop/web to [desktopDefaultUrl].
  static String get defaultServerUrl {
    final envUrl = _normalizeUrl(_envServerUrl);
    if (envUrl.isNotEmpty && isValidServerUrl(envUrl)) return envUrl;
    if (_isRelease) return '';
    if (kIsWeb || !_isAndroid) return desktopDefaultUrl;
    final emu = isEmulatorOverride ?? _cachedIsEmulator ?? false;
    return emu ? emulatorAndroidUrl : physicalAndroidDefaultUrl;
  }

  /// Resolves the platform-appropriate default server URL asynchronously.
  Future<String> resolveDefaultServerUrl() async {
    final envUrl = _normalizeUrl(_envServerUrl);
    if (envUrl.isNotEmpty && isValidServerUrl(envUrl)) return envUrl;
    if (_isRelease) return '';
    if (kIsWeb || !_isAndroid) return desktopDefaultUrl;
    final emu = await isAndroidEmulator();
    return emu ? emulatorAndroidUrl : physicalAndroidDefaultUrl;
  }

  Future<String?> _read(String key) async {
    try {
      final v = await _channel.invokeMethod<String>('read', <String, dynamic>{'key': key});
      _mem[key] = v;
      return v;
    } on MissingPluginException {
      return _mem[key];
    } on PlatformException {
      return _mem[key];
    }
  }

  Future<void> _write(String key, String? value) async {
    _mem[key] = value;
    try {
      await _channel.invokeMethod<void>('write', <String, dynamic>{
        'key': key,
        'value': value,
      });
    } on MissingPluginException {
      // Fallback to in-memory storage during tests/non-Android targets.
    } on PlatformException {
      // Keep in-memory copy updated.
    }
  }

  Future<String?> getToken() => _read(_kTokenKey);

  Future<void> setToken(String? token) => _write(_kTokenKey, token);

  Future<String?> getRefreshToken() => _read(_kRefreshTokenKey);

  Future<void> setRefreshToken(String? token) => _write(_kRefreshTokenKey, token);

  Future<String?> getSessionId() => _read(_kSessionIdKey);

  Future<void> setSessionId(String? sessionId) => _write(_kSessionIdKey, sessionId);

  Future<int?> getUserId() async {
    final raw = await _read(_kUserIdKey);
    return raw == null ? null : int.tryParse(raw);
  }

  Future<void> setUserId(int? userId) => _write(_kUserIdKey, userId?.toString());

  Future<String?> getEmail() => _read(_kEmailKey);

  Future<void> setEmail(String? email) => _write(_kEmailKey, email);

  Future<String?> getFullName() => _read(_kNameKey);

  Future<void> setFullName(String? name) => _write(_kNameKey, name);

  static String get platformLabel {
    if (kIsWeb) return 'web';
    try {
      return Platform.operatingSystem;
    } catch (_) {
      return 'unknown';
    }
  }

  Future<String> getServerUrl() async {
    final resolvedDefault = await resolveDefaultServerUrl();
    final stored = await _read(_kServerUrlKey);
    if (stored == null || stored.trim().isEmpty) return resolvedDefault;

    final normalized = _normalizeUrl(stored);
    if (normalized.isEmpty || !isValidServerUrl(normalized)) {
      await _write(_kServerUrlKey, null);
      return resolvedDefault;
    }

    // If a physical Android phone still has the emulator loopback URL saved
    // from an earlier debug build, clear the stale value so it uses the resolved default.
    if (!_isRelease && _isAndroid && !(await isAndroidEmulator()) && normalized == emulatorAndroidUrl) {
      await _write(_kServerUrlKey, null);
      return physicalAndroidDefaultUrl;
    }

    return normalized;
  }

  Future<void> setServerUrl(String? url) async {
    final normalized = url == null ? '' : _normalizeUrl(url);
    if (normalized.isEmpty) {
      await _write(_kServerUrlKey, null);
      return;
    }
    if (!isValidServerUrl(normalized)) {
      throw ArgumentError(
        _isRelease
            ? 'Release builds require a public HTTPS backend URL (https://...).'
            : 'Invalid backend server URL.',
      );
    }
    final resolvedDefault = await resolveDefaultServerUrl();
    if (normalized == resolvedDefault) {
      await _write(_kServerUrlKey, null);
      return;
    }
    await _write(_kServerUrlKey, normalized);
  }

  Future<void> clearSession() async {
    await _write(_kTokenKey, null);
    await _write(_kRefreshTokenKey, null);
    await _write(_kSessionIdKey, null);
    await _write(_kUserIdKey, null);
    await _write(_kEmailKey, null);
    await _write(_kNameKey, null);
  }
}
