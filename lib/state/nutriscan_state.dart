import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:gymmane/models/exercise.dart';
import 'package:gymmane/models/measure.dart';
import 'package:gymmane/models/nutrition.dart';
import 'package:gymmane/models/nutriscan_cloud_models.dart';
import 'package:gymmane/models/nutriscan_models.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/auth_storage.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/services/nutriscan_api.dart';
import 'package:gymmane/services/sync_outbox.dart';
import 'package:gymmane/services/sync_service.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

final NutriState nutri = NutriState.instance;

class NutriState extends ChangeNotifier {
  NutriState._() {
    api.onSessionExpired = _handleSessionExpired;
    fit.onCloudMutation = _handleFitMutation;
    syncService = SyncService(
      api: api,
      outbox: outbox,
      target: _buildSyncTarget(),
    );
  }

  static final NutriState instance = NutriState._();

  static const String _legacyLocalKey = 'nutriscan_local_v1';

  static String _localKeyForUser(int? userId) =>
      (userId != null && userId > 0) ? 'nutriscan_local_v1_u_$userId' : 'nutriscan_local_v1_guest';

  final NutriScanApi api = NutriScanApi();
  final AuthStorage authStorage = AuthStorage.instance;
  final SyncOutbox outbox = SyncOutbox();
  late final SyncService syncService;

  int? _loadedScopeUserId;

  bool initialized = false;
  bool isBusy = false;
  bool? serverReachable;
  String serverUrl = AuthStorage.defaultServerUrl;

  NutriUser? user;
  NutriProfile? profile;
  String? lastError;
  String? syncErrorMessage;

  Map<String, dynamic>? serverDiarySummary;
  CloudWaterDailySummary? serverWaterSummary;
  List<CloudWaterHistoryDay> waterHistory = [];
  CloudBodyProgressSummary? serverBodyProgress;
  List<CloudPersonalRecord> serverPersonalRecords = [];
  CloudKitchenSettings? serverKitchenSettings;
  List<CloudMealPlan> serverMealPlans = [];
  List<GeneratedRecipe> savedRecipes = [];
  List<CoachMessage> coachHistory = [];
  bool isCoachBusy = false;

  int _activeSyncRequests = 0;
  final Set<String> pendingSyncIds = {};
  int pendingOutboxCount = 0;
  int permanentFailureCount = 0;
  DateTime? lastSyncedAt;

  Timer? _syncDebounceTimer;
  Timer? _backoffRetryTimer;
  bool _hasGuestMigratableData = false;

  bool get isSyncing => _activeSyncRequests > 0;
  int get pendingSyncCount =>
      pendingOutboxCount > pendingSyncIds.length ? pendingOutboxCount : pendingSyncIds.length;
  bool get hasPermanentSyncFailures => permanentFailureCount > 0;
  bool get hasMigratableGuestData => isAuthenticated && _hasGuestMigratableData;

  List<PantryItem> pantryItems = [];
  List<GroceryItem> groceryItems = [];
  double groceryBudgetInr = 2500.0;

  // Demo-only prototype state (never claimed as real payments/rewards)
  bool demoPremiumPreview = false;
  List<FamilyMemberDemo> familyMembers = [
    const FamilyMemberDemo(
      id: 'fam_1',
      name: 'Primary Profile (You)',
      relation: 'Self',
      dietaryPreference: 'vegetarian',
      dailyCalorieTarget: 2100,
      notes: 'Synced with your active nutrition goals',
    ),
  ];

  bool get isAuthenticated => user != null;

  List<PantryItem> get expiringSoonPantry =>
      pantryItems.where((p) => p.isExpiringSoon).toList();

  List<PantryItem> get lowStockPantry =>
      pantryItems.where((p) => p.isLowStock).toList();

  double get estimatedGroceryTotalInr {
    var total = 0.0;
    for (final g in groceryItems) {
      total += g.estimatedCostInr ?? 0.0;
    }
    return total;
  }

  double get remainingGroceryBudgetInr =>
      groceryBudgetInr - estimatedGroceryTotalInr;

  /// Prototype NutriPoints computed honestly from local activity + logged nutrition.
  int get demoNutriPoints {
    final today = DateTime.now();
    final mealsLogged = fit.entriesOn(today).length;
    final waterMl = fit.sipsOn(today);
    final workouts = fit.sessions.length;
    final plans = fit.activeMealPlans.length;
    return mealsLogged * 25 +
        (waterMl >= 2000 ? 40 : (waterMl ~/ 500) * 10) +
        workouts * 30 +
        savedRecipes.length * 20 +
        plans * 15;
  }

  int get demoHabitStreakDays {
    var streak = 0;
    final now = DateTime.now();
    for (var i = 0; i < 30; i++) {
      final d = now.subtract(Duration(days: i));
      if (fit.entriesOn(d).isNotEmpty || fit.sipsOn(d) > 0) {
        streak++;
      } else if (i > 0) {
        break;
      }
    }
    return streak;
  }

  void _cancelSyncTimers() {
    _syncDebounceTimer?.cancel();
    _syncDebounceTimer = null;
    _backoffRetryTimer?.cancel();
    _backoffRetryTimer = null;
  }

  Future<void> init({bool pingRemote = true}) async {
    serverUrl = await authStorage.getServerUrl();
    final token = await authStorage.getToken();
    final refreshToken = await authStorage.getRefreshToken();
    final cachedId = await authStorage.getUserId();
    final email = await authStorage.getEmail();
    final name = await authStorage.getFullName();
    final hasSessionCreds =
        (token != null && token.isNotEmpty) || (refreshToken != null && refreshToken.isNotEmpty);
    if (hasSessionCreds && email != null && email.isNotEmpty && (cachedId ?? 0) > 0) {
      user = NutriUser(id: cachedId!, email: email, fullName: name ?? 'NutriScan User');
    } else if (!hasSessionCreds) {
      user = null;
    }

    final targetScopeId = user?.id;
    if (Store.instance.currentScopeUserId != targetScopeId) {
      fit.reloadForUserScope(targetScopeId, flushCurrentFirst: false);
    }
    await _loadLocal(forUserId: targetScopeId);
    await _refreshGuestMigratableFlag();
    await _refreshOutboxCounters();
    initialized = true;
    notifyListeners();

    if (pingRemote) {
      serverReachable = await api.checkHealth();
      if (serverReachable == true && (hasSessionCreds || isAuthenticated)) {
        await refreshAuthenticatedData();
      } else {
        notifyListeners();
      }
    }
  }

  void _resetScopedInMemoryData() {
    profile = null;
    serverDiarySummary = null;
    serverWaterSummary = null;
    waterHistory = [];
    serverBodyProgress = null;
    serverPersonalRecords = [];
    serverKitchenSettings = null;
    serverMealPlans = [];
    savedRecipes = [];
    coachHistory = [];
    pantryItems = [];
    groceryItems = [];
    groceryBudgetInr = 2500.0;
    pendingSyncIds.clear();
    pendingOutboxCount = 0;
    permanentFailureCount = 0;
    lastSyncedAt = null;
    syncErrorMessage = null;
    demoPremiumPreview = false;
  }

