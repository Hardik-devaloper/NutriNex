import 'dart:async';
import 'dart:convert';

import 'package:gymmane/models/nutriscan_cloud_models.dart';
import 'package:gymmane/models/nutriscan_models.dart';
import 'package:gymmane/services/nutriscan_api.dart';
import 'package:gymmane/services/sync_outbox.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SyncCycleResult {
  const SyncCycleResult({
    this.pushedCount = 0,
    this.pulledCount = 0,
    this.conflictCount = 0,
    this.failedCount = 0,
    this.permanentFailureCount = 0,
    this.authExpired = false,
    this.networkOffline = false,
    this.abortedByUserSwitch = false,
    this.errorMessage,
  });

  final int pushedCount;
  final int pulledCount;
  final int conflictCount;
  final int failedCount;
  final int permanentFailureCount;
  final bool authExpired;
  final bool networkOffline;
  final bool abortedByUserSwitch;
  final String? errorMessage;

  bool get ok => !authExpired && !networkOffline && !abortedByUserSwitch && failedCount == 0;
}

class UserSyncMetadata {
  const UserSyncMetadata({
    this.cursors = const {},
    this.lastSyncedAt,
    this.lastError,
  });

  final Map<String, DateTime> cursors;
  final DateTime? lastSyncedAt;
  final String? lastError;

  UserSyncMetadata copyWith({
    Map<String, DateTime>? cursors,
    DateTime? lastSyncedAt,
    String? lastError,
    bool clearError = false,
  }) =>
      UserSyncMetadata(
        cursors: cursors ?? this.cursors,
        lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
        lastError: clearError ? null : (lastError ?? this.lastError),
      );

  Map<String, dynamic> toJson() => {
        'cursors': cursors.map((k, v) => MapEntry(k, v.toUtc().toIso8601String())),
        if (lastSyncedAt != null) 'last_synced_at': lastSyncedAt!.toUtc().toIso8601String(),
        if (lastError != null) 'last_error': lastError,
      };

  static UserSyncMetadata fromJson(Map<String, dynamic> j) {
    final cursorsOut = <String, DateTime>{};
    final rawCursors = j['cursors'];
    if (rawCursors is Map) {
      for (final e in rawCursors.entries) {
        final dt = DateTime.tryParse(e.value?.toString() ?? '');
        if (dt != null) cursorsOut[e.key.toString()] = dt.toUtc();
      }
    }
    return UserSyncMetadata(
      cursors: cursorsOut,
      lastSyncedAt: DateTime.tryParse((j['last_synced_at'] as String?) ?? '')?.toUtc(),
      lastError: j['last_error'] as String?,
    );
  }
}

class SyncStateTarget {
  const SyncStateTarget({
    required this.isUserActive,
    required this.applyDiaryChanges,
    required this.applyWaterChanges,
    required this.applyBodyweightChanges,
    required this.applyMeasurementChanges,
    required this.applyCustomMeasureChanges,
    required this.applyWorkoutChanges,
    required this.applyRoutineChanges,
    required this.applyCustomExerciseChanges,
    required this.applyPersonalRecordChanges,
    required this.applyPantryChanges,
    required this.applyGroceryChanges,
    required this.applyRecipeChanges,
    required this.applyMealPlanChanges,
    required this.applyProgressChanges,
    required this.applyKitchenSettings,
  });

  final bool Function(int userId) isUserActive;
  final void Function(List<CloudMealEntry> items, Set<String> skipClientIds) applyDiaryChanges;
  final void Function(List<CloudWaterLog> items, Set<String> skipClientIds) applyWaterChanges;
  final void Function(List<CloudBodyweightLog> items, Set<String> skipClientIds) applyBodyweightChanges;
  final void Function(List<CloudBodyMeasurement> items, Set<String> skipClientIds) applyMeasurementChanges;
  final void Function(List<CloudCustomMeasurementDef> items, Set<String> skipClientIds)
      applyCustomMeasureChanges;
  final void Function(List<CloudWorkoutSession> items, Set<String> skipClientIds) applyWorkoutChanges;
  final void Function(List<CloudWorkoutRoutine> items, Set<String> skipClientIds) applyRoutineChanges;
  final void Function(List<CloudCustomExercise> items, Set<String> skipClientIds)
      applyCustomExerciseChanges;
  final void Function(List<CloudPersonalRecord> items, Set<String> skipClientIds)
      applyPersonalRecordChanges;
  final void Function(List<PantryItem> items, Set<String> skipClientIds) applyPantryChanges;
  final void Function(List<GroceryItem> items, Set<String> skipClientIds) applyGroceryChanges;
  final void Function(List<GeneratedRecipe> items, Set<String> skipClientIds) applyRecipeChanges;
  final void Function(List<CloudMealPlan> items, Set<String> skipClientIds) applyMealPlanChanges;
  final void Function(List<CloudProgressRecord> items, Set<String> skipClientIds)
      applyProgressChanges;
  final void Function(CloudKitchenSettings settings) applyKitchenSettings;
}

