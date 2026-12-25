import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/models/exercise.dart';
import 'package:gymmane/models/measure.dart';
import 'package:gymmane/models/nutrition.dart';
import 'package:gymmane/models/nutriscan_cloud_models.dart';
import 'package:gymmane/models/nutriscan_models.dart';
import 'package:gymmane/models/route_track.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/auth_storage.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/services/nutriscan_api.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/state/nutriscan_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String makeValidJwt({int sub = 7}) {
    final header = base64Url.encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})));
    final exp = DateTime.now().toUtc().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
    final payload = base64Url.encode(utf8.encode(jsonEncode({'sub': '$sub', 'exp': exp})));
    return '$header.$payload.sig';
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

  tearDown(() {
    nutri.api.testTransportOverride = null;
    AuthStorage.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('nutriscan/auth_storage'), null);
  });

  group('Contract mappers & profile/recipe fixes', () {
    test('Profile enum, meal type, budget tier, and adult age validations match backend', () {
      expect(NutriContractMappers.normalizeMealType('snacks'), 'snack');
      expect(NutriContractMappers.normalizeMealType('SNACK'), 'snack');
      expect(NutriContractMappers.normalizeDietPreference('non_veg'), 'omnivore');
      expect(NutriContractMappers.normalizeDietPreference('eggetarian'), 'eggitarian');
      expect(NutriContractMappers.normalizeFitnessGoal('lose_weight'), 'weight_loss');
      expect(NutriContractMappers.normalizeFitnessGoal('maintain_weight'), 'maintenance');
      expect(NutriContractMappers.normalizeFitnessGoal('athletic_performance'), 'healthy_lifestyle');

      expect(NutriContractMappers.budgetTierFromInr('120'), 'budget');
      expect(NutriContractMappers.budgetTierFromInr('250'), 'moderate');
      expect(NutriContractMappers.budgetTierFromInr('650'), 'flexible');

      expect(NutriContractMappers.validateAdultAge(17), isNotNull);
      expect(NutriContractMappers.validateAdultAge(121), isNotNull);
      expect(NutriContractMappers.validateAdultAge(18), isNull);
      expect(NutriContractMappers.validateAdultAge(120), isNull);
    });

    test('saveProfile sends normalized backend enums and rejects under-18 cleanly', () async {
      await AuthStorage.instance.setToken(makeValidJwt());
      Map<String, dynamic>? captured;
      final api = NutriScanApi(
        transport: (method, uri, headers, bodyJson, timeout) async {
          captured = jsonDecode(bodyJson!) as Map<String, dynamic>;
          return NutriRawHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'id': 1,
              'user_id': 7,
              'age': 26,
              'height_cm': 176.0,
              'weight_kg': 72.0,
              'gender': 'male',
              'dietary_preference': 'omnivore',
              'activity_level': 'moderately_active',
              'fitness_goal': 'weight_loss',
              'allergies': ['peanut'],
              'health_conditions': [],
              'health_data_consent': true,
              'estimated_daily_calories': 2100,
            }),
          );
        },
      );

      await expectLater(
        () => api.saveProfile(
          age: 16,
          heightCm: 170,
          weightKg: 65,
          gender: 'male',
          dietaryPreference: 'non_veg',
          activityLevel: 'moderately_active',
          fitnessGoal: 'lose_weight',
          allergies: const [],
          healthDataConsent: true,
        ),
        throwsA(isA<NutriApiException>().having((e) => e.statusCode, 'statusCode', 422)),
      );

      final profile = await api.saveProfile(
        age: 26,
        heightCm: 176.0,
        weightKg: 72.0,
        gender: 'male',
        dietaryPreference: 'non_veg',
        activityLevel: 'moderately_active',
        fitnessGoal: 'lose_weight',
        allergies: const ['peanut'],
        healthDataConsent: true,
      );

      expect(captured!['dietary_preference'], 'omnivore');
      expect(captured!['fitness_goal'], 'weight_loss');
      expect(captured!['age'], 26);
      expect(profile.dietaryPreference, 'omnivore');
      expect(profile.fitnessGoal, 'weight_loss');
      expect(profile.estimatedDailyCalories, 2100);
    });

    test('generateRecipe sends exact backend schema field names', () async {
      await AuthStorage.instance.setToken(makeValidJwt());
      Map<String, dynamic>? captured;
      final api = NutriScanApi(
        transport: (method, uri, headers, bodyJson, timeout) async {
          captured = jsonDecode(bodyJson!) as Map<String, dynamic>;
          return NutriRawHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'recipe_id': 'uuid-123',
              'title': 'Palak Paneer',
              'description': 'High protein curry',
              'servings': 2,
              'prep_time_minutes': 10,
              'cook_time_minutes': 15,
              'ingredients': [
                {
                  'name': 'Paneer',
                  'quantity': 200,
                  'unit': 'g',
                  'gram_weight': 200,
                  'preparation_state': 'raw',
                  'is_available': true,
                  'is_pantry_staple': false,
                  'is_missing': false,
                  'in_catalog': true,
                  'food_id': 5,
                  'data_confidence': 'verified',
                }
              ],
              'instructions': ['Cook paneer in spinach puree.'],
              'nutrition': {'per_serving_calories': 320, 'per_serving_protein': 22},
              'safety': {'is_safe': true},
            }),
          );
        },
      );

      final recipe = await api.generateRecipe(
        availableIngredients: const ['Paneer', 'Spinach'],
        preferredCuisines: const ['North Indian'],
        maxPrepTimeMinutes: 25,
        servings: 3,
        mealType: 'snacks',
        budgetInr: '140',
      );

      expect(captured!['cuisine_preference'], 'North Indian');
      expect(captured!['max_cooking_time_minutes'], 25);
      expect(captured!['target_servings'], 3);
      expect(captured!['budget_tier'], 'budget');
      expect(captured!['pantry_staples_available'], true);
      expect(captured!['meal_type'], 'snack');
      expect(captured!.containsKey('preferred_cuisines'), isFalse);
      expect(captured!.containsKey('max_prep_time_minutes'), isFalse);
      expect(recipe.clientId, 'uuid-123');
      expect(recipe.perServingMacros?.calories, 320);
    });
  });

  group('Error handling & expired token safety', () {
    test('Handles 403, 422, 429 Retry-After, 5xx, and SocketException properly', () async {
      await AuthStorage.instance.setToken(makeValidJwt());

      Future<void> expectStatus(
        int code, {
        String body = '{"detail":"err"}',
        Map<String, String> headers = const {},
        required void Function(NutriApiException e) check,
      }) async {
        final api = NutriScanApi(
          transport: (m, u, h, b, t) async => NutriRawHttpResponse(
            statusCode: code,
            body: body,
            headers: headers,
          ),
        );
        try {
          await api.fetchMe();
          fail('Expected NutriApiException');
        } on NutriApiException catch (e) {
          check(e);
        }
      }

      await expectStatus(
        403,
        check: (e) {
          expect(e.isAuthError, isTrue);
          expect(e.isRetryable, isFalse);
        },
      );
      await expectStatus(
        422,
        body: jsonEncode({
          'detail': [
            {
              'loc': ['body', 'age'],
              'msg': 'Input should be greater than or equal to 18',
            }
          ]
        }),
        check: (e) {
          expect(e.isValidationError, isTrue);
          expect(e.message, 'age: Input should be greater than or equal to 18');
        },
      );
      await expectStatus(
        429,
        body: '{"detail":"Rate limit exceeded"}',
        headers: const {'retry-after': '42'},
        check: (e) {
          expect(e.isRateLimited, isTrue);
          expect(e.isRetryable, isTrue);
          expect(e.retryAfterSeconds, 42);
        },
      );
      await expectStatus(
        503,
        body: '{"detail":"Service unavailable"}',
        check: (e) {
          expect(e.isServerError, isTrue);
          expect(e.isRetryable, isTrue);
        },
      );

      final netApi = NutriScanApi(
        transport: (m, u, h, b, t) async => throw const SocketException('No route to host'),
      );
      await expectLater(
        () => netApi.fetchMe(),
        throwsA(isA<NutriApiException>().having((e) => e.isNetworkError, 'isNetworkError', isTrue)),
      );
    });
  });

  group('Integrated Work Unit 3 & 4 domain contracts & NutriState', () {
    test('All Work Unit 3 domain endpoints serialize & deserialize cleanly', () async {
      await AuthStorage.instance.setToken(makeValidJwt());
      final calls = <String>[];
      final api = NutriScanApi(
        transport: (method, uri, headers, bodyJson, timeout) async {
          calls.add('$method ${uri.path}');
          final path = uri.path;
          if (path == '/api/v1/diary/entries' && method == 'POST') {
            final b = jsonDecode(bodyJson!) as Map<String, dynamic>;
            return NutriRawHttpResponse(
              statusCode: 201,
              body: jsonEncode({
                'id': 11,
                'user_id': 7,
                'client_id': b['client_id'] ?? 'cid-1',
                'entry_source': b['entry_source'],
                'date': '2026-12-18',
                'meal_type': b['meal_type'],
                'food_name': b['food_name'] ?? 'Idli',
                'portion_unit': b['portion_unit'],
                'portion_quantity': b['portion_quantity'],
                'gram_weight_consumed': b['gram_weight_consumed'] ?? 120.0,
                'calories': b['calories'] ?? 180.0,
                'protein': b['protein'] ?? 6.0,
                'carbs': b['carbs'] ?? 36.0,
                'fat': b['fat'] ?? 1.5,
                'data_confidence': 'scanned',
                'logged_at': '2026-12-18T08:00:00Z',
                'created_at': '2026-12-18T08:00:00Z',
                'updated_at': '2026-12-18T08:00:00Z',
              }),
            );
          }
          if (path == '/api/v1/water/daily') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'date': '2026-12-18',
                'total_ml': 1750,
                'entry_count': 4,
                'goal_ml': 3000,
                'progress_percent': 58.3,
                'logs': [],
              }),
            );
          }
          if (path == '/api/v1/body/progress') {
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'latest_weight_kg': 74.2,
                'starting_weight_kg': 78.0,
                'weight_change_kg': -3.8,
                'total_weight_logs': 10,
                'total_measurements': 4,
                'metric_keys': ['waist', 'biceps'],
              }),
            );
          }
          if (path == '/api/v1/workouts/sessions' && method == 'POST') {
            final b = jsonDecode(bodyJson!) as Map<String, dynamic>;
            return NutriRawHttpResponse(
              statusCode: 201,
              body: jsonEncode({
                'id': 55,
                'user_id': 7,
                'client_id': b['client_id'],
                'name': b['name'],
                'started_at': b['started_at'],
                'date': b['date'],
                'duration_sec': b['duration_sec'],
                'is_deload': b['is_deload'],
                'total_volume_kg': 800.0,
                'total_sets': 1,
                'exercises': [],
                'created_at': '2026-12-18T07:00:00Z',
                'updated_at': '2026-12-18T07:00:00Z',
              }),
            );
          }
          if (path == '/api/v1/kitchen/settings' && method == 'PUT') {
            final b = jsonDecode(bodyJson!) as Map<String, dynamic>;
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'user_id': 7,
                'grocery_budget_inr': b['grocery_budget_inr'],
                'currency': 'INR',
                'total_estimated_cost_inr': 520.0,
                'purchased_cost_inr': 120.0,
                'remaining_budget_inr': (b['grocery_budget_inr'] as num).toDouble() - 520.0,
              }),
            );
          }
          if (path == '/api/v1/sync/pull') {
            Map<String, dynamic> emptyPage() => {
                  'server_time': '2026-12-18T08:00:00Z',
                  'next_since': '2026-12-18T08:00:00Z',
                  'items': [],
                  'total_matching': 0,
                  'limit': 200,
                  'offset': 0,
                  'has_more': false,
                };
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'server_time': '2026-12-18T08:00:00Z',
                'diary': emptyPage(),
                'water': emptyPage(),
                'bodyweight': emptyPage(),
                'measurements': emptyPage(),
                'custom_measures': emptyPage(),
                'workout_sessions': emptyPage(),
                'workout_routines': emptyPage(),
                'custom_exercises': emptyPage(),
                'personal_records': emptyPage(),
                'pantry_items': emptyPage(),
                'grocery_items': emptyPage(),
                'kitchen_settings': {
                  'user_id': 7,
                  'grocery_budget_inr': 3000.0,
                  'currency': 'INR',
                  'total_estimated_cost_inr': 0.0,
                  'purchased_cost_inr': 0.0,
                },
                'saved_recipes': emptyPage(),
                'meal_plans': emptyPage(),
                'progress_records': emptyPage(),
              }),
            );
          }
          return const NutriRawHttpResponse(statusCode: 404, body: '{"detail":"Not found"}');
        },
      );

      final scannedEntry = await api.createDiaryEntry(
        entrySource: 'scanned',
        mealType: 'snacks',
        foodName: 'Masala Oats',
        calories: 210,
        protein: 8,
        carbs: 34,
        fat: 4,
      );
      expect(scannedEntry.mealType, 'snack');
      expect(scannedEntry.entrySource, 'scanned');

      final waterSum = await api.fetchWaterDailySummary(dateIso: '2026-12-18');
      expect(waterSum.totalMl, 1750);
      expect(waterSum.goalMl, 3000);

      final bodyProg = await api.fetchBodyProgress();
      expect(bodyProg.weightChangeKg, -3.8);
      expect(bodyProg.metricKeys, ['waist', 'biceps']);

      // Preserve GymMane workout model including warmup set kind + GPS route
      final session = LoggedSession(
        DateTime.utc(2026, 12, 18, 6, 30),
        2700,
        [
          LoggedExercise('bench', 'Bench Press', 'chest', [
            LoggedSet(10, 40, kind: SetKind.warmup),
            LoggedSet(8, 100, kind: SetKind.normal, rpe: 8.5),
          ]),
        ],
        name: 'Upper Power',
        route: RouteTrack([const RoutePoint(12.97, 77.59)]),
      );
      final wsPayload = GymManeApiMappers.workoutSessionToApiPayload(session);
      expect((wsPayload['exercises'] as List).first['sets'][0]['set_kind'], 'warmup');
      expect((wsPayload['exercises'] as List).first['sets'][1]['rpe'], 8.5);
      expect((wsPayload['route'] as List).first['lat'], 12.97);

      final createdWs = await api.createWorkoutSession(wsPayload);
      expect(createdWs.id, 55);

      final ks = await api.updateKitchenSettings(groceryBudgetInr: 2500.0);
      expect(ks.remainingBudgetInr, 1980.0);

      final bundle = await api.pullAllChanges();
      expect(bundle.kitchenSettings.groceryBudgetInr, 3000.0);
      expect(calls.length, 6);
    });

    test('Guest mode works offline without HTTP calls; offline authenticated logs honestly mark pendingSync', () async {
      // Guest mode logs scanned food locally with informative sign-in hint
      final scanned = ScannedFoodItem(
        foodName: 'Paneer Tikka',
        estimatedServingLabel: '1 plate',
        estimatedGrams: 180,
        calories: 320,
        proteinG: 24,
        carbsG: 8,
        fatG: 21,
      );
      final guestMsg = await nutri.logScannedFood(item: scanned, meal: Meal.snacks);
      expect(guestMsg, contains('Sign in'));
      expect(fit.entriesOn(fit.nutritionDay).length, 1);
      expect(nutri.pendingSyncCount, 0);

      // Authenticated but offline -> preserves local food & marks pendingSyncCount honestly
      await AuthStorage.instance.setToken(makeValidJwt());
      nutri.user = const NutriUser(id: 7, email: 'test@nutriscan.app', fullName: 'Test');
      nutri.api.testTransportOverride = (m, u, h, b, t) async =>
          throw const SocketException('Network down');

      final offlineMsg = await nutri.logGeneratedRecipeServing(
        recipe: const GeneratedRecipe(
          savedId: 9,
          title: 'Dal Khichdi',
          servings: 2,
          perServingMacros: MacroNumbers(calories: 390, protein: 16, carbs: 62, fat: 8),
        ),
        meal: Meal.dinner,
      );
      expect(offlineMsg, contains('pending sync'));
      expect(nutri.pendingSyncCount, 1);
      expect(nutri.serverReachable, isFalse);
      expect(fit.entriesOn(fit.nutritionDay).length, 2);

      // Retry online clears pendingSyncCount cleanly
      nutri.api.testTransportOverride = (method, uri, headers, bodyJson, timeout) async {
        if (uri.path == '/api/v1/diary/entries') {
          return NutriRawHttpResponse(
            statusCode: 201,
            body: jsonEncode({
              'id': 99,
              'user_id': 7,
              'client_id': 'c-1',
              'entry_source': 'scanned',
              'date': '2026-12-18',
              'meal_type': 'snack',
              'food_name': 'Sprouts Salad',
              'portion_unit': 'bowl',
              'portion_quantity': 1.0,
              'gram_weight_consumed': 150.0,
              'calories': 160.0,
              'protein': 11.0,
              'carbs': 24.0,
              'fat': 2.0,
              'data_confidence': 'scanned',
              'logged_at': '2026-12-18T10:00:00Z',
              'created_at': '2026-12-18T10:00:00Z',
              'updated_at': '2026-12-18T10:00:00Z',
            }),
          );
        }
        return NutriRawHttpResponse(
          statusCode: 200,
          body: jsonEncode({'date': '2026-12-18'}),
        );
      };

      final okMsg = await nutri.logScannedFood(
        item: ScannedFoodItem(
          foodName: 'Sprouts Salad',
          estimatedServingLabel: '1 bowl',
          estimatedGrams: 150,
          calories: 160,
          proteinG: 11,
          carbsG: 24,
          fatG: 2,
        ),
        meal: Meal.snacks,
      );
      expect(okMsg, isNull);
      expect(nutri.serverReachable, isTrue);

      // FitState cloud hook emits water + bodyweight + routine updates cleanly when authenticated
      var waterSynced = false;
      var weightSynced = false;
      nutri.api.testTransportOverride = (method, uri, headers, bodyJson, timeout) async {
        if (uri.path == '/api/v1/water/sync') {
          waterSynced = true;
          return NutriRawHttpResponse(
            statusCode: 200,
            body: jsonEncode({'server_time': '2026-12-18T10:00:00Z', 'created_count': 1}),
          );
        }
        if (uri.path == '/api/v1/body/weight/sync') {
          weightSynced = true;
          return NutriRawHttpResponse(
            statusCode: 200,
            body: jsonEncode({'server_time': '2026-12-18T10:00:00Z', 'created_count': 1}),
          );
        }
        return NutriRawHttpResponse(statusCode: 200, body: jsonEncode({'date': '2026-12-18', 'total_ml': 250, 'entry_count': 1, 'goal_ml': 2500, 'progress_percent': 10, 'logs': [], 'total_weight_logs': 1, 'total_measurements': 0, 'metric_keys': []}));
      };

      fit.addWater(250);
      fit.addBodyweight(73.4);
      const customEx = Exercise(
        id: 'cx_1',
        name: 'Cable Fly',
        primary: 'chest',
        secondary: ['front_delts'],
        equipment: 'Cable',
        difficulty: 'Beginner',
        art: '',
        steps: ['Bring handles together.'],
        aliases: ['Fly'],
      );
      final customPayload = GymManeApiMappers.customExerciseToApiPayload(customEx);
      expect(customPayload['primary_muscle'], 'chest');
      expect(
        GymManeApiMappers.bodyMeasureClientId(BodyMeasure(DateTime.utc(2026, 12, 18), 'waist', 81.5)),
        startsWith('bm_waist_'),
      );
      fit.addMeasure('waist', 81.5);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(waterSynced, isTrue);
      expect(weightSynced, isTrue);
    });
  });

  group('Work Unit 6 production API URL & HTTPS safety', () {
    test('Release mode rejects cleartext HTTP and LAN IPs while allowing public HTTPS', () async {
      AuthStorage.isReleaseOverride = true;
      expect(AuthStorage.defaultServerUrl, isEmpty);
      expect(await AuthStorage.instance.getServerUrl(), isEmpty);

      expect(AuthStorage.isValidServerUrl('http://10.70.9.111:8000', releaseMode: true), isFalse);
      expect(AuthStorage.isValidServerUrl('http://10.0.2.2:8000', releaseMode: true), isFalse);
      expect(AuthStorage.isValidServerUrl('https://localhost:8000', releaseMode: true), isFalse);
      expect(AuthStorage.isValidServerUrl('https://192.168.1.10:8000', releaseMode: true), isFalse);
      expect(AuthStorage.isValidServerUrl('https://nutriscan-api.onrender.com', releaseMode: true), isTrue);

      await expectLater(
        AuthStorage.instance.setServerUrl('http://10.70.9.111:8000'),
        throwsArgumentError,
      );

      await AuthStorage.instance.setServerUrl('https://nutriscan-api.onrender.com/');
      expect(await AuthStorage.instance.getServerUrl(), 'https://nutriscan-api.onrender.com');

      // Debug mode retains emulator/dev URLs cleanly
      AuthStorage.isReleaseOverride = false;
      AuthStorage.isAndroidOverride = true;
      AuthStorage.isEmulatorOverride = true;
      expect(await AuthStorage.instance.resolveDefaultServerUrl(), 'http://10.0.2.2:8000');

      // Switching back to release rejects unconfigured calls safely without falling back to LAN IP
      AuthStorage.isReleaseOverride = true;
      await AuthStorage.instance.setServerUrl(null);
      expect(await AuthStorage.instance.getServerUrl(), isEmpty);
      final api = NutriScanApi();
      await expectLater(
        () => api.fetchMe(),
        throwsA(isA<NutriApiException>().having((e) => e.isNetworkError, 'isNetworkError', isTrue)),
      );
    });
  });
}
