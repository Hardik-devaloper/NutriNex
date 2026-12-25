import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

class SyncDomain {
  static const customMeasure = 'custom_measure';
  static const customExercise = 'custom_exercise';
  static const recipe = 'recipe';
  static const routine = 'routine';
  static const kitchenSettings = 'kitchen_settings';
  static const diary = 'diary';
  static const water = 'water';
  static const bodyweight = 'bodyweight';
  static const measure = 'measure';
  static const workout = 'workout';
  static const pr = 'pr';
  static const pantry = 'pantry';
  static const grocery = 'grocery';
  static const mealPlan = 'meal_plan';
  static const progress = 'progress';

  static const List<String> pushOrder = [
    customMeasure,
    customExercise,
    recipe,
    routine,
    kitchenSettings,
    diary,
    water,
    bodyweight,
    measure,
    workout,
    pr,
    pantry,
    grocery,
    mealPlan,
    progress,
  ];

  static const List<String> pullDomains = [
    customMeasure,
    customExercise,
    recipe,
    routine,
    diary,
    water,
    bodyweight,
    measure,
    workout,
    pr,
    pantry,
    grocery,
    mealPlan,
    progress,
  ];
}

class OutboxOperation {
  const OutboxOperation({
    required this.id,
    required this.userId,
    required this.domain,
    required this.action,
    required this.clientId,
    required this.payload,
    required this.updatedAt,
    required this.createdAt,
    this.retryCount = 0,
    this.nextAttemptAt,
    this.lastError,
    this.permanentFailure = false,
  });

  final String id;
  final int userId;
  final String domain;
  final String action; // 'upsert' | 'delete'
  final String clientId;
  final Map<String, dynamic> payload;
  final DateTime updatedAt;
  final DateTime createdAt;
  final int retryCount;
  final DateTime? nextAttemptAt;
  final String? lastError;
  final bool permanentFailure;

  bool isDue(DateTime nowUtc) {
    if (permanentFailure) return false;
    if (nextAttemptAt == null) return true;
    return !nowUtc.isBefore(nextAttemptAt!);
  }

  OutboxOperation copyWith({
    String? action,
    Map<String, dynamic>? payload,
    DateTime? updatedAt,
    int? retryCount,
    DateTime? nextAttemptAt,
    bool clearNextAttempt = false,
    String? lastError,
    bool clearLastError = false,
    bool? permanentFailure,
  }) =>
      OutboxOperation(
        id: id,
        userId: userId,
        domain: domain,
        action: action ?? this.action,
        clientId: clientId,
        payload: payload ?? this.payload,
        updatedAt: updatedAt ?? this.updatedAt,
        createdAt: createdAt,
        retryCount: retryCount ?? this.retryCount,
        nextAttemptAt: clearNextAttempt ? null : (nextAttemptAt ?? this.nextAttemptAt),
        lastError: clearLastError ? null : (lastError ?? this.lastError),
        permanentFailure: permanentFailure ?? this.permanentFailure,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        'domain': domain,
        'action': action,
        'client_id': clientId,
        'payload': payload,
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'created_at': createdAt.toUtc().toIso8601String(),
        'retry_count': retryCount,
        if (nextAttemptAt != null) 'next_attempt_at': nextAttemptAt!.toUtc().toIso8601String(),
        if (lastError != null) 'last_error': lastError,
        if (permanentFailure) 'permanent_failure': true,
      };