class SyncService {
  SyncService({
    required this.api,
    required this.outbox,
    required this.target,
    this.batchSize = 50,
    this.pullPageSize = 100,
  });

  final NutriScanApi api;
  final SyncOutbox outbox;
  final SyncStateTarget target;
  final int batchSize;
  final int pullPageSize;

  Future<SyncCycleResult>? _inFlight;

  static String _metaKey(int userId) => 'nutriscan_sync_meta_v1_u_$userId';

  Future<UserSyncMetadata> loadMetadata(int userId) async {
    if (userId <= 0) return const UserSyncMetadata();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_metaKey(userId));
    if (raw == null || raw.isEmpty) return const UserSyncMetadata();
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic>
          ? UserSyncMetadata.fromJson(decoded)
          : const UserSyncMetadata();
    } catch (_) {
      return const UserSyncMetadata();
    }
  }

  Future<void> saveMetadata(int userId, UserSyncMetadata meta) async {
    if (userId <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_metaKey(userId), jsonEncode(meta.toJson()));
  }

  Future<void> clearMetadata(int userId) async {
    if (userId <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_metaKey(userId));
  }

  Future<SyncCycleResult> synchronize(int userId, {bool pullUpdates = true}) {
    final existing = _inFlight;
    if (existing != null) return existing;
    final future = _runSync(userId, pullUpdates: pullUpdates).whenComplete(() => _inFlight = null);
    _inFlight = future;
    return future;
  }

  Future<SyncCycleResult> _runSync(int userId, {required bool pullUpdates}) async {
    if (userId <= 0 || !target.isUserActive(userId)) {
      return const SyncCycleResult(abortedByUserSwitch: true);
    }

    var meta = await loadMetadata(userId);
    final allOps = await outbox.loadForUser(userId);
    final nowUtc = DateTime.now().toUtc();

    var pushedCount = 0;
    var pulledCount = 0;
    var conflictCount = 0;
    var failedCount = 0;
    var permanentFailureCount = allOps.where((o) => o.permanentFailure).length;
    var authExpired = false;
    var networkOffline = false;
    String? errorMessage;

    final dueOps = allOps.where((o) => o.isDue(nowUtc)).toList();

    for (final domain in SyncDomain.pushOrder) {
      if (!target.isUserActive(userId)) {
        return SyncCycleResult(
          pushedCount: pushedCount,
          pulledCount: pulledCount,
          conflictCount: conflictCount,
          abortedByUserSwitch: true,
        );
      }
      final domainOps = dueOps.where((o) => o.domain == domain).toList();
      if (domainOps.isEmpty) continue;

      if (domain == SyncDomain.kitchenSettings) {
        final op = domainOps.last;
        try {
          final settings = await api.updateKitchenSettings(
            groceryBudgetInr: (op.payload['grocery_budget_inr'] as num?)?.toDouble(),
            currency: (op.payload['currency'] as String?) ?? 'INR',
          );
          if (!target.isUserActive(userId)) {
            return const SyncCycleResult(abortedByUserSwitch: true);
          }
          target.applyKitchenSettings(settings);
          await outbox.removeByClientIds(userId, domain, domainOps.map((e) => e.clientId));
          pushedCount += 1;
        } on NutriApiException catch (e) {
          errorMessage = e.message;
          if (e.statusCode == 401) {
            authExpired = true;
            break;
          }
          final perm = e.isValidationError;
          await outbox.markFailed(
            userId: userId,
            opIds: domainOps.map((o) => o.id),
            error: e.message,
            permanent: perm,
            retryAfterSeconds: e.retryAfterSeconds,
          );
          failedCount += domainOps.length;
          if (perm) permanentFailureCount += domainOps.length;
          if (e.isNetworkError) {
            networkOffline = true;
            break;
          }
        }
        continue;
      }

      for (var i = 0; i < domainOps.length; i += batchSize) {
        if (!target.isUserActive(userId)) {
          return const SyncCycleResult(abortedByUserSwitch: true);
        }
        final chunk = domainOps.sublist(i, i + batchSize > domainOps.length ? domainOps.length : i + batchSize);
        final res = await _pushChunkWithIsolation(userId, domain, chunk);
        pushedCount += res.pushed;
        conflictCount += res.conflicts;
        failedCount += res.failed;
        permanentFailureCount += res.permanent;
        if (res.error != null) errorMessage = res.error;
        if (res.authExpired) {
          authExpired = true;
          break;
        }
        if (res.networkOffline) {
          networkOffline = true;
          break;
        }
      }

      if (authExpired || networkOffline) break;
    }

    if (pullUpdates && !authExpired && !networkOffline && target.isUserActive(userId)) {
      final remainingOps = await outbox.loadForUser(userId);
      final pendingByDomain = <String, Set<String>>{};
      for (final op in remainingOps) {
        pendingByDomain.putIfAbsent(op.domain, () => <String>{}).add(op.clientId);
      }

      final cursors = Map<String, DateTime>.from(meta.cursors);
      for (final domain in SyncDomain.pullDomains) {
        if (!target.isUserActive(userId)) {
          return SyncCycleResult(
            pushedCount: pushedCount,
            pulledCount: pulledCount,
            conflictCount: conflictCount,
            abortedByUserSwitch: true,
          );
        }
        final skipIds = pendingByDomain[domain] ?? const <String>{};
        try {
          final pullRes = await _pullDomainPaginated(
            userId: userId,
            domain: domain,
            since: cursors[domain],
            skipClientIds: skipIds,
          );
          if (!target.isUserActive(userId)) {
            return const SyncCycleResult(abortedByUserSwitch: true);
          }
          pulledCount += pullRes.count;
          cursors[domain] = pullRes.nextSince;
          meta = meta.copyWith(cursors: cursors);
          await saveMetadata(userId, meta);
        } on NutriApiException catch (e) {
          errorMessage = e.message;
          failedCount++;
          if (e.statusCode == 401) {
            authExpired = true;
            break;
          }
          if (e.isNetworkError) {
            networkOffline = true;
            break;
          }
        }
      }

      if (!authExpired && !networkOffline && target.isUserActive(userId)) {
        try {
          final ks = await api.fetchKitchenSettings();
          if (target.isUserActive(userId)) {
            target.applyKitchenSettings(ks);
          }
        } on NutriApiException catch (e) {
          if (e.statusCode == 401) authExpired = true;
          if (e.isNetworkError) networkOffline = true;
          errorMessage ??= e.message;
        }
      }
    }

    if (target.isUserActive(userId)) {
      final hasAllClear = !authExpired && !networkOffline && failedCount == 0;
      meta = meta.copyWith(
        lastSyncedAt: hasAllClear ? DateTime.now().toUtc() : meta.lastSyncedAt,
        lastError: hasAllClear ? null : errorMessage,
        clearError: hasAllClear,
      );
      await saveMetadata(userId, meta);
    }

    return SyncCycleResult(
      pushedCount: pushedCount,
      pulledCount: pulledCount,
      conflictCount: conflictCount,
      failedCount: failedCount,
      permanentFailureCount: permanentFailureCount,
      authExpired: authExpired,
      networkOffline: networkOffline,
      errorMessage: errorMessage,
    );
  }

  Future<({int pushed, int conflicts, int failed, int permanent, bool authExpired, bool networkOffline, String? error})>
      _pushChunkWithIsolation(
    int userId,
    String domain,
    List<OutboxOperation> chunk,
  ) async {
    try {
      final outcome = await _executeDomainPush(domain, chunk);
      if (!target.isUserActive(userId)) {
        return (pushed: 0, conflicts: 0, failed: 0, permanent: 0, authExpired: false, networkOffline: false, error: null);
      }
      final ackedIds = <String>{...outcome.appliedIds, ...outcome.conflictIds};
      await outbox.removeByClientIds(userId, domain, ackedIds);
      return (
        pushed: outcome.appliedIds.length,
        conflicts: outcome.conflictIds.length,
        failed: 0,
        permanent: 0,
        authExpired: false,
        networkOffline: false,
        error: null,
      );
    } on NutriApiException catch (e) {
      if (e.statusCode == 401) {
        return (
          pushed: 0,
          conflicts: 0,
          failed: chunk.length,
          permanent: 0,
          authExpired: true,
          networkOffline: false,
          error: e.message,
        );
      }
      if (e.isValidationError && chunk.length > 1) {
        // Isolate poisoned operation inside the batch so valid siblings still sync.
        var pushed = 0, conflicts = 0, failed = 0, permanent = 0;
        String? lastErr = e.message;
        for (final op in chunk) {
          final single = await _pushChunkWithIsolation(userId, domain, [op]);
          pushed += single.pushed;
          conflicts += single.conflicts;
          failed += single.failed;
          permanent += single.permanent;
          if (single.error != null) lastErr = single.error;
          if (single.authExpired || single.networkOffline) {
            return (
              pushed: pushed,
              conflicts: conflicts,
              failed: failed,
              permanent: permanent,
              authExpired: single.authExpired,
              networkOffline: single.networkOffline,
              error: lastErr,
            );
          }
        }
        return (
          pushed: pushed,
          conflicts: conflicts,
          failed: failed,
          permanent: permanent,
          authExpired: false,
          networkOffline: false,
          error: lastErr,
        );
      }

      final perm = e.isValidationError;
      await outbox.markFailed(
        userId: userId,
        opIds: chunk.map((o) => o.id),
        error: e.message,
        permanent: perm,
        retryAfterSeconds: e.retryAfterSeconds,
      );
      return (
        pushed: 0,
        conflicts: 0,
        failed: chunk.length,
        permanent: perm ? chunk.length : 0,
        authExpired: false,
        networkOffline: e.isNetworkError,
        error: e.message,
      );
    }
  }

  Future<({List<String> appliedIds, List<String> conflictIds})> _executeDomainPush(
    String domain,
    List<OutboxOperation> ops,
  ) async {
    final items = [for (final op in ops) op.payload];
    final appliedIds = <String>[];
    final conflictIds = <String>[];

    switch (domain) {
      case SyncDomain.diary:
        final res = await api.syncDiaryEntries(items);
        appliedIds.addAll(res.applied.map((e) => e.clientId).whereType<String>());
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyDiaryChanges([for (final c in res.conflicts) c.serverRecord], const {});
        }
      case SyncDomain.water:
        final res = await api.syncWaterLogs(items);
        appliedIds.addAll(res.applied.map((e) => e.clientId));
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyWaterChanges([for (final c in res.conflicts) c.serverRecord], const {});
        }
      case SyncDomain.bodyweight:
        final res = await api.syncBodyweightLogs(items);
        appliedIds.addAll(res.applied.map((e) => e.clientId));
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyBodyweightChanges([for (final c in res.conflicts) c.serverRecord], const {});
        }
      case SyncDomain.measure:
        final res = await api.syncBodyMeasurements(items);
        appliedIds.addAll(res.applied.map((e) => e.clientId));
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyMeasurementChanges([for (final c in res.conflicts) c.serverRecord], const {});
        }
      case SyncDomain.customMeasure:
        final res = await api.syncCustomMeasureDefs(items);
        appliedIds.addAll(res.applied.map((e) => e.clientId));
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyCustomMeasureChanges(
            [for (final c in res.conflicts) c.serverRecord],
            const {},
          );
        }
      case SyncDomain.workout:
        final res = await api.syncWorkoutSessions(items);
        appliedIds.addAll(res.applied.map((e) => e.clientId));
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyWorkoutChanges([for (final c in res.conflicts) c.serverRecord], const {});
        }
      case SyncDomain.routine:
        final res = await api.syncWorkoutRoutines(items);
        appliedIds.addAll(res.applied.map((e) => e.clientId));
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyRoutineChanges([for (final c in res.conflicts) c.serverRecord], const {});
        }
      case SyncDomain.customExercise:
        final res = await api.syncCustomExercises(items);
        appliedIds.addAll(res.applied.map((e) => e.clientId));
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyCustomExerciseChanges(
            [for (final c in res.conflicts) c.serverRecord],
            const {},
          );
        }
      case SyncDomain.pr:
        final res = await api.syncPersonalRecords(items);
        appliedIds.addAll(res.applied.map((e) => e.clientId));
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyPersonalRecordChanges(
            [for (final c in res.conflicts) c.serverRecord],
            const {},
          );
        }
      case SyncDomain.pantry:
        final res = await api.syncPantryItems(items);
        appliedIds.addAll(res.applied.map((e) => e.id));
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyPantryChanges([for (final c in res.conflicts) c.serverRecord], const {});
        }
      case SyncDomain.grocery:
        final res = await api.syncGroceryItems(items);
        appliedIds.addAll(res.applied.map((e) => e.id));
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyGroceryChanges([for (final c in res.conflicts) c.serverRecord], const {});
        }
      case SyncDomain.recipe:
        final res = await api.syncSavedRecipes(items);
        appliedIds.addAll(res.applied.map((e) => e.clientId).whereType<String>());
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyRecipeChanges([for (final c in res.conflicts) c.serverRecord], const {});
        }
      case SyncDomain.mealPlan:
        final res = await api.syncMealPlans(items);
        appliedIds.addAll(res.applied.map((e) => e.clientId));
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyMealPlanChanges([for (final c in res.conflicts) c.serverRecord], const {});
        }
      case SyncDomain.progress:
        final res = await api.syncProgressRecords(items);
        appliedIds.addAll(res.applied.map((e) => e.clientId));
        if (res.conflicts.isNotEmpty) {
          conflictIds.addAll(res.conflicts.map((c) => c.clientId));
          target.applyProgressChanges([for (final c in res.conflicts) c.serverRecord], const {});
        }
    }

    // Also include explicit applied IDs matching incoming op clientIds if server omitted a tombstone echo.
    if (appliedIds.length + conflictIds.length == items.length) {
      return (appliedIds: appliedIds, conflictIds: conflictIds);
    }
    final returnedSet = {...appliedIds, ...conflictIds};
    for (final op in ops) {
      if (!returnedSet.contains(op.clientId) && !conflictIds.contains(op.clientId)) {
        appliedIds.add(op.clientId);
      }
    }
    return (appliedIds: appliedIds, conflictIds: conflictIds);
  }

  Future<({int count, DateTime nextSince})> _pullDomainPaginated({
    required int userId,
    required String domain,
    required DateTime? since,
    required Set<String> skipClientIds,
  }) async {
    Future<({int fetched, bool hasMore, DateTime nextSince})> pullOnce(int offset) async {
      switch (domain) {
        case SyncDomain.diary:
          final page = await api.pullDiaryChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) target.applyDiaryChanges(page.items, skipClientIds);
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.water:
          final page = await api.pullWaterChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) target.applyWaterChanges(page.items, skipClientIds);
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.bodyweight:
          final page =
              await api.pullBodyweightChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) {
            target.applyBodyweightChanges(page.items, skipClientIds);
          }
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.measure:
          final page =
              await api.pullBodyMeasurementChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) {
            target.applyMeasurementChanges(page.items, skipClientIds);
          }
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.customMeasure:
          final page =
              await api.pullCustomMeasureChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) {
            target.applyCustomMeasureChanges(page.items, skipClientIds);
          }
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.workout:
          final page =
              await api.pullWorkoutSessionChanges(since: since, limit: 50, offset: offset);
          if (target.isUserActive(userId)) target.applyWorkoutChanges(page.items, skipClientIds);
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.routine:
          final page =
              await api.pullWorkoutRoutineChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) target.applyRoutineChanges(page.items, skipClientIds);
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.customExercise:
          final page =
              await api.pullCustomExerciseChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) {
            target.applyCustomExerciseChanges(page.items, skipClientIds);
          }
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.pr:
          final page =
              await api.pullPersonalRecordChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) {
            target.applyPersonalRecordChanges(page.items, skipClientIds);
          }
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.pantry:
          final page = await api.pullPantryChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) target.applyPantryChanges(page.items, skipClientIds);
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.grocery:
          final page =
              await api.pullGroceryChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) target.applyGroceryChanges(page.items, skipClientIds);
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.recipe:
          final page =
              await api.pullSavedRecipeChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) target.applyRecipeChanges(page.items, skipClientIds);
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.mealPlan:
          final page =
              await api.pullMealPlanChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) target.applyMealPlanChanges(page.items, skipClientIds);
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        case SyncDomain.progress:
          final page =
              await api.pullProgressRecordChanges(since: since, limit: pullPageSize, offset: offset);
          if (target.isUserActive(userId)) target.applyProgressChanges(page.items, skipClientIds);
          return (fetched: page.items.length, hasMore: page.hasMore, nextSince: page.nextSince);
        default:
          return (fetched: 0, hasMore: false, nextSince: DateTime.now().toUtc());
      }
    }

    var offset = 0;
    var totalFetched = 0;
    var cursor = since ?? DateTime.now().toUtc();
    while (true) {
      if (!target.isUserActive(userId)) {
        return (count: totalFetched, nextSince: since ?? DateTime.now().toUtc());
      }
      final step = await pullOnce(offset);
      totalFetched += step.fetched;
      cursor = step.nextSince;
      if (!step.hasMore || step.fetched == 0) break;
      offset += step.fetched;
    }
    return (count: totalFetched, nextSince: cursor);
  }
}
