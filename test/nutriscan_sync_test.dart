import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/models/nutrition.dart';
import 'package:gymmane/models/nutriscan_models.dart';
import 'package:gymmane/services/auth_storage.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/services/nutriscan_api.dart';
import 'package:gymmane/services/sync_outbox.dart';
import 'package:gymmane/services/sync_service.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/state/nutriscan_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String makeValidJwt({int sub = 101}) {
    final header = base64Url.encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})));
    final exp = DateTime.now().toUtc().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000;
    final payload = base64Url.encode(utf8.encode(jsonEncode({'sub': '$sub', 'exp': exp})));
    return '$header.$payload.sig';
  }

  Future<void> signInMockUser({
    required int userId,
    required String email,
    required String fullName,
    NutriHttpTransport? transport,
  }) async {
    nutri.api.testTransportOverride = transport ??
        (method, uri, headers, bodyJson, timeout) async {
          if (uri.path == '/api/v1/auth/login') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'access_token': makeValidJwt(sub: userId),
                'refresh_token': 'rt_$userId',
                'session_id': 'sid_$userId',
                'user': {'id': userId, 'email': email, 'full_name': fullName},
              }),
            );
          }
          if (uri.path == '/api/v1/auth/me') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({'id': userId, 'email': email, 'full_name': fullName}),
            );
          }
          if (uri.path == '/api/v1/users/profile') {
            return const NutriRawHttpResponse(statusCode: 404, body: '{"detail":"No profile"}');
          }
          if (uri.path == '/api/v1/kitchen/settings') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'user_id': userId,
                'grocery_budget_inr': 2500.0,
                'currency': 'INR',
                'total_estimated_cost_inr': 0.0,
                'purchased_cost_inr': 0.0,
              }),
            );
          }
          if (uri.path.endsWith('/sync') && method == 'GET') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'server_time': DateTime.now().toUtc().toIso8601String(),
                'next_since': DateTime.now().toUtc().toIso8601String(),
                'items': [],
                'total_matching': 0,
                'limit': 100,
                'offset': 0,
                'has_more': false,
              }),
            );
          }
          return NutriRawHttpResponse(statusCode: 200, body: jsonEncode({'items': [], 'conflicts': [], 'applied': []}));
        };
    await nutri.login(email: email, password: 'Password123!');
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AuthStorage.resetForTesting();
    Store.instance.resetPrefsForTesting();
    await Store.instance.init();
    fit.resetAllData();
    fit.onboarded = true;
    nutri.api.testTransportOverride = null;
    await nutri.logout();
  });

  tearDown(() async {
    nutri.api.testTransportOverride = null;
    await nutri.logout();
    AuthStorage.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('nutriscan/auth_storage'), null);
  });

  group('Work Unit 5: Per-user isolation, outbox, sync engine & lifecycle', () {
    test('1 & 13. User A vs User B isolation, logout & account switch isolate caches & outbox', () async {
      await signInMockUser(userId: 101, email: 'a@nutriscan.app', fullName: 'User A');
      fit.logQuick('User A Oats', const Macros(kcal: 350, protein: 12), meal: Meal.breakfast);
      await nutri.addPantryItem(name: 'User A Dal', quantity: 500, unit: 'g');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(fit.foodLog.any((e) => e.name == 'User A Oats'), isTrue);
      expect(nutri.pantryItems.any((p) => p.name == 'User A Dal'), isTrue);

      // Logout clears private in-memory data and returns FitState to empty guest namespace
      await nutri.logout();
      expect(nutri.isAuthenticated, isFalse);
      expect(fit.foodLog.where((e) => e.name == 'User A Oats'), isEmpty);
      expect(nutri.pantryItems, isEmpty);

      // Sign in as User B (offline/empty remote): must NEVER see User A data or push User A outbox
      await nutri.outbox.enqueue(
        userId: 101,
        domain: SyncDomain.pantry,
        action: 'upsert',
        clientId: 'a_secret_item',
        payload: {'client_id': 'a_secret_item', 'name': 'Secret A'},
      );
      final userBPushedPaths = <String>[];
      await signInMockUser(
        userId: 202,
        email: 'b@nutriscan.app',
        fullName: 'User B',
        transport: (method, uri, headers, bodyJson, timeout) async {
          if (method == 'POST' && uri.path.endsWith('/sync')) {
            userBPushedPaths.add('${uri.path}:$bodyJson');
          }
          if (uri.path == '/api/v1/auth/login') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'access_token': makeValidJwt(sub: 202),
                'refresh_token': 'rt_202',
                'session_id': 'sid_202',
                'user': {'id': 202, 'email': 'b@nutriscan.app', 'full_name': 'User B'},
              }),
            );
          }
          if (uri.path == '/api/v1/auth/me') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({'id': 202, 'email': 'b@nutriscan.app', 'full_name': 'User B'}),
            );
          }
          if (uri.path == '/api/v1/kitchen/settings') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({'user_id': 202, 'grocery_budget_inr': 3000.0, 'currency': 'INR', 'total_estimated_cost_inr': 0.0, 'purchased_cost_inr': 0.0}),
            );
          }
          if (uri.path.endsWith('/sync') && method == 'GET') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'server_time': DateTime.now().toUtc().toIso8601String(),
                'next_since': DateTime.now().toUtc().toIso8601String(),
                'items': [],
                'total_matching': 0,
                'limit': 100,
                'offset': 0,
                'has_more': false,
              }),
            );
          }
          return NutriRawHttpResponse(statusCode: 200, body: jsonEncode({'items': []}));
        },
      );

      expect(fit.foodLog.where((e) => e.name == 'User A Oats'), isEmpty);
      expect(nutri.pantryItems.where((p) => p.name == 'User A Dal'), isEmpty);
      expect(userBPushedPaths.any((s) => s.contains('a_secret_item')), isFalse);
      // User A's outbox item must still be safely isolated under 101
      expect((await nutri.outbox.loadForUser(101)).any((o) => o.clientId == 'a_secret_item'), isTrue);

      // Delete User B account wipes B's local store, outbox and metadata cleanly
      await nutri.deleteAccount(password: 'Password123!', confirmation: 'DELETE');
      expect(nutri.isAuthenticated, isFalse);
      expect(await nutri.outbox.loadForUser(202), isEmpty);

      // Switching back to User A restores User A's local store cleanly
      await signInMockUser(userId: 101, email: 'a@nutriscan.app', fullName: 'User A');
      expect(fit.foodLog.any((e) => e.name == 'User A Oats'), isTrue);
      expect(nutri.pantryItems.any((p) => p.name == 'User A Dal'), isTrue);
    });

    test('2 & 14. Guest vs authenticated data & explicit non-silent duplicate-safe migration', () async {
      // Guest logs food, water, bodyweight, pantry, grocery & recipe offline
      fit.logQuick('Guest Idli', const Macros(kcal: 180, protein: 6), meal: Meal.breakfast);
      fit.addWater(300);
      fit.addBodyweight(71.5);
      fit.persistNow();
      await nutri.addPantryItem(name: 'Guest Ragi', quantity: 500, unit: 'g');
      await nutri.addGroceryItem(name: 'Guest Ghee', quantity: 1, unit: 'jar', estimatedCostInr: 450);

      expect(nutri.isAuthenticated, isFalse);
      expect((await nutri.outbox.loadForUser(101)), isEmpty);

      // Sign in as User 101: must NOT silently auto-merge guest data
      await signInMockUser(userId: 101, email: 'a@nutriscan.app', fullName: 'User A');
      expect(nutri.hasMigratableGuestData, isTrue);
      expect(fit.foodLog.where((e) => e.name == 'Guest Idli'), isEmpty);
      expect(nutri.pantryItems.where((p) => p.name == 'Guest Ragi'), isEmpty);

      // Explicit user migration moves records once and avoids duplicates on repeat calls
      final imported = await nutri.migrateGuestDataToCurrentAccount();
      expect(imported, 5);
      expect(fit.foodLog.any((e) => e.name == 'Guest Idli'), isTrue);
      expect(fit.waterLog.any((w) => w.ml == 300), isTrue);
      expect(fit.bodyweight.any((b) => (b.kg - 71.5).abs() < 0.01), isTrue);
      expect(nutri.pantryItems.any((p) => p.name == 'Guest Ragi'), isTrue);
      expect(nutri.groceryItems.any((g) => g.name == 'Guest Ghee'), isTrue);
      expect(nutri.hasMigratableGuestData, isFalse);

      final secondRun = await nutri.migrateGuestDataToCurrentAccount();
      expect(secondRun, 0);
    });

    test('3. App restart preserves scoped local store, pending outbox & replays when online', () async {
      final keystoreMem = <String, String>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('nutriscan/auth_storage'), (call) async {
        final args = (call.arguments as Map?)?.cast<String, dynamic>() ?? const {};
        final k = args['key'] as String?;
        switch (call.method) {
          case 'write':
            if (k != null) {
              final v = args['value'] as String?;
              if (v == null) {
                keystoreMem.remove(k);
              } else {
                keystoreMem[k] = v;
              }
            }
            return null;
          case 'read':
            return k == null ? null : keystoreMem[k];
          case 'delete':
            if (k != null) keystoreMem.remove(k);
            return null;
          default:
            return null;
        }
      });

      await signInMockUser(userId: 304, email: 'd@nutriscan.app', fullName: 'User D');
      nutri.api.testTransportOverride = (m, u, h, b, t) async => throw const SocketException('Offline');

      await nutri.logScannedFood(
        item: ScannedFoodItem(
          foodName: 'Survived Restart Meal',
          estimatedServingLabel: '1 plate',
          estimatedGrams: 200,
          calories: 400,
          proteinG: 20,
        ),
        meal: Meal.lunch,
      );
      fit.persistNow();
      expect(nutri.pendingSyncCount, 1);

      // Cold restart: reload AuthStorage cache, Store, FitState and NutriState without network
      AuthStorage.resetForTesting();
      Store.instance.resetPrefsForTesting();
      Store.instance.setScope(304);
      await Store.instance.init();
      fit.resetInMemoryState(clearMediaFiles: false, persistReset: false, notify: false);
      fit.loadFromStore();
      await nutri.init(pingRemote: false);

      expect(nutri.user?.id, 304);
      expect(fit.foodLog.any((e) => e.name.contains('Survived Restart Meal')), isTrue);
      expect(nutri.pendingSyncCount, 1);

      // Network returns -> resume sync drains outbox!
      var diarySynced = false;
      nutri.api.testTransportOverride = (method, uri, headers, bodyJson, timeout) async {
        if (uri.path == '/api/v1/diary/sync' && method == 'POST') {
          diarySynced = true;
          final body = jsonDecode(bodyJson!) as Map<String, dynamic>;
          final items = body['items'] as List;
          return NutriRawHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'applied': [
                for (final item in items)
                  {
                    ...(item as Map<String, dynamic>),
                    'id': 900,
                    'user_id': 304,
                    'food_name': item['food_name'] ?? 'Meal',
                    'created_at': '2026-12-18T10:00:00Z',
                  },
              ],
              'conflicts': [],
            }),
          );
        }
        if (uri.path == '/api/v1/kitchen/settings') {
          return NutriRawHttpResponse(
            statusCode: 200,
            body: jsonEncode({'user_id': 304, 'grocery_budget_inr': 2500.0, 'currency': 'INR', 'total_estimated_cost_inr': 0.0, 'purchased_cost_inr': 0.0}),
          );
        }
        return NutriRawHttpResponse(
          statusCode: 200,
          body: jsonEncode({
            'server_time': DateTime.now().toUtc().toIso8601String(),
            'next_since': DateTime.now().toUtc().toIso8601String(),
            'items': [],
            'total_matching': 0,
            'limit': 100,
            'offset': 0,
            'has_more': false,
          }),
        );
      };

      await nutri.onAppResumed();
      expect(diarySynced, isTrue);
      expect(nutri.pendingSyncCount, 0);
    });

    test('4 & 5. Queue coalescing, dependency push order, secret stripping, and idempotent client_id replay', () async {
      final outbox = SyncOutbox();
      // Secret stripping guard
      final sanitized = SyncOutbox.sanitizePayload({
        'client_id': 'c1',
        'name': 'Meal',
        'password': 'leaked',
        'access_token': 'jwt_secret',
        'nested': {'refresh_token': 'rt_secret', 'ok': 1},
      });
      expect(sanitized.containsKey('password'), isFalse);
      expect(sanitized.containsKey('access_token'), isFalse);
      expect((sanitized['nested'] as Map).containsKey('refresh_token'), isFalse);
      expect((sanitized['nested'] as Map)['ok'], 1);

      // Coalesce create + update + delete on same (domain, clientId)
      await outbox.enqueue(
        userId: 500,
        domain: SyncDomain.pantry,
        action: 'upsert',
        clientId: 'p_1',
        payload: {'client_id': 'p_1', 'name': 'Oats', 'quantity': 200},
      );
      await outbox.enqueue(
        userId: 500,
        domain: SyncDomain.pantry,
        action: 'upsert',
        clientId: 'p_1',
        payload: {'client_id': 'p_1', 'name': 'Oats', 'quantity': 500},
      );
      await outbox.enqueue(
        userId: 500,
        domain: SyncDomain.workout,
        action: 'upsert',
        clientId: 'ws_1',
        payload: {'client_id': 'ws_1', 'name': 'Push Day', 'started_at': '2026-12-18T08:00:00Z', 'date': '2026-12-18', 'duration_sec': 1800, 'exercises': []},
      );
      await outbox.enqueue(
        userId: 500,
        domain: SyncDomain.customExercise,
        action: 'upsert',
        clientId: 'cx_1',
        payload: {'client_id': 'cx_1', 'name': 'Custom Fly', 'primary_muscle': 'chest'},
      );
      final ops = await outbox.loadForUser(500);
      expect(ops.where((o) => o.clientId == 'p_1').length, 1);
      expect(ops.firstWhere((o) => o.clientId == 'p_1').payload['quantity'], 500);

      // Dependency order: customExercise must push BEFORE workout!
      await AuthStorage.instance.setToken(makeValidJwt(sub: 500));
      final pushOrder = <String>[];
      final seenClientIds = <String>{};
      var failSecondDomainOnce = true;

      final api = NutriScanApi(
        transport: (method, uri, headers, bodyJson, timeout) async {
          if (method == 'POST' && uri.path.endsWith('/sync')) {
            pushOrder.add(uri.path);
            final body = jsonDecode(bodyJson!) as Map<String, dynamic>;
            final items = (body['items'] as List).cast<Map<String, dynamic>>();
            if (uri.path == '/api/v1/workouts/sessions/sync' && failSecondDomainOnce) {
              failSecondDomainOnce = false;
              return const NutriRawHttpResponse(statusCode: 503, body: '{"detail":"Temp busy"}');
            }
            for (final it in items) {
              seenClientIds.add(it['client_id'] as String);
            }
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'applied': [
                  for (final it in items)
                    {
                      ...it,
                      'id': 1,
                      'user_id': 500,
                      'created_at': '2026-12-18T08:00:00Z',
                      'updated_at': '2026-12-18T08:00:00Z',
                    }
                ],
                'conflicts': [],
              }),
            );
          }
          return const NutriRawHttpResponse(statusCode: 200, body: '{}');
        },
      );

      final service = SyncService(
        api: api,
        outbox: outbox,
        target: SyncStateTarget(
          isUserActive: (uid) => uid == 500,
          applyDiaryChanges: (_, _) {},
          applyWaterChanges: (_, _) {},
          applyBodyweightChanges: (_, _) {},
          applyMeasurementChanges: (_, _) {},
          applyCustomMeasureChanges: (_, _) {},
          applyWorkoutChanges: (_, _) {},
          applyRoutineChanges: (_, _) {},
          applyCustomExerciseChanges: (_, _) {},
          applyPersonalRecordChanges: (_, _) {},
          applyPantryChanges: (_, _) {},
          applyGroceryChanges: (_, _) {},
          applyRecipeChanges: (_, _) {},
          applyMealPlanChanges: (_, _) {},
          applyProgressChanges: (_, _) {},
          applyKitchenSettings: (_) {},
        ),
      );

      // Run 1: customExercise succeeds & clears; workout hits 503; independent pantry pushes cleanly
      final res1 = await service.synchronize(500, pullUpdates: false);
      expect(res1.pushedCount, 2);
      expect(res1.failedCount, 1);
      expect(pushOrder.first, '/api/v1/workouts/exercises/custom/sync');

      // Run 2 after retry reset: customExercise is NOT duplicated, workout flushes cleanly
      await outbox.resetRetriesForUser(500);
      final res2 = await service.synchronize(500, pullUpdates: false);
      expect(res2.ok, isTrue);
      expect(res2.pushedCount, 1);
      expect(seenClientIds, {'cx_1', 'ws_1', 'p_1'});
      expect(await outbox.loadForUser(500), isEmpty);
    });

    test('6. Exponential backoff & 429 Retry-After respected by outbox', () async {
      final outbox = SyncOutbox();
      final op = await outbox.enqueue(
        userId: 600,
        domain: SyncDomain.water,
        action: 'upsert',
        clientId: 'w_1',
        payload: {'client_id': 'w_1', 'amount_ml': 250, 'logged_at': '2026-12-18T08:00:00Z', 'date': '2026-12-18'},
      );
      await outbox.markFailed(
        userId: 600,
        opIds: [op!.id],
        error: 'Rate limited',
        retryAfterSeconds: 30,
      );
      final loaded = (await outbox.loadForUser(600)).single;
      expect(loaded.retryCount, 1);
      expect(loaded.isDue(DateTime.now().toUtc()), isFalse);
      expect(loaded.isDue(DateTime.now().toUtc().add(const Duration(seconds: 35))), isTrue);

      await outbox.resetRetriesForUser(600);
      final afterReset = (await outbox.loadForUser(600)).single;
      expect(afterReset.isDue(DateTime.now().toUtc()), isTrue);
    });

    test('7, 8 & 10. Multi-device sync, paginated pull, delta cursor & tombstone propagation', () async {
      final serverTime1 = '2026-12-18T10:00:00Z';
      final serverTime2 = '2026-12-18T11:00:00Z';
      var deltaPhase = 1;
      final diarySinceQueries = <String?>[];

      await signInMockUser(
        userId: 707,
        email: 'multi@nutriscan.app',
        fullName: 'Device B',
        transport: (method, uri, headers, bodyJson, timeout) async {
          if (uri.path == '/api/v1/auth/login') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'access_token': makeValidJwt(sub: 707),
                'refresh_token': 'rt_707',
                'session_id': 'sid_707',
                'user': {'id': 707, 'email': 'multi@nutriscan.app', 'full_name': 'Device B'},
              }),
            );
          }
          if (uri.path == '/api/v1/auth/me') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({'id': 707, 'email': 'multi@nutriscan.app', 'full_name': 'Device B'}),
            );
          }
          if (uri.path == '/api/v1/kitchen/settings') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'user_id': 707,
                'grocery_budget_inr': 4200.0,
                'currency': 'INR',
                'total_estimated_cost_inr': 200.0,
                'purchased_cost_inr': 0.0,
              }),
            );
          }
          if (uri.path == '/api/v1/diary/changes' && method == 'GET') {
            diarySinceQueries.add(uri.queryParameters['since']);
            final offset = int.tryParse(uri.queryParameters['offset'] ?? '0') ?? 0;
            if (deltaPhase == 1) {
              if (offset == 0) {
                return NutriRawHttpResponse(
                  statusCode: 200,
                  body: jsonEncode({
                    'server_time': serverTime1,
                    'next_since': serverTime1,
                    'total_matching': 2,
                    'limit': 1,
                    'offset': 0,
                    'has_more': true,
                    'items': [
                      {
                        'id': 1,
                        'user_id': 707,
                        'client_id': 'dev_a_meal_1',
                        'entry_source': 'custom',
                        'date': '2026-12-18',
                        'meal_type': 'lunch',
                        'food_name': 'Device A Rajma Chawal',
                        'portion_unit': 'bowl',
                        'portion_quantity': 1.0,
                        'gram_weight_consumed': 300.0,
                        'calories': 520.0,
                        'protein': 18.0,
                        'carbs': 82.0,
                        'fat': 12.0,
                        'logged_at': '2026-12-18T07:30:00Z',
                        'created_at': '2026-12-18T07:30:00Z',
                        'updated_at': serverTime1,
                      }
                    ],
                  }),
                );
              }
              return NutriRawHttpResponse(
                statusCode: 200,
                body: jsonEncode({
                  'server_time': serverTime1,
                  'next_since': serverTime1,
                  'total_matching': 2,
                  'limit': 1,
                  'offset': 1,
                  'has_more': false,
                  'items': [
                    {
                      'id': 2,
                      'user_id': 707,
                      'client_id': 'dev_a_meal_2',
                      'entry_source': 'custom',
                      'date': '2026-12-18',
                      'meal_type': 'snack',
                      'food_name': 'Device A Chana',
                      'portion_unit': 'cup',
                      'portion_quantity': 1.0,
                      'gram_weight_consumed': 80.0,
                      'calories': 190.0,
                      'protein': 10.0,
                      'carbs': 28.0,
                      'fat': 4.0,
                      'logged_at': '2026-12-18T09:00:00Z',
                      'created_at': '2026-12-18T09:00:00Z',
                      'updated_at': serverTime1,
                    }
                  ],
                }),
              );
            }
            // Delta phase 2: Device A deleted dev_a_meal_1 via tombstone!
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'server_time': serverTime2,
                'next_since': serverTime2,
                'total_matching': 1,
                'limit': 100,
                'offset': 0,
                'has_more': false,
                'items': [
                  {
                    'id': 1,
                    'user_id': 707,
                    'client_id': 'dev_a_meal_1',
                    'entry_source': 'custom',
                    'date': '2026-12-18',
                    'meal_type': 'lunch',
                    'food_name': 'Device A Rajma Chawal',
                    'portion_unit': 'bowl',
                    'portion_quantity': 1.0,
                    'gram_weight_consumed': 300.0,
                    'calories': 520.0,
                    'protein': 18.0,
                    'carbs': 82.0,
                    'fat': 12.0,
                    'logged_at': '2026-12-18T07:30:00Z',
                    'created_at': '2026-12-18T07:30:00Z',
                    'updated_at': serverTime2,
                    'deleted_at': serverTime2,
                  }
                ],
              }),
            );
          }
          if (uri.path == '/api/v1/workouts/sessions/changes' && method == 'GET') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'server_time': serverTime1,
                'next_since': serverTime1,
                'has_more': false,
                'items': deltaPhase == 1
                    ? [
                        {
                          'id': 50,
                          'user_id': 707,
                          'client_id': 'dev_a_ws_1',
                          'name': 'Device A Push',
                          'started_at': '2026-12-18T06:00:00Z',
                          'date': '2026-12-18',
                          'duration_sec': 2400,
                          'is_deload': false,
                          'total_volume_kg': 1200.0,
                          'total_sets': 1,
                          'exercises': [
                            {
                              'exercise_key': 'bench',
                              'exercise_name': 'Bench Press',
                              'primary_muscle': 'chest',
                              'sets': [
                                {'reps': 8, 'weight_kg': 100.0, 'set_kind': 'normal'}
                              ]
                            }
                          ],
                          'created_at': serverTime1,
                          'updated_at': serverTime1,
                        }
                      ]
                    : [],
              }),
            );
          }
          return NutriRawHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'server_time': serverTime1,
              'next_since': serverTime1,
              'items': [],
              'total_matching': 0,
              'limit': 100,
              'offset': 0,
              'has_more': false,
            }),
          );
        },
      );

      // Page 1 + Page 2 paginated pull populated both meals and workout session + INR budget
      expect(fit.foodLog.any((e) => e.id == 'dev_a_meal_1'), isTrue);
      expect(fit.foodLog.any((e) => e.id == 'dev_a_meal_2'), isTrue);
      expect(fit.sessions.any((s) => s.name == 'Device A Push'), isTrue);
      expect(nutri.groceryBudgetInr, 4200.0);

      // Phase 2 delta sync sends stored next_since cursor and applies tombstone deletion
      deltaPhase = 2;
      final res2 = await nutri.syncNow(pullUpdates: true);
      expect(res2.ok, isTrue);
      expect(diarySinceQueries.last, isNotNull);
      expect(fit.foodLog.any((e) => e.id == 'dev_a_meal_1'), isFalse);
      expect(fit.foodLog.any((e) => e.id == 'dev_a_meal_2'), isTrue);
    });

    test('9. server_newer conflict resolution hydrates newer server record cleanly', () async {
      await signInMockUser(userId: 808, email: 'lww@nutriscan.app', fullName: 'LWW User');
      nutri.api.testTransportOverride = (method, uri, headers, bodyJson, timeout) async {
        if (uri.path == '/api/v1/kitchen/pantry/sync' && method == 'POST') {
          return NutriRawHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'applied': [],
              'conflicts': [
                {
                  'client_id': 'p_lww_1',
                  'reason': 'server_newer',
                  'client_updated_at': '2026-12-18T08:00:00Z',
                  'server_updated_at': '2026-12-18T12:00:00Z',
                  'server_record': {
                    'id': 9,
                    'user_id': 808,
                    'client_id': 'p_lww_1',
                    'name': 'Fresh Server Paneer',
                    'quantity': 900.0,
                    'unit': 'g',
                    'category': 'Dairy',
                    'low_stock_threshold': 100.0,
                    'updated_at': '2026-12-18T12:00:00Z',
                  },
                }
              ],
            }),
          );
        }
        return const NutriRawHttpResponse(statusCode: 200, body: '{}');
      };

      await nutri.outbox.enqueue(
        userId: 808,
        domain: SyncDomain.pantry,
        action: 'upsert',
        clientId: 'p_lww_1',
        payload: {'client_id': 'p_lww_1', 'name': 'Stale Local Paneer', 'quantity': 100.0, 'unit': 'g'},
      );
      final res = await nutri.syncNow(pullUpdates: false);
      expect(res.ok, isTrue);
      expect(res.conflictCount, 1);
      expect(nutri.pantryItems.single.name, 'Fresh Server Paneer');
      expect(nutri.pantryItems.single.quantity, 900.0);
      expect(nutri.pendingSyncCount, 0);
    });

    test('11 & 12. Interrupted sync & 401 token expiry preserve un-synced outbox cleanly', () async {
      await AuthStorage.instance.setToken(makeValidJwt(sub: 909));
      await AuthStorage.instance.setUserId(909);
      await AuthStorage.instance.setEmail('exp@nutriscan.app');
      nutri.user = const NutriUser(id: 909, email: 'exp@nutriscan.app', fullName: 'Exp');

      await nutri.outbox.enqueue(
        userId: 909,
        domain: SyncDomain.diary,
        action: 'upsert',
        clientId: 'keep_me_safe',
        payload: {
          'client_id': 'keep_me_safe',
          'entry_source': 'custom',
          'meal_type': 'snack',
          'food_name': 'Pre-Expiry Lassi',
          'date': '2026-12-18',
          'calories': 150.0,
        },
      );

      nutri.api.testTransportOverride = (method, uri, headers, bodyJson, timeout) async {
        return const NutriRawHttpResponse(statusCode: 401, body: '{"detail":"Token revoked"}');
      };

      final res = await nutri.syncNow(pullUpdates: true);
      expect(res.authExpired, isTrue);
      // Outbox item must remain safely persisted for re-login, even across logout!
      await nutri.logout();
      final kept = await nutri.outbox.loadForUser(909);
      expect(kept.any((o) => o.clientId == 'keep_me_safe'), isTrue);

      // Interrupted sync via mid-sync user switch aborts cleanly without advancing cursor
      var activeUid = 910;
      await AuthStorage.instance.setToken(makeValidJwt(sub: 910));
      final metaBefore = await nutri.syncService.loadMetadata(910);
      final interruptService = SyncService(
        api: NutriScanApi(
          transport: (method, uri, headers, bodyJson, timeout) async {
            if (uri.path == '/api/v1/diary/changes' && method == 'GET') {
              activeUid = 999; // Simulate user switch while pull page is in flight!
              return NutriRawHttpResponse(
                statusCode: 200,
                body: jsonEncode({
                  'server_time': '2026-12-18T15:00:00Z',
                  'next_since': '2026-12-18T15:00:00Z',
                  'items': [
                    {
                      'id': 88,
                      'user_id': 910,
                      'client_id': 'should_not_apply',
                      'entry_source': 'custom',
                      'date': '2026-12-18',
                      'meal_type': 'lunch',
                      'food_name': 'Leaked Meal',
                      'calories': 300.0,
                      'protein': 10.0,
                      'carbs': 40.0,
                      'fat': 10.0,
                      'gram_weight_consumed': 100.0,
                      'portion_quantity': 1.0,
                      'portion_unit': 'serving',
                      'logged_at': '2026-12-18T10:00:00Z',
                      'created_at': '2026-12-18T10:00:00Z',
                      'updated_at': '2026-12-18T10:00:00Z',
                    }
                  ],
                  'has_more': true,
                }),
              );
            }
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({'items': [], 'has_more': false, 'server_time': '2026-12-18T15:00:00Z', 'next_since': '2026-12-18T15:00:00Z'}),
            );
          },
        ),
        outbox: nutri.outbox,
        target: SyncStateTarget(
          isUserActive: (uid) => activeUid == uid,
          applyDiaryChanges: (_, _) => fail('Should not apply diary changes after user switch'),
          applyWaterChanges: (_, _) {},
          applyBodyweightChanges: (_, _) {},
          applyMeasurementChanges: (_, _) {},
          applyCustomMeasureChanges: (_, _) {},
          applyWorkoutChanges: (_, _) {},
          applyRoutineChanges: (_, _) {},
          applyCustomExerciseChanges: (_, _) {},
          applyPersonalRecordChanges: (_, _) {},
          applyPantryChanges: (_, _) {},
          applyGroceryChanges: (_, _) {},
          applyRecipeChanges: (_, _) {},
          applyMealPlanChanges: (_, _) {},
          applyProgressChanges: (_, _) {},
          applyKitchenSettings: (_) {},
        ),
      );
      final interruptRes = await interruptService.synchronize(910, pullUpdates: true);
      expect(interruptRes.abortedByUserSwitch, isTrue);
      final metaAfter = await nutri.syncService.loadMetadata(910);
      expect(metaAfter.cursors['diary'], metaBefore.cursors['diary']);
    });

    test('15. Large batch (>50 items) chunking & single poisoned 422 isolation', () async {
      await signInMockUser(userId: 950, email: 'batch@nutriscan.app', fullName: 'Batch');
      final batchSizesSeen = <int>[];

      nutri.api.testTransportOverride = (method, uri, headers, bodyJson, timeout) async {
        if (uri.path == '/api/v1/diary/sync' && method == 'POST') {
          final body = jsonDecode(bodyJson!) as Map<String, dynamic>;
          final items = (body['items'] as List).cast<Map<String, dynamic>>();
          batchSizesSeen.add(items.length);
          if (items.any((e) => e['client_id'] == 'poison_item')) {
            return const NutriRawHttpResponse(
              statusCode: 422,
              body: '{"detail":"Invalid calorie count"}',
            );
          }
          return NutriRawHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'applied': [
                for (final item in items)
                  {
                    ...item,
                    'id': 1,
                    'user_id': 950,
                    'created_at': '2026-12-18T08:00:00Z',
                    'updated_at': '2026-12-18T08:00:00Z',
                  }
              ],
              'conflicts': [],
            }),
          );
        }
        return const NutriRawHttpResponse(statusCode: 200, body: '{}');
      };

      for (var i = 0; i < 65; i++) {
        await nutri.outbox.enqueue(
          userId: 950,
          domain: SyncDomain.diary,
          action: 'upsert',
          clientId: i == 5 ? 'poison_item' : 'bulk_$i',
          payload: {
            'client_id': i == 5 ? 'poison_item' : 'bulk_$i',
            'entry_source': 'custom',
            'meal_type': 'lunch',
            'food_name': 'Item $i',
            'date': '2026-12-18',
            'calories': 100.0,
          },
        );
      }

      final res = await nutri.syncNow(pullUpdates: false);
      expect(res.pushedCount, 64);
      expect(res.permanentFailureCount, 1);
      expect(batchSizesSeen.where((s) => s == 50).length, 1);
      expect(nutri.hasPermanentSyncFailures, isTrue);

      await nutri.discardPermanentFailures();
      expect(nutri.hasPermanentSyncFailures, isFalse);
      expect(await nutri.outbox.loadForUser(950), isEmpty);
    });
  });
}
