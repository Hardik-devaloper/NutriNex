import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/workout.dart';
import 'server/server_link.dart';

class Store {
  Store._();
  static final Store instance = Store._();

  static const _legacyKey = 'gymmane_v1';
  static const _guestKey = 'gymmane_v1_guest';

  static String scopeKeyForUser(int? userId) =>
      (userId != null && userId > 0) ? 'gymmane_v1_u_$userId' : _guestKey;

  static String _backupKey(String primaryKey) => '${primaryKey}_bak';

  SharedPreferences? _prefs;
  int? _scopeUserId;
  Future<void> _saveQueue = Future<void>.value();

  int? get currentScopeUserId => _scopeUserId;
  String get currentScopeKey => scopeKeyForUser(_scopeUserId);

  @visibleForTesting
  void resetPrefsForTesting() {
    _prefs = null;
    _scopeUserId = null;
    _saveQueue = Future<void>.value();
  }

  void setScope(int? userId) {
    _scopeUserId = (userId != null && userId > 0) ? userId : null;
  }

  Future<void> init() async {
    final person = ServerLink.person;
    if (_prefs == null && person != null) SharedPreferences.setPrefix('flutter.$person.');
    _prefs ??= await SharedPreferences.getInstance();
    if (kIsWeb) await ServerLink.instance.connect();
  }

  Map<String, dynamic> load() {
    final link = ServerLink.instance;
    if (link.available && link.remoteText != null) {
      return decodeState(link.remoteText);
    }
    return loadScope(_scopeUserId);
  }

  Map<String, dynamic> loadScope(int? userId) {
    final normalized = (userId != null && userId > 0) ? userId : null;
    final primaryKey = scopeKeyForUser(normalized);
    var raw = _prefs?.getString(primaryKey);

    if (raw == null || raw.isEmpty) {
      final bak = _prefs?.getString(_backupKey(primaryKey));
      if (bak != null && bak.isNotEmpty) {
        final decodedBak = decodeState(bak);
        if (decodedBak.isNotEmpty) return decodedBak;
      }
      if (normalized == null) {
        raw = _prefs?.getString(_legacyKey);
      }
    }

    final decoded = decodeState(raw);
    if (decoded.isEmpty && raw != null && raw.trim().isNotEmpty) {
      final bak = _prefs?.getString(_backupKey(primaryKey));
      final decodedBak = decodeState(bak);
      if (decodedBak.isNotEmpty) return decodedBak;
    }
    return decoded;
  }

  bool get hasGuestData => _containsMeaningfulUserData(loadScope(null));

  Map<String, dynamic> loadGuestData() => loadScope(null);

  static bool _containsMeaningfulUserData(Map<String, dynamic> data) {
    if (data.isEmpty) return false;
    bool nonEmptyList(Object? v) => v is List && v.isNotEmpty;
    if (nonEmptyList(data['sessions']) ||
        nonEmptyList(data['bodyweight']) ||
        nonEmptyList(data['measures']) ||
        nonEmptyList(data['customMeasures']) ||
        nonEmptyList(data['routines']) ||
        nonEmptyList(data['custom']) ||
        nonEmptyList(data['shots']) ||
        nonEmptyList(data['notes'])) {
      return true;
    }
    final nutrition = data['nutrition'];
    if (nutrition is Map) {
      if (nonEmptyList(nutrition['log']) ||
          nonEmptyList(nutrition['food']) ||
          nonEmptyList(nutrition['water']) ||
          nonEmptyList(nutrition['plans']) ||
          nonEmptyList(nutrition['mealPlans']) ||
          nonEmptyList(nutrition['foods'])) {
        return true;
      }
    }
    return false;
  }

  static Map<String, dynamic> decodeState(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  String? note(String key) => _prefs?.getString('gm_$key');

  void setNote(String key, String value) => _prefs?.setString('gm_$key', value);

  Future<void> save(Map<String, dynamic> data, {Map<String, String> raw = const {}}) {
    final targetKey = currentScopeKey;
    try {
      var text = encode(data);
      for (final e in raw.entries) {
        text = text.replaceFirst(jsonEncode(rawMark(e.key)), e.value);
      }
      final link = ServerLink.instance;
      if (link.available) {
        link.push(text);
        return Future.value();
      }
      final prefs = _prefs;
      if (prefs == null) return Future.value();
      // Validate serialized JSON before rotating backup & committing primary key.
      final parsedCheck = jsonDecode(text);
      if (parsedCheck is! Map<String, dynamic>) return Future.value();
      final existing = prefs.getString(targetKey);
      final writes = <Future<bool>>[];
      if (existing != null && existing.isNotEmpty) {
        writes.add(prefs.setString(_backupKey(targetKey), existing));
      }
      writes.add(prefs.setString(targetKey, text));
      final op = Future.wait(writes);
      _saveQueue = _saveQueue.then((_) => op.then<void>((_) {})).catchError((_) {});
      return op;
    } catch (e) {
      debugPrint('Store.save failed: $e');
      return Future.value();
    }
  }

  Future<void> clearScope(int? userId) async {
    final normalized = (userId != null && userId > 0) ? userId : null;
    final key = scopeKeyForUser(normalized);
    await _saveQueue;
    await _prefs?.remove(key);
    await _prefs?.remove(_backupKey(key));
    if (normalized == null) {
      await _prefs?.remove(_legacyKey);
    }
  }

  Future<void> flush() => _saveQueue;

  static String rawMark(String tag) => '\u0000$tag\u0000';

  static String encode(Object? data) {
    try {
      return jsonEncode(data);
    } on JsonUnsupportedObjectError {
      return jsonEncode(finite(data));
    }
  }

  static Object? finite(Object? v) => switch (v) {
        double d when !d.isFinite => 0.0,
        Map m => {for (final e in m.entries) '${e.key}': finite(e.value)},
        List l => [for (final x in l) finite(x)],
        _ => v,
      };

  String exportJson(Map<String, dynamic> data) =>
      const JsonEncoder.withIndent('  ').convert(finite(data));

  String exportCsv(List<LoggedSession> sessions) {
    final rows = StringBuffer(
        'date,exercise,muscle,set,reps,weight_kg,volume_kg,est_1rm_kg,distance_km,duration_s,set_type,rpe,rir,note\n');
    final ordered = [...sessions]..sort((a, b) => a.date.compareTo(b.date));
    for (final s in ordered) {
      final day = s.date.toIso8601String().split('T').first;
      for (final e in s.exercises) {
        for (var i = 0; i < e.sets.length; i++) {
          final st = e.sets[i];
          rows.writeln([
            day,
            _csv(e.name),
            e.primary,
            i + 1,
            st.reps,
            _num(st.weight),
            _num(st.volume),
            _num(st.oneRm),
            st.km == null ? '' : _num(st.km!),
            st.sec ?? '',
            st.kind.name,
            st.rpe == null ? '' : _num(st.rpe!),
            st.rir == null ? '' : _num(st.rir!),
            _csv(st.note),
          ].join(','));
        }
      }
    }
    return rows.toString();
  }

  static String _csv(String v) =>
      v.contains(RegExp('[",\n]')) ? '"${v.replaceAll('"', '""')}"' : v;

  static String _num(double v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  Map<String, dynamic>? tryParse(String raw) {
    try {
      final decoded = jsonDecode(raw.trim());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}