  Future<Map<String, dynamic>?> _readLocalMapForUser(int? targetId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final scopedKey = _localKeyForUser(targetId);
      var raw = prefs.getString(scopedKey);
      if ((raw == null || raw.isEmpty) && (targetId == null || targetId <= 0)) {
        raw = prefs.getString(_legacyLocalKey);
      }
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadLocal({int? forUserId}) async {
    final targetId = forUserId ?? user?.id;
    _loadedScopeUserId = targetId;
    _resetScopedInMemoryData();
    final map = await _readLocalMapForUser(targetId);
    if (map == null) return;
    try {
      pantryItems = (map['pantry'] as List<dynamic>?)
              ?.map((e) => PantryItem.fromJson(e as Map<String, dynamic>))
              .where((p) => p.deletedAt == null)
              .toList() ??
          [];
      groceryItems = (map['grocery'] as List<dynamic>?)
              ?.map((e) => GroceryItem.fromJson(e as Map<String, dynamic>))
              .where((g) => g.deletedAt == null)
              .toList() ??
          [];
      groceryBudgetInr = (map['grocery_budget_inr'] as num?)?.toDouble() ?? 2500.0;
      savedRecipes = (map['saved_recipes'] as List<dynamic>?)
              ?.map((e) => GeneratedRecipe.fromJson(e as Map<String, dynamic>))
              .where((r) => r.deletedAt == null)
              .toList() ??
          [];
      coachHistory = (map['coach_history'] as List<dynamic>?)
              ?.map((e) => CoachMessage.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      demoPremiumPreview = map['demo_premium'] as bool? ?? false;
      final famRaw = map['family_members'] as List<dynamic>?;
      if (famRaw != null && famRaw.isNotEmpty) {
        familyMembers = famRaw
            .map((e) => FamilyMemberDemo.fromJson(e as Map<String, dynamic>))
            .toList();
      }
    } catch (_) {
      // Ignore malformed local cache rather than crashing launch.
    }
  }

  Future<void> _saveLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'pantry': pantryItems.map((e) => e.toJson()).toList(),
        'grocery': groceryItems.map((e) => e.toJson()).toList(),
        'grocery_budget_inr': groceryBudgetInr,
        'saved_recipes': savedRecipes.map((e) => e.toJson()).toList(),
        'coach_history': coachHistory
            .skip(coachHistory.length > 30 ? coachHistory.length - 30 : 0)
            .map((e) => e.toJson())
            .toList(),
        'demo_premium': demoPremiumPreview,
        'family_members': familyMembers.map((e) => e.toJson()).toList(),
      });
      await prefs.setString(_localKeyForUser(_loadedScopeUserId ?? user?.id), payload);
    } catch (_) {}
  }

  Future<void> _clearUserLocalCache(int userId) async {
    if (userId <= 0) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_localKeyForUser(userId));
    } catch (_) {}
  }

  Future<void> _clearGuestLocalCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_localKeyForUser(null));
      await prefs.remove(_legacyLocalKey);
    } catch (_) {}
  }

  Future<void> _refreshGuestMigratableFlag() async {
    if (!isAuthenticated) {
      _hasGuestMigratableData = false;
      return;
    }
    if (Store.instance.hasGuestData) {
      final guestFit = Store.instance.loadGuestData();
      if (_guestFitMapHasData(guestFit)) {
        _hasGuestMigratableData = true;
        return;
      }
    }
    final guestNutri = await _readLocalMapForUser(null);
    if (guestNutri != null) {
      final hasPantry = (guestNutri['pantry'] as List?)?.isNotEmpty == true;
      final hasGrocery = (guestNutri['grocery'] as List?)?.isNotEmpty == true;
      final hasRecipes = (guestNutri['saved_recipes'] as List?)?.isNotEmpty == true;
      if (hasPantry || hasGrocery || hasRecipes) {
        _hasGuestMigratableData = true;
        return;
      }
    }
    _hasGuestMigratableData = false;
  }

  static bool _guestFitMapHasData(Map<String, dynamic>? m) {
    if (m == null || m.isEmpty) return false;
    final sessions = (m['sessions'] as List?)?.isNotEmpty == true;
    final routines = (m['routines'] as List?)?.isNotEmpty == true;
    final bodyweight = (m['bodyweight'] as List?)?.isNotEmpty == true;
    final measures = (m['measures'] as List?)?.isNotEmpty == true;
    final customMeasures = (m['customMeasures'] as List?)?.isNotEmpty == true;
    final customEx = (m['custom'] as List?)?.isNotEmpty == true;
    final nut = m['nutrition'] as Map?;
    final foodLog =
        (nut?['log'] as List?)?.isNotEmpty == true || (nut?['food'] as List?)?.isNotEmpty == true;
    final waterLog = (nut?['water'] as List?)?.isNotEmpty == true;
    final mealPlans =
        (nut?['plans'] as List?)?.isNotEmpty == true || (nut?['mealPlans'] as List?)?.isNotEmpty == true;
    return sessions ||
        routines ||
        bodyweight ||
        measures ||
        customMeasures ||
        customEx ||
        foodLog ||
        waterLog ||
        mealPlans;
  }

  Future<void> _refreshOutboxCounters({bool scheduleBackoff = false}) async {
    final uid = user?.id ?? 0;
    if (uid <= 0) {
      pendingOutboxCount = 0;
      permanentFailureCount = 0;
      pendingSyncIds.clear();
      return;
    }
    final ops = await outbox.loadForUser(uid);
    pendingOutboxCount = ops.length;
    permanentFailureCount = ops.where((o) => o.permanentFailure).length;
    pendingSyncIds
      ..clear()
      ..addAll(ops.map((o) => o.clientId));

    final meta = await syncService.loadMetadata(uid);
    if (meta.lastSyncedAt != null) {
      lastSyncedAt = meta.lastSyncedAt!.toLocal();
    }

    if (scheduleBackoff) {
      _scheduleBackoffRetry(ops);
    }
  }

  void _scheduleBackoffRetry(List<OutboxOperation> ops) {
    _backoffRetryTimer?.cancel();
    _backoffRetryTimer = null;
    if (!isAuthenticated) return;
    final retryable = ops.where((o) => !o.permanentFailure).toList();
    if (retryable.isEmpty) return;

    final now = DateTime.now().toUtc();
    DateTime? earliest;
    for (final op in retryable) {
      final at = op.nextAttemptAt;
      if (at == null) continue;
      if (earliest == null || at.isBefore(earliest)) {
        earliest = at;
      }
    }
    if (earliest == null) return;
    final diff = earliest.difference(now);
    final delay = diff.isNegative
        ? const Duration(seconds: 2)
        : (diff.inSeconds > 900 ? const Duration(seconds: 900) : diff + const Duration(milliseconds: 50));
    _backoffRetryTimer = Timer(delay, () {
      if (isAuthenticated) {
        unawaited(syncNow(pullUpdates: false));
      }
    });
  }

  void _handleSessionExpired() {
    _cancelSyncTimers();
    final wasAuthenticated = user != null || Store.instance.currentScopeUserId != null;
    user = null;
    _resetScopedInMemoryData();
    _hasGuestMigratableData = false;
    lastError = 'Your session expired. Please sign in again.';
    unawaited(() async {
      if (wasAuthenticated) {
        fit.reloadForUserScope(null, flushCurrentFirst: true);
      }
      await _loadLocal(forUserId: null);
      await _refreshOutboxCounters();
      notifyListeners();
    }());
  }

  Future<void> pingServer() async {
    serverReachable = await api.checkHealth();
    if (serverReachable == true && isAuthenticated && pendingSyncCount > 0) {
      unawaited(syncNow(pullUpdates: true, resetRetry: true));
    }
    notifyListeners();
  }

  Future<void> updateServerUrl(String url) async {
    await authStorage.setServerUrl(url);
    serverUrl = await authStorage.getServerUrl();
    serverReachable = await api.checkHealth();
    notifyListeners();
  }

  Future<void> register({
    required String email,
    required String fullName,
    required String password,
  }) async {
    _cancelSyncTimers();
    isBusy = true;
    lastError = null;
    notifyListeners();
    try {
      final session = await api.register(
        email: email,
        fullName: fullName,
        password: password,
      );
      if (Store.instance.currentScopeUserId == null) {
        fit.persistNow();
        await _saveLocal();
      }
      user = session.user;
      serverReachable = true;
      fit.reloadForUserScope(session.user.id, flushCurrentFirst: true);
      await _loadLocal(forUserId: session.user.id);
      await _refreshGuestMigratableFlag();
      await _refreshOutboxCounters();
      await refreshAuthenticatedData();
    } catch (e) {
      lastError = e.toString();
      rethrow;
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  Future<void> login({
    required String email,
    required String password,
  }) async {
    _cancelSyncTimers();
    isBusy = true;
    lastError = null;
    notifyListeners();
    try {
      final session = await api.login(email: email, password: password);
      if (Store.instance.currentScopeUserId == null) {
        fit.persistNow();
        await _saveLocal();
      }
      user = session.user;
      serverReachable = true;
      fit.reloadForUserScope(session.user.id, flushCurrentFirst: true);
      await _loadLocal(forUserId: session.user.id);
      await _refreshGuestMigratableFlag();
      await _refreshOutboxCounters();
      await refreshAuthenticatedData();
    } catch (e) {
      lastError = e.toString();
      rethrow;
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  Future<void> logout({bool allDevices = false}) async {
    _cancelSyncTimers();
    final previousUid = user?.id;
    await api.logout(allDevices: allDevices);
    user = null;
    lastError = null;
    syncErrorMessage = null;
    _hasGuestMigratableData = false;
    if ((previousUid != null && previousUid > 0) || Store.instance.currentScopeUserId != null) {
      fit.reloadForUserScope(null, flushCurrentFirst: true);
    }
    await _loadLocal(forUserId: null);
    await _refreshOutboxCounters();
    notifyListeners();
  }

  Future<List<AuthSessionInfo>> listSessions() => api.listSessions();

  Future<void> revokeSession(String sessionId) async {
    final currentSid = await authStorage.getSessionId();
    await api.revokeSession(sessionId);
    if (currentSid == sessionId) {
      _cancelSyncTimers();
      await authStorage.clearSession();
      user = null;
      _hasGuestMigratableData = false;
      fit.reloadForUserScope(null, flushCurrentFirst: true);
      await _loadLocal(forUserId: null);
      await _refreshOutboxCounters();
      notifyListeners();
    }
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    _cancelSyncTimers();
    await api.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    user = null;
    lastError = null;
    syncErrorMessage = null;
    _hasGuestMigratableData = false;
    fit.reloadForUserScope(null, flushCurrentFirst: true);
    await _loadLocal(forUserId: null);
    await _refreshOutboxCounters();
    notifyListeners();
  }

  Future<void> deleteAccount({
    required String password,
    required String confirmation,
  }) async {
    _cancelSyncTimers();
    final deletedId = user?.id ?? 0;
    await api.deleteAccount(password: password, confirmation: confirmation);
    await _clearUserLocalCache(deletedId);
    if (deletedId > 0) {
      await Store.instance.clearScope(deletedId);
      await outbox.clearUser(deletedId);
      await syncService.clearMetadata(deletedId);
    }
    user = null;
    lastError = null;
    syncErrorMessage = null;
    _hasGuestMigratableData = false;
    fit.reloadForUserScope(null, flushCurrentFirst: false);
    await _loadLocal(forUserId: null);
    await _refreshOutboxCounters();
    notifyListeners();
  }

  Future<SyncCycleResult> syncNow({
    bool pullUpdates = true,
    bool resetRetry = false,
  }) async {
    final uid = user?.id ?? 0;
    if (uid <= 0) return const SyncCycleResult();
    if (resetRetry) {
      await outbox.resetRetriesForUser(uid, includePermanent: true);
    }
    _activeSyncRequests++;
    notifyListeners();
    try {
      final result = await syncService.synchronize(uid, pullUpdates: pullUpdates);
      if (result.authExpired) {
        serverReachable = true;
        syncErrorMessage = result.errorMessage ?? 'Session expired. Pending changes kept offline.';
        lastError = syncErrorMessage;
        return result;
      }
      if (result.networkOffline) {
        serverReachable = false;
        syncErrorMessage = result.errorMessage;
        lastError = result.errorMessage;
      } else if (result.failedCount > 0) {
        serverReachable = true;
        syncErrorMessage = result.errorMessage;
        lastError = result.errorMessage;
      } else {
        serverReachable = true;
        syncErrorMessage = null;
        lastError = null;
        lastSyncedAt = DateTime.now();
        // If this online push succeeded after earlier offline failures, clear backoff delays
        // on any newly-unblocked operations so the next cycle flushes cleanly.
        if (result.pushedCount > 0) {
          await outbox.resetRetriesForUser(uid);
        }
      }
      await _refreshOutboxCounters(scheduleBackoff: !result.ok && !result.authExpired);
      return result;
    } finally {
      if (_activeSyncRequests > 0) _activeSyncRequests--;
      notifyListeners();
    }
  }

  Future<void> onAppResumed() async {
    if (!isAuthenticated) return;
    await syncNow(pullUpdates: true, resetRetry: true);
  }

  void onAppPaused() {
    _cancelSyncTimers();
    fit.persistNow();
    unawaited(_saveLocal());
  }

  Future<void> discardPermanentFailures() async {
    final uid = user?.id ?? 0;
    if (uid <= 0) return;
    final ops = await outbox.loadForUser(uid);
    for (final op in ops.where((o) => o.permanentFailure)) {
      await outbox.removeOperationById(uid, op.id);
    }
    syncErrorMessage = null;
    await _refreshOutboxCounters();
    notifyListeners();
  }

  void scheduleSync({
    Duration delay = const Duration(milliseconds: 15),
    bool pullUpdates = false,
  }) {
    if (!isAuthenticated) return;
    _syncDebounceTimer?.cancel();
    _syncDebounceTimer = Timer(delay, () {
      _syncDebounceTimer = null;
      if (isAuthenticated) {
        unawaited(syncNow(pullUpdates: pullUpdates));
      }
    });
  }

  Future<void> refreshAuthenticatedData() async {
    final token = await authStorage.getToken();
    final refreshToken = await authStorage.getRefreshToken();
    if ((token == null || token.isEmpty) &&
        (refreshToken == null || refreshToken.isEmpty) &&
        !isAuthenticated) {
      return;
    }
    try {
      final fetchedUser = await api.fetchMe();
      user = fetchedUser;
      await authStorage.setUserId(fetchedUser.id);
      await authStorage.setEmail(fetchedUser.email);
      await authStorage.setFullName(fetchedUser.fullName);
      if (_loadedScopeUserId != fetchedUser.id ||
          Store.instance.currentScopeUserId != fetchedUser.id) {
        fit.reloadForUserScope(fetchedUser.id, flushCurrentFirst: false);
        await _loadLocal(forUserId: fetchedUser.id);
      }
      await _refreshGuestMigratableFlag();

      profile = await api.fetchProfile();
      if (profile != null) {
        _syncProfileTargetsToFit(profile!);
      }

      await syncNow(pullUpdates: true, resetRetry: true);

      try {
        serverDiarySummary = await api.fetchDailyDiarySummary();
      } catch (_) {}
      await Future.wait([
        _refreshWaterSlice(),
        _refreshBodySlice(),
        _refreshWorkoutsSlice(),
        _refreshKitchenSlice(),
        _refreshPlansSlice(),
      ]);

      serverReachable = true;
      lastError = null;
      if (pendingSyncCount == 0 && permanentFailureCount == 0) {
        lastSyncedAt = DateTime.now();
      }
    } on NutriApiException catch (e) {
      if (e.statusCode == 401) {
        _cancelSyncTimers();
        await authStorage.clearSession();
        user = null;
        fit.reloadForUserScope(null, flushCurrentFirst: false);
        await _loadLocal(forUserId: null);
      }
      lastError = e.message;
      if (e.isNetworkError) serverReachable = false;
    } catch (e) {
      lastError = e.toString();
    }
    notifyListeners();
  }

  Future<void> _refreshWaterSlice() async {
    try {
      serverWaterSummary = await api.fetchWaterDailySummary(
        dateIso: NutriContractMappers.isoDateOnly(DateTime.now()),
      );
      waterHistory = await api.fetchWaterHistory(days: 30);
    } catch (_) {}
  }

  Future<void> _refreshBodySlice() async {
    try {
      serverBodyProgress = await api.fetchBodyProgress();
    } catch (_) {}
  }

  Future<void> _refreshWorkoutsSlice() async {
    try {
      serverPersonalRecords = await api.listPersonalRecords();
    } catch (_) {}
  }

  Future<void> _refreshKitchenSlice() async {
    try {
      final remotePantry = await api.listPantryItems();
      final remoteGrocery = await api.listGroceryItems();
      final settings = await api.fetchKitchenSettings();
      _mergeRemotePantry(remotePantry);
      _mergeRemoteGrocery(remoteGrocery);
      _applyKitchenSettings(settings);
      await _saveLocal();
    } catch (_) {}
  }

  Future<void> _refreshPlansSlice() async {
    try {
      serverMealPlans = await api.listMealPlans();
    } catch (_) {}
  }

  Future<List<CloudExerciseHistoryEntry>> fetchExerciseHistory(String exerciseKey) async {
    if (!isAuthenticated) return const [];
    return api.fetchExerciseHistory(exerciseKey);
  }

  Future<void> _enqueueOutboxOp({
    required int userId,
    required String domain,
    required String action,
    required String clientId,
    required Map<String, dynamic> payload,
    DateTime? updatedAt,
  }) async {
    if (userId <= 0) return;
    await outbox.enqueue(
      userId: userId,
      domain: domain,
      action: action,
      clientId: clientId,
      payload: payload,
      updatedAt: updatedAt,
    );
    if (user?.id == userId) {
      await _refreshOutboxCounters();
      notifyListeners();
    }
  }

  void _handleFitMutation(FitCloudEvent event) {
    final uid = user?.id ?? 0;
    if (uid <= 0) return;
    final now = DateTime.now().toUtc();
    switch (event.domain) {
      case 'food':
        final entry = event.data as FoodEntry;
        final isDelete = event.action == 'delete';
        unawaited(_enqueueAndSchedule(
          uid: uid,
          domain: SyncDomain.diary,
          action: isDelete ? 'delete' : 'upsert',
          clientId: entry.id,
          payload: GymManeApiMappers.foodEntryToSyncItem(
            entry,
            updatedAt: now,
            deletedAt: isDelete ? now : null,
          ),
          updatedAt: now,
        ));
      case 'water':
        final sip = event.data as WaterSip;
        final cid = GymManeApiMappers.waterSipClientId(sip);
        final isDelete = event.action == 'delete';
        unawaited(_enqueueAndSchedule(
          uid: uid,
          domain: SyncDomain.water,
          action: isDelete ? 'delete' : 'upsert',
          clientId: cid,
          payload: {
            'client_id': cid,
            'logged_at': sip.at.toUtc().toIso8601String(),
            'date': NutriContractMappers.isoDateOnly(sip.at),
            'amount_ml': sip.ml,
            'updated_at': now.toIso8601String(),
            if (isDelete) 'deleted_at': now.toIso8601String(),
          },
          updatedAt: now,
        ));
      case 'bodyweight':
        final bw = event.data as BodyweightEntry;
        final cid = GymManeApiMappers.bodyweightClientId(bw);
        final isDelete = event.action == 'delete';
        unawaited(_enqueueAndSchedule(
          uid: uid,
          domain: SyncDomain.bodyweight,
          action: isDelete ? 'delete' : 'upsert',
          clientId: cid,
          payload: {
            'client_id': cid,
            'logged_at': bw.date.toUtc().toIso8601String(),
            'date': NutriContractMappers.isoDateOnly(bw.date),
            'weight_kg': bw.kg,
            if (bw.note.isNotEmpty) 'note': bw.note,
            'updated_at': now.toIso8601String(),
            if (isDelete) 'deleted_at': now.toIso8601String(),
          },
          updatedAt: now,
        ));
      case 'measure':
        final m = event.data as BodyMeasure;
        final cid = GymManeApiMappers.bodyMeasureClientId(m);
        final isDelete = event.action == 'delete';
        unawaited(_enqueueAndSchedule(
          uid: uid,
          domain: SyncDomain.measure,
          action: isDelete ? 'delete' : 'upsert',
          clientId: cid,
          payload: {
            'client_id': cid,
            'logged_at': m.date.toUtc().toIso8601String(),
            'date': NutriContractMappers.isoDateOnly(m.date),
            'metric_key': m.key,
            'value': m.value,
            if (m.left != null) 'left_value': m.left,
            if (m.right != null) 'right_value': m.right,
            if (m.low != null) 'low_value': m.low,
            if (m.pulse != null) 'pulse': m.pulse,
            if (m.note.isNotEmpty) 'note': m.note,
            'updated_at': now.toIso8601String(),
            if (isDelete) 'deleted_at': now.toIso8601String(),
          },
          updatedAt: now,
        ));
      case 'custom_measure':
        final isDelete = event.action == 'delete';
        final cid = isDelete ? event.data as String : (event.data as CustomMeasure).id;
        final c = isDelete ? null : event.data as CustomMeasure;
        unawaited(_enqueueAndSchedule(
          uid: uid,
          domain: SyncDomain.customMeasure,
          action: isDelete ? 'delete' : 'upsert',
          clientId: cid,
          payload: {
            'client_id': cid,
            'name': c?.name ?? 'Custom',
            'unit': c?.unit.isEmpty == false ? c!.unit : 'cm',
            'is_length': c?.length ?? true,
            'updated_at': now.toIso8601String(),
            if (isDelete) 'deleted_at': now.toIso8601String(),
          },
          updatedAt: now,
        ));
      case 'workout':
        final sess = event.data as LoggedSession;
        final cid = GymManeApiMappers.workoutSessionClientId(sess);
        final isDelete = event.action == 'delete';
        unawaited(_enqueueAndSchedule(
          uid: uid,
          domain: SyncDomain.workout,
          action: isDelete ? 'delete' : 'upsert',
          clientId: cid,
          payload: GymManeApiMappers.workoutSessionToApiPayload(
            sess,
            clientId: cid,
            updatedAt: now,
            deletedAt: isDelete ? now : null,
          ),
          updatedAt: now,
        ));
      case 'routine':
        final isDelete = event.action == 'delete';
        final cid = isDelete ? event.data as String : (event.data as Routine).id;
        final payload = isDelete
            ? {
                'client_id': cid,
                'name': 'Deleted Routine',
                'archived': false,
                'config': <String, dynamic>{},
                'updated_at': now.toIso8601String(),
                'deleted_at': now.toIso8601String(),
              }
            : GymManeApiMappers.routineToApiPayload(event.data as Routine, updatedAt: now);
        unawaited(_enqueueAndSchedule(
          uid: uid,
          domain: SyncDomain.routine,
          action: isDelete ? 'delete' : 'upsert',
          clientId: cid,
          payload: payload,
          updatedAt: now,
        ));
      case 'custom_exercise':
        final isDelete = event.action == 'delete';
        final cid = isDelete ? event.data as String : (event.data as Exercise).id;
        final payload = isDelete
            ? {
                'client_id': cid,
                'name': 'Deleted Exercise',
                'primary_muscle': 'chest',
                'updated_at': now.toIso8601String(),
                'deleted_at': now.toIso8601String(),
              }
            : GymManeApiMappers.customExerciseToApiPayload(event.data as Exercise, updatedAt: now);
        unawaited(_enqueueAndSchedule(
          uid: uid,
          domain: SyncDomain.customExercise,
          action: isDelete ? 'delete' : 'upsert',
          clientId: cid,
          payload: payload,
          updatedAt: now,
        ));
      case 'meal_plan':
        final isDelete = event.action == 'delete';
        final cid = isDelete ? event.data as String : (event.data as MealPlan).id;
        final mp = isDelete ? null : event.data as MealPlan;
        unawaited(_enqueueAndSchedule(
          uid: uid,
          domain: SyncDomain.mealPlan,
          action: isDelete ? 'delete' : 'upsert',
          clientId: cid,
          payload: {
            'client_id': cid,
            'name': mp?.name ?? 'Deleted Plan',
            'plan_type': 'saved_meal',
            if (mp != null) 'items': mp.items.map((e) => e.toJson()).toList(),
            'updated_at': now.toIso8601String(),
            if (isDelete) 'deleted_at': now.toIso8601String(),
          },
          updatedAt: now,
        ));
      case 'nutrition_goals':
        final g = event.data as NutritionGoals;
        unawaited(_enqueueAndSchedule(
          uid: uid,
          domain: SyncDomain.progress,
          action: 'upsert',
          clientId: 'nutrition_goals_active',
          payload: {
            'client_id': 'nutrition_goals_active',
            'record_type': 'nutrition_goals',
            'date': NutriContractMappers.isoDateOnly(DateTime.now()),
            'payload': g.toJson(),
            'updated_at': now.toIso8601String(),
          },
          updatedAt: now,
        ));
    }
  }

  Future<void> _enqueueAndSchedule({
    required int uid,
    required String domain,
    required String action,
    required String clientId,
    required Map<String, dynamic> payload,
    DateTime? updatedAt,
  }) async {
    await _enqueueOutboxOp(
      userId: uid,
      domain: domain,
      action: action,
      clientId: clientId,
      payload: payload,
      updatedAt: updatedAt,
    );
    scheduleSync();
  }

  /// Explicitly migrates guest local data into the signed-in account without silent overwrites.
  Future<int> migrateGuestDataToCurrentAccount({bool clearGuestAfterMigration = true}) async {
    final uid = user?.id ?? 0;
    if (uid <= 0) return 0;

    var imported = 0;
    final now = DateTime.now().toUtc();
    final guestFit = Store.instance.loadGuestData();
    final guestNutri = await _readLocalMapForUser(null);

    if (_guestFitMapHasData(guestFit)) {
      fit.applyCloudHydration(() {
        final existingCustomMeasures = {for (final c in fit.customMeasures) c.id};
        for (final raw in (guestFit['customMeasures'] as List?) ?? const []) {
          if (raw is! Map) continue;
          final c = CustomMeasure.fromJson(raw.cast<String, dynamic>());
          if (c == null) continue;
          if (existingCustomMeasures.add(c.id)) {
            fit.customMeasures.add(c);
            imported++;
            unawaited(_enqueueOutboxOp(
              userId: uid,
              domain: SyncDomain.customMeasure,
              action: 'upsert',
              clientId: c.id,
              payload: {
                'client_id': c.id,
                'name': c.name,
                'unit': c.unit.isEmpty ? 'cm' : c.unit,
                'is_length': c.length,
                'updated_at': now.toIso8601String(),
              },
              updatedAt: now,
            ));
          }
        }

        final existingCustomEx = {for (final e in fit.customExercises) e.id};
        for (final raw in (guestFit['custom'] as List?) ?? const []) {
          if (raw is! Map) continue;
          final ex = Exercise.fromJson(raw.cast<String, dynamic>());
          if (existingCustomEx.add(ex.id)) {
            fit.customExercises.add(ex);
            imported++;
            unawaited(_enqueueOutboxOp(
              userId: uid,
              domain: SyncDomain.customExercise,
              action: 'upsert',
              clientId: ex.id,
              payload: GymManeApiMappers.customExerciseToApiPayload(ex, updatedAt: now),
              updatedAt: now,
            ));
          }
        }

        final existingRoutines = {for (final r in fit.routines) r.id};
        for (final raw in (guestFit['routines'] as List?) ?? const []) {
          if (raw is! Map) continue;
          final r = Routine.fromJson(raw.cast<String, dynamic>());
          if (existingRoutines.add(r.id)) {
            fit.routines.add(r);
            imported++;
            unawaited(_enqueueOutboxOp(
              userId: uid,
              domain: SyncDomain.routine,
              action: 'upsert',
              clientId: r.id,
              payload: GymManeApiMappers.routineToApiPayload(r, updatedAt: now),
              updatedAt: now,
            ));
          }
        }

        final existingSessions = {
          for (final s in fit.sessions) GymManeApiMappers.workoutSessionClientId(s)
        };
        for (final raw in (guestFit['sessions'] as List?) ?? const []) {
          if (raw is! Map) continue;
          final s = LoggedSession.fromJson(raw.cast<String, dynamic>());
          final cid = GymManeApiMappers.workoutSessionClientId(s);
          if (existingSessions.add(cid)) {
            fit.sessions.add(s);
            imported++;
            unawaited(_enqueueOutboxOp(
              userId: uid,
              domain: SyncDomain.workout,
              action: 'upsert',
              clientId: cid,
              payload: GymManeApiMappers.workoutSessionToApiPayload(
                s,
                clientId: cid,
                updatedAt: now,
              ),
              updatedAt: now,
            ));
          }
        }

        final existingWeights = {
          for (final bw in fit.bodyweight) GymManeApiMappers.bodyweightClientId(bw)
        };
        for (final raw in (guestFit['bodyweight'] as List?) ?? const []) {
          if (raw is! Map) continue;
          final bw = BodyweightEntry.fromJson(raw.cast<String, dynamic>());
          final cid = GymManeApiMappers.bodyweightClientId(bw);
          if (existingWeights.add(cid)) {
            fit.bodyweight.add(bw);
            imported++;
            unawaited(_enqueueOutboxOp(
              userId: uid,
              domain: SyncDomain.bodyweight,
              action: 'upsert',
              clientId: cid,
              payload: {
                'client_id': cid,
                'logged_at': bw.date.toUtc().toIso8601String(),
                'date': NutriContractMappers.isoDateOnly(bw.date),
                'weight_kg': bw.kg,
                if (bw.note.isNotEmpty) 'note': bw.note,
                'updated_at': now.toIso8601String(),
              },
              updatedAt: now,
            ));
          }
        }

        final existingMeasures = {
          for (final m in fit.measures) GymManeApiMappers.bodyMeasureClientId(m)
        };
        for (final raw in (guestFit['measures'] as List?) ?? const []) {
          if (raw is! Map) continue;
          final m = BodyMeasure.fromJson(raw.cast<String, dynamic>());
          final cid = GymManeApiMappers.bodyMeasureClientId(m);
          if (existingMeasures.add(cid)) {
            fit.measures.add(m);
            imported++;
            unawaited(_enqueueOutboxOp(
              userId: uid,
              domain: SyncDomain.measure,
              action: 'upsert',
              clientId: cid,
              payload: {
                'client_id': cid,
                'logged_at': m.date.toUtc().toIso8601String(),
                'date': NutriContractMappers.isoDateOnly(m.date),
                'metric_key': m.key,
                'value': m.value,
                if (m.left != null) 'left_value': m.left,
                if (m.right != null) 'right_value': m.right,
                if (m.low != null) 'low_value': m.low,
                if (m.pulse != null) 'pulse': m.pulse,
                if (m.note.isNotEmpty) 'note': m.note,
                'updated_at': now.toIso8601String(),
              },
              updatedAt: now,
            ));
          }
        }

        final nut = guestFit['nutrition'] as Map?;
        if (nut != null) {
          final existingFoodIds = {for (final f in fit.foodLog) f.id};
          final rawFood = (nut['log'] as List?) ?? (nut['food'] as List?) ?? const [];
          for (final raw in rawFood) {
            if (raw is! Map) continue;
            final f = FoodEntry.fromJson(raw.cast<String, dynamic>());
            if (f.id.isNotEmpty && existingFoodIds.add(f.id)) {
              fit.foodLog.add(f);
              imported++;
              unawaited(_enqueueOutboxOp(
                userId: uid,
                domain: SyncDomain.diary,
                action: 'upsert',
                clientId: f.id,
                payload: GymManeApiMappers.foodEntryToSyncItem(f, updatedAt: now),
                updatedAt: now,
              ));
            }
          }

          final existingWaterIds = {
            for (final w in fit.waterLog) GymManeApiMappers.waterSipClientId(w)
          };
          for (final raw in (nut['water'] as List?) ?? const []) {
            if (raw is! Map) continue;
            final w = WaterSip.fromJson(raw.cast<String, dynamic>());
            final cid = GymManeApiMappers.waterSipClientId(w);
            if (existingWaterIds.add(cid)) {
              fit.waterLog.add(w);
              imported++;
              unawaited(_enqueueOutboxOp(
                userId: uid,
                domain: SyncDomain.water,
                action: 'upsert',
                clientId: cid,
                payload: {
                  'client_id': cid,
                  'logged_at': w.at.toUtc().toIso8601String(),
                  'date': NutriContractMappers.isoDateOnly(w.at),
                  'amount_ml': w.ml,
                  'updated_at': now.toIso8601String(),
                },
                updatedAt: now,
              ));
            }
          }

          final existingPlans = {for (final mp in fit.mealPlans) mp.id};
          for (final raw in (nut['plans'] as List?) ?? const []) {
            if (raw is! Map) continue;
            final mp = MealPlan.fromJson(raw.cast<String, dynamic>());
            if (mp.id.isNotEmpty && existingPlans.add(mp.id)) {
              fit.mealPlans.add(mp);
              imported++;
              unawaited(_enqueueOutboxOp(
                userId: uid,
                domain: SyncDomain.mealPlan,
                action: 'upsert',
                clientId: mp.id,
                payload: {
                  'client_id': mp.id,
                  'name': mp.name,
                  'plan_type': 'saved_meal',
                  'items': mp.items.map((e) => e.toJson()).toList(),
                  'updated_at': now.toIso8601String(),
                },
                updatedAt: now,
              ));
            }
          }
        }
      });
    }

    if (guestNutri != null) {
      final existingPantry = {for (final p in pantryItems) p.id};
      for (final raw in (guestNutri['pantry'] as List?) ?? const []) {
        if (raw is! Map) continue;
        final p = PantryItem.fromJson(raw.cast<String, dynamic>());
        if (existingPantry.add(p.id)) {
          pantryItems = [...pantryItems, p];
          imported++;
          await _enqueueOutboxOp(
            userId: uid,
            domain: SyncDomain.pantry,
            action: 'upsert',
            clientId: p.id,
            payload: p.toServerSyncJson(),
            updatedAt: p.updatedAt ?? now,
          );
        }
      }

      final existingGrocery = {for (final g in groceryItems) g.id};
      for (final raw in (guestNutri['grocery'] as List?) ?? const []) {
        if (raw is! Map) continue;
        final g = GroceryItem.fromJson(raw.cast<String, dynamic>());
        if (existingGrocery.add(g.id)) {
          groceryItems = [...groceryItems, g];
          imported++;
          await _enqueueOutboxOp(
            userId: uid,
            domain: SyncDomain.grocery,
            action: 'upsert',
            clientId: g.id,
            payload: g.toServerSyncJson(),
            updatedAt: g.updatedAt ?? now,
          );
        }
      }

      final existingRecipes = {
        for (final r in savedRecipes) (r.clientId ?? r.title)
      };
      for (final raw in (guestNutri['saved_recipes'] as List?) ?? const []) {
        if (raw is! Map) continue;
        var r = GeneratedRecipe.fromJson(raw.cast<String, dynamic>());
        final cid = (r.clientId != null && r.clientId!.isNotEmpty)
            ? r.clientId!
            : 'rec_mig_${r.title.hashCode}';
        if (existingRecipes.add(cid)) {
          r = r.copyWith(clientId: cid, updatedAt: r.updatedAt ?? now);
          savedRecipes = [...savedRecipes, r];
          imported++;
          await _enqueueOutboxOp(
            userId: uid,
            domain: SyncDomain.recipe,
            action: 'upsert',
            clientId: cid,
            payload: r.toJson(),
            updatedAt: r.updatedAt ?? now,
          );
        }
      }
      await _saveLocal();
    }

    if (clearGuestAfterMigration) {
      await Store.instance.clearScope(null);
      await _clearGuestLocalCache();
    }
    _hasGuestMigratableData = false;
    await _refreshOutboxCounters();
    notifyListeners();
    if (imported > 0) {
      unawaited(syncNow(pullUpdates: true, resetRetry: true));
    }
    return imported;
  }

  Future<NutriProfile> saveRemoteProfile({
    required int age,
    required double heightCm,
    required double weightKg,
    required String gender,
    required String dietaryPreference,
    required String activityLevel,
    required String fitnessGoal,
    required List<String> allergies,
    required bool healthDataConsent,
  }) async {
    final updated = await api.saveProfile(
      age: age,
      heightCm: heightCm,
      weightKg: weightKg,
      gender: gender,
      dietaryPreference: dietaryPreference,
      activityLevel: activityLevel,
      fitnessGoal: fitnessGoal,
      allergies: allergies,
      healthDataConsent: healthDataConsent,
    );
    profile = updated;
    _syncProfileTargetsToFit(updated);
    notifyListeners();
    return updated;
  }

  void _syncProfileTargetsToFit(NutriProfile p) {
    final kcal = p.estimatedDailyCalories;
    if (kcal != null && kcal > 0) {
      final protein = ((kcal * 0.25) / 4).round();
      final fat = ((kcal * 0.28) / 9).round();
      final carbs = ((kcal - protein * 4 - fat * 9) / 4).clamp(50, 600).round();
      fit.setNutritionGoals(
        NutritionGoals(
          kcal: kcal,
          protein: protein,
          carbs: carbs,
          fat: fat,
        ),
      );
    }
  }

  /// Logs a catalog food to GymMane's local diary AND durably enqueues + syncs to backend diary.
  Future<String?> logCatalogFood({
    required CatalogFood food,
    required double portionQuantity,
    required CatalogPortion portion,
    required Meal meal,
  }) async {
    final grams = portion.gramWeight * portionQuantity;
    final scale = grams / 100.0;
    final macros = Macros(
      kcal: food.caloriesPer100g * scale,
      protein: food.proteinPer100g * scale,
      carbs: food.carbsPer100g * scale,
      fat: food.fatPer100g * scale,
      fiber: (food.fiberPer100g ?? 0) * scale,
      sugar: (food.sugarPer100g ?? 0) * scale,
      sodium: (food.sodiumMgPer100g ?? 0) * scale,
    );
    final entry = fit.logQuick(
      '${food.name} (${portionQuantity.toStringAsFixed(portionQuantity == portionQuantity.roundToDouble() ? 0 : 1)} ${portion.unitName})',
      macros,
      meal: meal,
      notifyCloud: false,
    );

    final uid = user?.id ?? 0;
    if (uid <= 0 || food.id <= 0) {
      return 'Logged locally. Sign in to sync with NutriScan server diary.';
    }

    final cid = entry?.id ?? 'cat_${DateTime.now().microsecondsSinceEpoch}';
    final now = DateTime.now().toUtc();
    final loggedAt = (entry?.at ?? DateTime.now()).toUtc();
    await _enqueueOutboxOp(
      userId: uid,
      domain: SyncDomain.diary,
      action: 'upsert',
      clientId: cid,
      payload: {
        'client_id': cid,
        'entry_source': 'catalog',
        'food_id': food.id,
        'meal_type': NutriContractMappers.normalizeMealType(meal.id),
        'portion_quantity': portionQuantity,
        'portion_unit': portion.unitName,
        'date': NutriContractMappers.isoDateOnly(loggedAt),
        'logged_at': loggedAt.toIso8601String(),
        'updated_at': now.toIso8601String(),
      },
      updatedAt: now,
    );

    final res = await syncNow(pullUpdates: false, resetRetry: true);
    if (res.ok) {
      try {
        serverDiarySummary = await api.fetchDailyDiarySummary();
      } catch (_) {}
      return null;
    }
    return 'Logged locally; pending sync (${res.errorMessage ?? 'offline'})';
  }

  /// Logs a scanned food item locally AND persists via durable outbox + sync engine.
  Future<String?> logScannedFood({
    required ScannedFoodItem item,
    required Meal meal,
  }) async {
    final macros = Macros(
      kcal: item.calories ?? 0,
      protein: item.proteinG ?? 0,
      carbs: item.carbsG ?? 0,
      fat: item.fatG ?? 0,
      fiber: item.fiberG ?? 0,
    );
    final entry = fit.logQuick(
      '${item.foodName} (${item.estimatedServingLabel})',
      macros,
      meal: meal,
      notifyCloud: false,
    );

    final uid = user?.id ?? 0;
    if (uid <= 0) {
      return 'Logged locally. Sign in to sync scanned meals to cloud.';
    }

    final cid = entry?.id ?? 'scan_${DateTime.now().microsecondsSinceEpoch}';
    final now = DateTime.now().toUtc();
    final loggedAt = (entry?.at ?? DateTime.now()).toUtc();
    final foodId = (item.inCatalog && (item.foodId ?? 0) > 0) ? item.foodId : null;
    await _enqueueOutboxOp(
      userId: uid,
      domain: SyncDomain.diary,
      action: 'upsert',
      clientId: cid,
      payload: {
        'client_id': cid,
        'entry_source': 'scanned',
        if (foodId != null) 'food_id': foodId,
        'meal_type': NutriContractMappers.normalizeMealType(meal.id),
        'portion_unit':
            item.estimatedServingLabel.trim().isEmpty ? 'serving' : item.estimatedServingLabel.trim(),
        'portion_quantity': 1.0,
        'food_name': item.foodName,
        'gram_weight_consumed':
            (item.estimatedGrams != null && item.estimatedGrams! > 0) ? item.estimatedGrams : 100.0,
        'calories': item.calories ?? 0.0,
        'protein': item.proteinG ?? 0.0,
        'carbs': item.carbsG ?? 0.0,
        'fat': item.fatG ?? 0.0,
        if (item.fiberG != null) 'fiber': item.fiberG,
        'data_confidence': item.dataConfidence,
        'date': NutriContractMappers.isoDateOnly(loggedAt),
        'logged_at': loggedAt.toIso8601String(),
        'updated_at': now.toIso8601String(),
      },
      updatedAt: now,
    );

    final res = await syncNow(pullUpdates: false, resetRetry: true);
    if (res.ok) {
      try {
        serverDiarySummary = await api.fetchDailyDiarySummary();
      } catch (_) {}
      return null;
    }
    return 'Logged locally; pending sync (${res.errorMessage ?? 'offline'})';
  }

  /// Logs one serving of a generated or saved recipe locally AND persists via durable outbox.
  Future<String?> logGeneratedRecipeServing({
    required GeneratedRecipe recipe,
    required Meal meal,
  }) async {
    final m = recipe.perServingMacros;
    if (m == null || (m.calories ?? 0) <= 0) {
      return 'Calculated per-serving macros unavailable to log.';
    }
    final macros = Macros(
      kcal: m.calories ?? 0,
      protein: m.protein ?? 0,
      carbs: m.carbs ?? 0,
      fat: m.fat ?? 0,
      fiber: m.fiber ?? 0,
    );
    final entry = fit.logQuick(
      recipe.title,
      macros,
      meal: meal,
      notifyCloud: false,
    );

    final uid = user?.id ?? 0;
    if (uid <= 0) {
      return 'Logged locally. Sign in to sync recipe meals to cloud.';
    }

    final cid = entry?.id ?? 'rec_${DateTime.now().microsecondsSinceEpoch}';
    final now = DateTime.now().toUtc();
    final loggedAt = (entry?.at ?? DateTime.now()).toUtc();
    await _enqueueOutboxOp(
      userId: uid,
      domain: SyncDomain.diary,
      action: 'upsert',
      clientId: cid,
      payload: {
        'client_id': cid,
        'entry_source': recipe.savedId != null ? 'recipe' : 'custom',
        if (recipe.savedId != null) 'recipe_id': recipe.savedId,
        'meal_type': NutriContractMappers.normalizeMealType(meal.id),
        'portion_unit': 'serving',
        'portion_quantity': 1.0,
        'food_name': recipe.title,
        'gram_weight_consumed': 250.0,
        'calories': m.calories ?? 0.0,
        'protein': m.protein ?? 0.0,
        'carbs': m.carbs ?? 0.0,
        'fat': m.fat ?? 0.0,
        if (m.fiber != null) 'fiber': m.fiber,
        'data_confidence': recipe.dataConfidence,
        'date': NutriContractMappers.isoDateOnly(loggedAt),
        'logged_at': loggedAt.toIso8601String(),
        'updated_at': now.toIso8601String(),
      },
      updatedAt: now,
    );

    final res = await syncNow(pullUpdates: false, resetRetry: true);
    if (res.ok) {
      try {
        serverDiarySummary = await api.fetchDailyDiarySummary();
      } catch (_) {}
      return null;
    }
    return 'Logged locally; pending sync (${res.errorMessage ?? 'offline'})';
  }

  Future<GeneratedRecipe> saveGeneratedRecipe(GeneratedRecipe recipe) async {
    final now = DateTime.now().toUtc();
    final cid = (recipe.clientId != null && recipe.clientId!.trim().isNotEmpty)
        ? recipe.clientId!.trim()
        : 'rec_${now.microsecondsSinceEpoch}';
    final normalized = recipe.copyWith(clientId: cid, updatedAt: now);

    savedRecipes = [
      normalized,
      ...savedRecipes.where((r) => r.clientId != cid),
    ];
    await _saveLocal();
    await saveRecipeToLocalPlans(normalized);
    notifyListeners();

    final uid = user?.id ?? 0;
    if (uid > 0) {
      await _enqueueOutboxOp(
        userId: uid,
        domain: SyncDomain.recipe,
        action: 'upsert',
        clientId: cid,
        payload: normalized.toJson(),
        updatedAt: now,
      );
      unawaited(syncNow(pullUpdates: false));
    }
    return savedRecipes.first;
  }

  Future<void> saveRecipeToLocalPlans(GeneratedRecipe recipe) async {
    final m = recipe.perServingMacros;
    final perServing = Macros(
      kcal: m?.calories ?? 0,
      protein: m?.protein ?? 0,
      carbs: m?.carbs ?? 0,
      fat: m?.fat ?? 0,
      fiber: m?.fiber ?? 0,
    );
    final entry = FoodEntry(
      id: 'ns_r_${DateTime.now().microsecondsSinceEpoch}',
      at: DateTime.now(),
      meal: Meal.lunch,
      name: recipe.title,
      grams: 250,
      per: perServing,
    );
    fit.saveRecipe(recipe.title, [entry]);
  }

  Future<void> removeSavedRecipe(GeneratedRecipe recipe) async {
    final now = DateTime.now().toUtc();
    savedRecipes = savedRecipes
        .where((r) => !(r.title == recipe.title &&
            r.savedId == recipe.savedId &&
            r.clientId == recipe.clientId))
        .toList();
    await _saveLocal();
    notifyListeners();

    final uid = user?.id ?? 0;
    if (uid > 0) {
      final cid = (recipe.clientId != null && recipe.clientId!.isNotEmpty)
          ? recipe.clientId!
          : (recipe.savedId != null ? 'saved_${recipe.savedId}' : '');
      if (cid.isNotEmpty) {
        await _enqueueOutboxOp(
          userId: uid,
          domain: SyncDomain.recipe,
          action: 'delete',
          clientId: cid,
          payload: recipe
              .copyWith(clientId: cid, updatedAt: now, deletedAt: now)
              .toJson(deletedAtOverride: now),
          updatedAt: now,
        );
        unawaited(syncNow(pullUpdates: false));
      } else if (recipe.savedId != null) {
        await api.deleteSavedRecipe(recipe.savedId!);
      }
    }
  }

  Future<void> sendCoachPrompt(String prompt) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty || isCoachBusy) return;

    final userMsg = CoachMessage(
      id: 'u_${DateTime.now().microsecondsSinceEpoch}',
      role: 'user',
      content: trimmed,
      timestamp: DateTime.now(),
    );
    coachHistory = [...coachHistory, userMsg];
    isCoachBusy = true;
    notifyListeners();

    if (!isAuthenticated) {
      coachHistory = [
        ...coachHistory,
        CoachMessage(
          id: 'err_${DateTime.now().microsecondsSinceEpoch}',
          role: 'assistant',
          content:
              'Please sign in to your NutriScan account first so the AI Coach can securely read your goals, allergies, and daily nutrition diary.',
          timestamp: DateTime.now(),
          isError: true,
        ),
      ];
      isCoachBusy = false;
      await _saveLocal();
      notifyListeners();
      return;
    }

    try {
      final reply = await api.sendCoachMessage(
        message: trimmed,
        history: coachHistory.where((m) => m.id != userMsg.id).toList(),
        pantryItems: pantryItems.map((e) => e.name).toList(),
        waterMlToday: fit.sipsOn(DateTime.now()),
      );
      coachHistory = [
        ...coachHistory,
        CoachMessage(
          id: 'a_${DateTime.now().microsecondsSinceEpoch}',
          role: 'assistant',
          content: reply.reply,
          timestamp: DateTime.now(),
          suggestedFollowups: reply.suggestedFollowups,
          model: reply.model,
        ),
      ];
      serverReachable = true;
    } catch (e) {
      coachHistory = [
        ...coachHistory,
        CoachMessage(
          id: 'err_${DateTime.now().microsecondsSinceEpoch}',
          role: 'assistant',
          content: 'AI Coach unavailable: $e',
          timestamp: DateTime.now(),
          isError: true,
        ),
      ];
    } finally {
      isCoachBusy = false;
      await _saveLocal();
      notifyListeners();
    }
  }

  Future<void> clearCoachHistory() async {
    coachHistory = [];
    await _saveLocal();
    notifyListeners();
  }

  Future<void> addPantryItem({
    required String name,
    required double quantity,
    required String unit,
    String category = 'Kitchen',
    DateTime? expiryDate,
    double lowStockThreshold = 1.0,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final now = DateTime.now().toUtc();
    final item = PantryItem(
      id: 'p_${now.microsecondsSinceEpoch}',
      name: clean,
      quantity: quantity,
      unit: unit.trim().isEmpty ? 'unit' : unit.trim(),
      category: category,
      expiryDate: expiryDate,
      lowStockThreshold: lowStockThreshold,
      updatedAt: now,
    );
    pantryItems = [item, ...pantryItems];
    await _saveLocal();
    notifyListeners();

    final uid = user?.id ?? 0;
    if (uid > 0) {
      await _enqueueOutboxOp(
        userId: uid,
        domain: SyncDomain.pantry,
        action: 'upsert',
        clientId: item.id,
        payload: item.toServerSyncJson(),
        updatedAt: now,
      );
      unawaited(syncNow(pullUpdates: false));
    }
  }

  Future<void> loadIndianStarterPantry() async {
    if (pantryItems.isNotEmpty) return;
    final now = DateTime.now();
    final utc = now.toUtc();
    pantryItems = [
      PantryItem(
        id: 'st_1',
        name: 'Toor Dal',
        quantity: 750,
        unit: 'g',
        category: 'Pulses',
        expiryDate: now.add(const Duration(days: 60)),
        lowStockThreshold: 200,
        updatedAt: utc,
      ),
      PantryItem(
        id: 'st_2',
        name: 'Paneer',
        quantity: 200,
        unit: 'g',
        category: 'Dairy',
        expiryDate: now.add(const Duration(days: 2)),
        lowStockThreshold: 100,
        updatedAt: utc,
      ),
      PantryItem(
        id: 'st_3',
        name: 'Spinach (Palak)',
        quantity: 1,
        unit: 'bunch',
        category: 'Greens',
        expiryDate: now.add(const Duration(days: 2)),
        lowStockThreshold: 1,
        updatedAt: utc,
      ),
      PantryItem(
        id: 'st_4',
        name: 'Onion',
        quantity: 4,
        unit: 'piece',
        category: 'Vegetables',
        expiryDate: now.add(const Duration(days: 10)),
        lowStockThreshold: 2,
        updatedAt: utc,
      ),
      PantryItem(
        id: 'st_5',
        name: 'Basmati Rice',
        quantity: 1200,
        unit: 'g',
        category: 'Grains',
        expiryDate: now.add(const Duration(days: 120)),
        lowStockThreshold: 250,
        updatedAt: utc,
      ),
    ];
    await _saveLocal();
    notifyListeners();

    final uid = user?.id ?? 0;
    if (uid > 0) {
      for (final p in pantryItems) {
        await _enqueueOutboxOp(
          userId: uid,
          domain: SyncDomain.pantry,
          action: 'upsert',
          clientId: p.id,
          payload: p.toServerSyncJson(),
          updatedAt: utc,
        );
      }
      unawaited(syncNow(pullUpdates: false));
    }
  }

  Future<void> adjustPantryQuantity(String id, double delta) async {
    PantryItem? updatedItem;
    final now = DateTime.now().toUtc();
    pantryItems = pantryItems.map((item) {
      if (item.id != id) return item;
      final next = (item.quantity + delta).clamp(0.0, 99999.0);
      updatedItem = PantryItem(
        id: item.id,
        remoteId: item.remoteId,
        name: item.name,
        quantity: next,
        unit: item.unit,
        category: item.category,
        expiryDate: item.expiryDate,
        lowStockThreshold: item.lowStockThreshold,
        updatedAt: now,
      );
      return updatedItem!;
    }).toList();
    await _saveLocal();
    notifyListeners();

    final uid = user?.id ?? 0;
    if (uid > 0 && updatedItem != null) {
      await _enqueueOutboxOp(
        userId: uid,
        domain: SyncDomain.pantry,
        action: 'upsert',
        clientId: updatedItem!.id,
        payload: updatedItem!.toServerSyncJson(),
        updatedAt: now,
      );
      unawaited(syncNow(pullUpdates: false));
    }
  }

  Future<void> removePantryItem(String id) async {
    final removed = pantryItems.where((e) => e.id == id).firstOrNull;
    pantryItems = pantryItems.where((e) => e.id != id).toList();
    await _saveLocal();
    notifyListeners();

    final uid = user?.id ?? 0;
    if (uid > 0 && removed != null) {
      final now = DateTime.now().toUtc();
      await _enqueueOutboxOp(
        userId: uid,
        domain: SyncDomain.pantry,
        action: 'delete',
        clientId: removed.id,
        payload: PantryItem(
          id: removed.id,
          name: removed.name,
          quantity: removed.quantity,
          unit: removed.unit,
          category: removed.category,
          expiryDate: removed.expiryDate,
          lowStockThreshold: removed.lowStockThreshold,
          updatedAt: now,
          deletedAt: now,
        ).toServerSyncJson(deletedAt: now),
        updatedAt: now,
      );
      unawaited(syncNow(pullUpdates: false));
    }
  }

  Future<void> addGroceryItem({
    required String name,
    required double quantity,
    required String unit,
    double? estimatedCostInr,
    String? sourceLabel,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final now = DateTime.now().toUtc();
    final item = GroceryItem(
      id: 'g_${now.microsecondsSinceEpoch}_${groceryItems.length}',
      name: clean,
      quantity: quantity,
      unit: unit,
      estimatedCostInr: estimatedCostInr,
      sourceLabel: sourceLabel,
      updatedAt: now,
    );
    groceryItems = [item, ...groceryItems];
    await _saveLocal();
    notifyListeners();

    final uid = user?.id ?? 0;
    if (uid > 0) {
      await _enqueueOutboxOp(
        userId: uid,
        domain: SyncDomain.grocery,
        action: 'upsert',
        clientId: item.id,
        payload: item.toServerSyncJson(),
        updatedAt: now,
      );
      unawaited(syncNow(pullUpdates: false));
    }
  }

  Future<int> addRecipeIngredientsToGrocery(
    GeneratedRecipe recipe, {
    bool missingOnly = true,
  }) async {
    final source = missingOnly && recipe.missingIngredients.isNotEmpty
        ? recipe.missingIngredients
        : recipe.ingredients;
    var added = 0;
    final addedItems = <GroceryItem>[];
    final next = [...groceryItems];
    final now = DateTime.now().toUtc();
    for (final ing in source) {
      final exists = next.any(
        (g) => g.name.toLowerCase() == ing.name.toLowerCase() && !g.purchased,
      );
      if (exists) continue;
      final item = GroceryItem(
        id: 'g_${now.microsecondsSinceEpoch}_$added',
        name: ing.name,
        quantity: ing.quantity,
        unit: ing.unit,
        sourceLabel: recipe.title,
        updatedAt: now,
      );
      next.insert(0, item);
      addedItems.add(item);
      added++;
    }
    groceryItems = next;
    await _saveLocal();
    notifyListeners();

    final uid = user?.id ?? 0;
    if (uid > 0 && addedItems.isNotEmpty) {
      for (final g in addedItems) {
        await _enqueueOutboxOp(
          userId: uid,
          domain: SyncDomain.grocery,
          action: 'upsert',
          clientId: g.id,
          payload: g.toServerSyncJson(),
          updatedAt: now,
        );
      }
      unawaited(syncNow(pullUpdates: false));
    }
    return added;
  }

  Future<void> toggleGroceryPurchased(String id) async {
    GroceryItem? updated;
    final now = DateTime.now().toUtc();
    groceryItems = groceryItems.map((g) {
      if (g.id != id) return g;
      updated = g.copyWith(purchased: !g.purchased, updatedAt: now);
      return updated!;
    }).toList();
    await _saveLocal();
    notifyListeners();

    final uid = user?.id ?? 0;
    if (uid > 0 && updated != null) {
      await _enqueueOutboxOp(
        userId: uid,
        domain: SyncDomain.grocery,
        action: 'upsert',
        clientId: updated!.id,
        payload: updated!.toServerSyncJson(),
        updatedAt: now,
      );
      unawaited(syncNow(pullUpdates: false));
    }
  }

  Future<void> removeGroceryItem(String id) async {
    final removed = groceryItems.where((g) => g.id == id).firstOrNull;
    groceryItems = groceryItems.where((g) => g.id != id).toList();
    await _saveLocal();
    notifyListeners();

    final uid = user?.id ?? 0;
    if (uid > 0 && removed != null) {
      final now = DateTime.now().toUtc();
      await _enqueueOutboxOp(
        userId: uid,
        domain: SyncDomain.grocery,
        action: 'delete',
        clientId: removed.id,
        payload: removed.copyWith(updatedAt: now).toServerSyncJson(deletedAt: now),
        updatedAt: now,
      );
      unawaited(syncNow(pullUpdates: false));
    }
  }

  Future<void> clearPurchasedGroceries() async {
    final purchased = groceryItems.where((g) => g.purchased).toList();
    groceryItems = groceryItems.where((g) => !g.purchased).toList();
    await _saveLocal();
    notifyListeners();

    final uid = user?.id ?? 0;
    if (uid > 0 && purchased.isNotEmpty) {
      final now = DateTime.now().toUtc();
      for (final g in purchased) {
        await _enqueueOutboxOp(
          userId: uid,
          domain: SyncDomain.grocery,
          action: 'delete',
          clientId: g.id,
          payload: g.copyWith(updatedAt: now).toServerSyncJson(deletedAt: now),
          updatedAt: now,
        );
      }
      unawaited(syncNow(pullUpdates: false));
    }
  }

  Future<void> setGroceryBudget(double inr) async {
    groceryBudgetInr = inr.clamp(100.0, 200000.0);
    await _saveLocal();
    notifyListeners();

    final uid = user?.id ?? 0;
    if (uid > 0) {
      final now = DateTime.now().toUtc();
      await _enqueueOutboxOp(
        userId: uid,
        domain: SyncDomain.kitchenSettings,
        action: 'upsert',
        clientId: 'kitchen_settings_active',
        payload: {
          'client_id': 'kitchen_settings_active',
          'grocery_budget_inr': groceryBudgetInr,
          'currency': 'INR',
          'updated_at': now.toIso8601String(),
        },
        updatedAt: now,
      );
      unawaited(syncNow(pullUpdates: false));
    }
  }

  Future<void> toggleDemoPremium(bool enabled) async {
    demoPremiumPreview = enabled;
    await _saveLocal();
    notifyListeners();
  }

  Future<void> addDemoFamilyMember({
    required String name,
    required String relation,
    required String dietaryPreference,
    required int calorieTarget,
    List<String> allergies = const [],
  }) async {
    familyMembers = [
      ...familyMembers,
      FamilyMemberDemo(
        id: 'fam_${DateTime.now().microsecondsSinceEpoch}',
        name: name.trim(),
        relation: relation.trim(),
        dietaryPreference: dietaryPreference,
        allergies: allergies,
        dailyCalorieTarget: calorieTarget,
      ),
    ];
    await _saveLocal();
    notifyListeners();
  }

  Future<void> removeDemoFamilyMember(String id) async {
    if (id == 'fam_1') return;
    familyMembers = familyMembers.where((m) => m.id != id).toList();
    await _saveLocal();
    notifyListeners();
  }

  // ---- Cloud Hydration & Merge Helpers ----

  SyncStateTarget _buildSyncTarget() => SyncStateTarget(
        isUserActive: (uid) => user?.id == uid,
        applyDiaryChanges: _applyDiaryChanges,
        applyWaterChanges: _applyWaterChanges,
        applyBodyweightChanges: _applyBodyweightChanges,
        applyMeasurementChanges: _applyMeasurementChanges,
        applyCustomMeasureChanges: _applyCustomMeasureChanges,
        applyWorkoutChanges: _applyWorkoutChanges,
        applyRoutineChanges: _applyRoutineChanges,
        applyCustomExerciseChanges: _applyCustomExerciseChanges,
        applyPersonalRecordChanges: _applyPersonalRecordChanges,
        applyPantryChanges: _applyPantryChanges,
        applyGroceryChanges: _applyGroceryChanges,
        applyRecipeChanges: _applyRecipeChanges,
        applyMealPlanChanges: _applyMealPlanChanges,
        applyProgressChanges: _applyProgressChanges,
        applyKitchenSettings: _applyKitchenSettings,
      );

  static void _applyListMerge<T>({
    required List<T> target,
    required List<T> updates,
    required String Function(T item) idOf,
    required bool Function(T item) isDeleted,
  }) {
    for (final item in updates) {
      final id = idOf(item);
      target.removeWhere((e) => idOf(e) == id);
      if (!isDeleted(item)) {
        target.add(item);
      }
    }
  }

  void _applyDiaryChanges(List<CloudMealEntry> items, Set<String> skipClientIds) {
    final actionable = items.where((i) => !skipClientIds.contains(i.clientId ?? 'cloud_me_${i.id}')).toList();
    if (actionable.isEmpty) return;
    fit.applyCloudHydration(() {
      for (final item in actionable) {
        final cid = item.clientId ?? 'cloud_me_${item.id}';
        fit.foodLog.removeWhere((e) => e.id == cid);
        if (item.deletedAt == null) {
          fit.foodLog.add(GymManeApiMappers.mealEntryToLocal(item));
        }
      }
      fit.foodLog.sort((a, b) => a.at.compareTo(b.at));
    });
  }

  void _applyWaterChanges(List<CloudWaterLog> items, Set<String> skipClientIds) {
    final actionable = items.where((i) => !skipClientIds.contains(i.clientId)).toList();
    if (actionable.isEmpty) return;
    fit.applyCloudHydration(() {
      for (final item in actionable) {
        final cid = item.clientId;
        final ms = item.loggedAt.toUtc().millisecondsSinceEpoch;
        fit.waterLog.removeWhere((s) =>
            GymManeApiMappers.waterSipClientId(s) == cid ||
            (s.at.toUtc().millisecondsSinceEpoch == ms && s.ml == item.amountMl));
        if (item.deletedAt == null) {
          fit.waterLog.add(GymManeApiMappers.waterLogToLocal(item));
        }
      }
      fit.waterLog.sort((a, b) => a.at.compareTo(b.at));
    });
  }

  void _applyBodyweightChanges(List<CloudBodyweightLog> items, Set<String> skipClientIds) {
    final actionable = items.where((i) => !skipClientIds.contains(i.clientId)).toList();
    if (actionable.isEmpty) return;
    fit.applyCloudHydration(() {
      for (final item in actionable) {
        final cid = item.clientId;
        final ms = item.loggedAt.toUtc().millisecondsSinceEpoch;
        fit.bodyweight.removeWhere((b) =>
            GymManeApiMappers.bodyweightClientId(b) == cid ||
            b.date.toUtc().millisecondsSinceEpoch == ms);
        if (item.deletedAt == null) {
          fit.bodyweight.add(GymManeApiMappers.bodyweightToLocal(item));
        }
      }
      fit.bodyweight.sort((a, b) => a.date.compareTo(b.date));
    });
  }

  void _applyMeasurementChanges(List<CloudBodyMeasurement> items, Set<String> skipClientIds) {
    final actionable = items.where((i) => !skipClientIds.contains(i.clientId)).toList();
    if (actionable.isEmpty) return;
    fit.applyCloudHydration(() {
      for (final item in actionable) {
        final cid = item.clientId;
        final ms = item.loggedAt.toUtc().millisecondsSinceEpoch;
        fit.measures.removeWhere((m) =>
            GymManeApiMappers.bodyMeasureClientId(m) == cid ||
            (m.key == item.metricKey && m.date.toUtc().millisecondsSinceEpoch == ms));
        if (item.deletedAt == null) {
          fit.measures.add(GymManeApiMappers.bodyMeasurementToLocal(item));
        }
      }
      fit.measures.sort((a, b) => a.date.compareTo(b.date));
    });
  }

  void _applyCustomMeasureChanges(List<CloudCustomMeasurementDef> items, Set<String> skipClientIds) {
    final actionable = items.where((i) => !skipClientIds.contains(i.clientId)).toList();
    if (actionable.isEmpty) return;
    fit.applyCloudHydration(() {
      for (final item in actionable) {
        fit.customMeasures.removeWhere((c) => c.id == item.clientId);
        if (item.deletedAt == null) {
          fit.customMeasures.add(GymManeApiMappers.customMeasureDefToLocal(item));
        }
      }
    });
  }

  void _applyWorkoutChanges(List<CloudWorkoutSession> items, Set<String> skipClientIds) {
    final actionable = items.where((i) => !skipClientIds.contains(i.clientId)).toList();
    if (actionable.isEmpty) return;
    fit.applyCloudHydration(() {
      for (final item in actionable) {
        final cid = item.clientId;
        final ms = item.startedAt.toUtc().millisecondsSinceEpoch;
        fit.sessions.removeWhere((s) =>
            GymManeApiMappers.workoutSessionClientId(s) == cid ||
            s.date.toUtc().millisecondsSinceEpoch == ms);
        if (item.deletedAt == null) {
          fit.sessions.add(GymManeApiMappers.workoutSessionToLocal(item));
        }
      }
      fit.sessions.sort((a, b) => b.date.compareTo(a.date));
    });
  }

  void _applyRoutineChanges(List<CloudWorkoutRoutine> items, Set<String> skipClientIds) {
    final actionable = items.where((i) => !skipClientIds.contains(i.clientId)).toList();
    if (actionable.isEmpty) return;
    fit.applyCloudHydration(() {
      for (final item in actionable) {
        fit.routines.removeWhere((r) => r.id == item.clientId);
        if (item.deletedAt == null) {
          fit.routines.add(GymManeApiMappers.routineToLocal(item));
        }
      }
    });
  }

  void _applyCustomExerciseChanges(List<CloudCustomExercise> items, Set<String> skipClientIds) {
    final actionable = items.where((i) => !skipClientIds.contains(i.clientId)).toList();
    if (actionable.isEmpty) return;
    fit.applyCloudHydration(() {
      for (final item in actionable) {
        fit.customExercises.removeWhere((e) => e.id == item.clientId);
        if (item.deletedAt == null) {
          fit.customExercises.add(GymManeApiMappers.customExerciseToLocal(item));
        }
      }
    });
  }

  void _applyPersonalRecordChanges(List<CloudPersonalRecord> items, Set<String> skipClientIds) {
    final actionable = items.where((i) => !skipClientIds.contains(i.clientId)).toList();
    if (actionable.isEmpty) return;
    final next = [...serverPersonalRecords];
    _applyListMerge<CloudPersonalRecord>(
      target: next,
      updates: actionable,
      idOf: (e) => e.clientId,
      isDeleted: (e) => e.deletedAt != null,
    );
    serverPersonalRecords = next;
  }

  void _mergeRemotePantry(List<PantryItem> remoteItems, {Set<String> skipClientIds = const {}}) {
    final actionable = remoteItems.where((i) => !skipClientIds.contains(i.id)).toList();
    if (actionable.isEmpty) return;
    final next = [...pantryItems];
    _applyListMerge<PantryItem>(
      target: next,
      updates: actionable,
      idOf: (e) => e.id,
      isDeleted: (e) => e.deletedAt != null,
    );
    pantryItems = next;
  }

  void _applyPantryChanges(List<PantryItem> items, Set<String> skipClientIds) {
    _mergeRemotePantry(items, skipClientIds: skipClientIds);
    unawaited(_saveLocal());
  }

  void _mergeRemoteGrocery(List<GroceryItem> remoteItems, {Set<String> skipClientIds = const {}}) {
    final actionable = remoteItems.where((i) => !skipClientIds.contains(i.id)).toList();
    if (actionable.isEmpty) return;
    final next = [...groceryItems];
    _applyListMerge<GroceryItem>(
      target: next,
      updates: actionable,
      idOf: (e) => e.id,
      isDeleted: (e) => e.deletedAt != null,
    );
    groceryItems = next;
  }

  void _applyGroceryChanges(List<GroceryItem> items, Set<String> skipClientIds) {
    _mergeRemoteGrocery(items, skipClientIds: skipClientIds);
    unawaited(_saveLocal());
  }

  void _applyRecipeChanges(List<GeneratedRecipe> items, Set<String> skipClientIds) {
    final actionable = items.where((i) {
      final cid = i.clientId ?? (i.savedId != null ? 'saved_${i.savedId}' : i.title);
      return !skipClientIds.contains(cid);
    }).toList();
    if (actionable.isEmpty) return;

    final next = [...savedRecipes];
    for (final item in actionable) {
      next.removeWhere((r) =>
          (item.clientId != null && r.clientId == item.clientId) ||
          (item.savedId != null && r.savedId == item.savedId));
      if (item.deletedAt == null) {
        next.insert(0, item);
      }
    }
    savedRecipes = next;
    unawaited(_saveLocal());
  }

  void _applyMealPlanChanges(List<CloudMealPlan> items, Set<String> skipClientIds) {
    final actionable = items
        .where((i) => !skipClientIds.contains(i.clientId) && i.planType == 'saved_meal')
        .toList();
    if (actionable.isEmpty) return;
    fit.applyCloudHydration(() {
      for (final item in actionable) {
        fit.mealPlans.removeWhere((m) => m.id == item.clientId);
        if (item.deletedAt == null) {
          fit.mealPlans.add(GymManeApiMappers.mealPlanToLocal(item));
        }
      }
    });
  }

  void _applyProgressChanges(List<CloudProgressRecord> items, Set<String> skipClientIds) {
    for (final item in items) {
      if (skipClientIds.contains(item.clientId)) continue;
      if (item.recordType == 'nutrition_goals' && item.deletedAt == null) {
        fit.applyCloudHydration(() {
          fit.nutritionGoals = NutritionGoals.fromJson(item.payload);
          fit.nutritionGoalsSet = true;
        });
      }
    }
  }

  void _applyKitchenSettings(CloudKitchenSettings settings) {
    serverKitchenSettings = settings;
    if (settings.groceryBudgetInr != null && settings.groceryBudgetInr! > 0) {
      groceryBudgetInr = settings.groceryBudgetInr!;
    }
    unawaited(_saveLocal());
  }
}