  static OutboxOperation? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    try {
      final map = raw.cast<String, dynamic>();
      final id = map['id'] as String?;
      final userId = (map['user_id'] as num?)?.toInt();
      final domain = map['domain'] as String?;
      final action = map['action'] as String?;
      final clientId = map['client_id'] as String?;
      final payloadRaw = map['payload'];
      final updatedAt = DateTime.tryParse((map['updated_at'] as String?) ?? '');
      final createdAt = DateTime.tryParse((map['created_at'] as String?) ?? '');
      if (id == null ||
          id.isEmpty ||
          userId == null ||
          userId <= 0 ||
          domain == null ||
          domain.isEmpty ||
          action == null ||
          clientId == null ||
          clientId.isEmpty ||
          payloadRaw is! Map ||
          updatedAt == null ||
          createdAt == null) {
        return null;
      }
      return OutboxOperation(
        id: id,
        userId: userId,
        domain: domain,
        action: action,
        clientId: clientId,
        payload: payloadRaw.cast<String, dynamic>(),
        updatedAt: updatedAt.toUtc(),
        createdAt: createdAt.toUtc(),
        retryCount: (map['retry_count'] as num?)?.toInt() ?? 0,
        nextAttemptAt: DateTime.tryParse((map['next_attempt_at'] as String?) ?? '')?.toUtc(),
        lastError: map['last_error'] as String?,
        permanentFailure: map['permanent_failure'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

class SyncOutbox {
  SyncOutbox({math.Random? random}) : _random = random ?? math.Random();

  final math.Random _random;
  Future<void> _diskLock = Future<void>.value();
  int _seq = 0;

  static const _sensitiveKeys = {
    'password',
    'password_hash',
    'current_password',
    'new_password',
    'access_token',
    'refresh_token',
    'token',
    'authorization',
    'api_key',
    'secret',
  };

  static String _keyForUser(int userId) => 'nutriscan_outbox_v1_u_$userId';
  static String _backupKeyForUser(int userId) => 'nutriscan_outbox_v1_u_${userId}_bak';

  static Map<String, dynamic> sanitizePayload(Map<String, dynamic> input) {
    Object? cleanValue(Object? v) {
      if (v is Map) {
        final out = <String, dynamic>{};
        for (final entry in v.entries) {
          final k = entry.key.toString();
          if (_sensitiveKeys.contains(k.toLowerCase())) continue;
          out[k] = cleanValue(entry.value);
        }
        return out;
      }
      if (v is List) {
        return [for (final item in v) cleanValue(item)];
      }
      return v;
    }

    return cleanValue(input) as Map<String, dynamic>;
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _diskLock = _diskLock.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<List<OutboxOperation>> _readList(int userId) async {
    if (userId <= 0) return [];
    final prefs = await SharedPreferences.getInstance();
    final primaryKey = _keyForUser(userId);
    final raw = prefs.getString(primaryKey);

    List<OutboxOperation>? tryParseList(String? jsonStr) {
      if (jsonStr == null || jsonStr.isEmpty) return null;
      try {
        final decoded = jsonDecode(jsonStr);
        if (decoded is! List) return null;
        final ops = <OutboxOperation>[];
        for (final item in decoded) {
          final op = OutboxOperation.tryFromJson(item);
          if (op != null && op.userId == userId) {
            ops.add(op);
          }
        }
        return ops;
      } catch (_) {
        return null;
      }
    }

    final parsed = tryParseList(raw);
    if (parsed != null) return parsed;
    if (raw != null && raw.trim().isNotEmpty) {
      final fallback = tryParseList(prefs.getString(_backupKeyForUser(userId)));
      if (fallback != null) return fallback;
    }
    return [];
  }

  Future<void> _writeList(int userId, List<OutboxOperation> ops) async {
    if (userId <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    final primaryKey = _keyForUser(userId);
    final encoded = jsonEncode([for (final op in ops) op.toJson()]);
    final existing = prefs.getString(primaryKey);
    if (existing != null && existing.isNotEmpty) {
      await prefs.setString(_backupKeyForUser(userId), existing);
    }
    await prefs.setString(primaryKey, encoded);
  }

  Future<List<OutboxOperation>> loadForUser(int userId) => _serialized(() => _readList(userId));

  Future<OutboxOperation?> enqueue({
    required int userId,
    required String domain,
    required String action,
    required String clientId,
    required Map<String, dynamic> payload,
    DateTime? updatedAt,
  }) {
    if (userId <= 0 || clientId.trim().isEmpty) return Future.value(null);
    return _serialized(() async {
      final ops = await _readList(userId);
      final now = DateTime.now().toUtc();
      final ts = (updatedAt ?? now).toUtc();
      final cleanPayload = sanitizePayload(payload);
      final cleanCid = clientId.trim();

      final idx = ops.indexWhere((o) => o.domain == domain && o.clientId == cleanCid);
      late final OutboxOperation resultOp;
      if (idx >= 0) {
        final existing = ops[idx];
        resultOp = existing.copyWith(
          action: action,
          payload: cleanPayload,
          updatedAt: ts.isAfter(existing.updatedAt) ? ts : existing.updatedAt,
          retryCount: 0,
          clearNextAttempt: true,
          clearLastError: true,
          permanentFailure: false,
        );
        ops[idx] = resultOp;
      } else {
        resultOp = OutboxOperation(
          id: 'op_${now.microsecondsSinceEpoch}_${_seq++}',
          userId: userId,
          domain: domain,
          action: action,
          clientId: cleanCid,
          payload: cleanPayload,
          updatedAt: ts,
          createdAt: now,
        );
        ops.add(resultOp);
      }

      await _writeList(userId, ops);
      return resultOp;
    });
  }

  Future<void> removeByClientIds(
    int userId,
    String domain,
    Iterable<String> clientIds,
  ) {
    final targets = clientIds.map((e) => e.trim()).toSet();
    if (userId <= 0 || targets.isEmpty) return Future.value();
    return _serialized(() async {
      final ops = await _readList(userId);
      final next = ops
          .where((o) => !(o.domain == domain && targets.contains(o.clientId)))
          .toList();
      if (next.length != ops.length) {
        await _writeList(userId, next);
      }
    });
  }

  Future<void> removeOperationById(int userId, String opId) {
    if (userId <= 0) return Future.value();
    return _serialized(() async {
      final ops = await _readList(userId);
      final next = ops.where((o) => o.id != opId).toList();
      if (next.length != ops.length) {
        await _writeList(userId, next);
      }
    });
  }

  Duration computeBackoff(int retryCount, {int? retryAfterSeconds}) {
    if (retryAfterSeconds != null && retryAfterSeconds > 0) {
      final jitterMs = _random.nextInt(1500);
      return Duration(seconds: retryAfterSeconds.clamp(1, 900)) + Duration(milliseconds: jitterMs);
    }
    final clampedAttempt = retryCount.clamp(0, 8);
    final baseSeconds = math.min(900, 2 * (1 << clampedAttempt));
    final jitterMs = _random.nextInt(math.max(250, (baseSeconds * 250)));
    return Duration(seconds: baseSeconds) + Duration(milliseconds: jitterMs);
  }

  Future<void> markFailed({
    required int userId,
    required Iterable<String> opIds,
    required String error,
    bool permanent = false,
    int? retryAfterSeconds,
  }) {
    final targets = opIds.toSet();
    if (userId <= 0 || targets.isEmpty) return Future.value();
    return _serialized(() async {
      final ops = await _readList(userId);
      final now = DateTime.now().toUtc();
      var changed = false;
      for (var i = 0; i < ops.length; i++) {
        final op = ops[i];
        if (!targets.contains(op.id)) continue;
        changed = true;
        final nextRetry = op.retryCount + 1;
        final delay = computeBackoff(nextRetry, retryAfterSeconds: retryAfterSeconds);
        ops[i] = op.copyWith(
          retryCount: nextRetry,
          nextAttemptAt: permanent ? null : now.add(delay),
          clearNextAttempt: permanent,
          lastError: error,
          permanentFailure: permanent,
        );
      }
      if (changed) {
        await _writeList(userId, ops);
      }
    });
  }

  Future<void> resetRetriesForUser(int userId, {bool includePermanent = false}) {
    if (userId <= 0) return Future.value();
    return _serialized(() async {
      final ops = await _readList(userId);
      var changed = false;
      for (var i = 0; i < ops.length; i++) {
        final op = ops[i];
        if (op.nextAttemptAt != null || (includePermanent && op.permanentFailure)) {
          changed = true;
          ops[i] = op.copyWith(
            clearNextAttempt: true,
            clearLastError: includePermanent ? true : false,
            permanentFailure: includePermanent ? false : op.permanentFailure,
          );
        }
      }
      if (changed) {
        await _writeList(userId, ops);
      }
    });
  }

  Future<void> clearUser(int userId) {
    if (userId <= 0) return Future.value();
    return _serialized(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyForUser(userId));
      await prefs.remove(_backupKeyForUser(userId));
    });
  }
}
