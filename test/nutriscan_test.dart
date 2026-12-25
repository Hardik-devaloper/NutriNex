import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/app/gymmane_app.dart';
import 'package:gymmane/models/nutriscan_models.dart';
import 'package:gymmane/screens/home_screen.dart';
import 'package:gymmane/screens/nutriscan/ai_coach_screen.dart';
import 'package:gymmane/screens/nutriscan/engagement_screen.dart';
import 'package:gymmane/screens/nutriscan/indian_food_screen.dart';
import 'package:gymmane/screens/nutriscan/nutri_dashboard_card.dart';
import 'package:gymmane/screens/nutriscan/pantry_grocery_screen.dart';
import 'package:gymmane/screens/nutriscan/recipe_generator_screen.dart';
import 'package:gymmane/screens/onboarding_screen.dart';
import 'package:gymmane/services/auth_storage.dart';
import 'package:gymmane/services/backup_zip.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/services/nutriscan_api.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/state/nutriscan_state.dart';
import 'package:gymmane/theme/app_theme.dart';
import 'package:gymmane/widgets/nutriscan_launch_intro.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AuthStorage.resetForTesting();
    Store.instance.resetPrefsForTesting();
    await Store.instance.init();
    fit.resetAllData();
    fit.onboarded = true;
    await nutri.logout();
    nutri.pantryItems = [];
    nutri.groceryItems = [];
    nutri.coachHistory = [];
  });

  tearDown(() {
    AuthStorage.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('nutriscan/auth_storage'), null);
  });

  group('NutriScan security & models', () {
    test('AuthStorage tokens stay isolated from Store and GymMane ZIP backups', () async {
      const secretJwt = 'eyJ_super_secret_nutriscan_token_12345';
      const secretRefresh = 'rt_super_secret_refresh_token_67890';
      await AuthStorage.instance.setToken(secretJwt);
      await AuthStorage.instance.setRefreshToken(secretRefresh);
      await AuthStorage.instance.setSessionId('sess-123');
      await AuthStorage.instance.setUserId(42);
      await AuthStorage.instance.setEmail('secret-user@nutriscan.ai');

      final storeJson = Store.encode(fit.toJson());
      expect(storeJson.contains(secretJwt), isFalse);
      expect(storeJson.contains(secretRefresh), isFalse);
      expect(storeJson.contains('secret-user@nutriscan.ai'), isFalse);

      final zipBytes = await buildBackupZip();
      final decodedZipText = utf8.decode(zipBytes, allowMalformed: true);
      expect(decodedZipText.contains(secretJwt), isFalse);
      expect(decodedZipText.contains(secretRefresh), isFalse);
      expect(decodedZipText.contains('secret-user@nutriscan.ai'), isFalse);

      await AuthStorage.instance.clearSession();
      expect(await AuthStorage.instance.getToken(), isNull);
      expect(await AuthStorage.instance.getRefreshToken(), isNull);
      expect(await AuthStorage.instance.getSessionId(), isNull);
      expect(await AuthStorage.instance.getUserId(), isNull);
    });

    test('NutriScanApi single-flight refresh on 401, proactive expiry refresh, and failure cleanup', () async {
      String makeJwtWithExp(int expEpochSeconds) {
        final header = base64Url.encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})));
        final payload = base64Url.encode(utf8.encode(jsonEncode({'sub': '7', 'exp': expEpochSeconds})));
        return '$header.$payload.sig';
      }

      final validFutureToken = makeJwtWithExp(
        DateTime.now().toUtc().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000,
      );
      final expiredToken = makeJwtWithExp(
        DateTime.now().toUtc().subtract(const Duration(minutes: 5)).millisecondsSinceEpoch ~/ 1000,
      );

      await AuthStorage.instance.setToken(validFutureToken);
      await AuthStorage.instance.setRefreshToken('refresh-v1');

      var refreshCalls = 0;
      var expiredCallbackCount = 0;
      var force401Once = true;

      final api = NutriScanApi(
        onSessionExpired: () => expiredCallbackCount++,
        transport: (method, uri, headers, bodyJson, timeout) async {
          if (uri.path == '/api/v1/auth/refresh') {
            refreshCalls++;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            final parsed = jsonDecode(bodyJson!) as Map<String, dynamic>;
            if (parsed['refresh_token'] == 'refresh-v1') {
              return NutriRawHttpResponse(
                statusCode: 200,
                body: jsonEncode({
                  'access_token': validFutureToken,
                  'refresh_token': 'refresh-v2',
                  'token_type': 'bearer',
                  'expires_in': 3600,
                  'session_id': 'sess-1',
                }),
              );
            }
            return const NutriRawHttpResponse(
              statusCode: 401,
              body: '{"detail":"Session has been revoked."}',
            );
          }
          if (uri.path == '/api/v1/auth/me') {
            final authHdr = headers['authorization'] ?? headers['Authorization'];
            if (force401Once || authHdr != 'Bearer $validFutureToken') {
              force401Once = false;
              return const NutriRawHttpResponse(statusCode: 401, body: '{"detail":"Expired"}');
            }
            return NutriRawHttpResponse(
              statusCode: 200,
              body: jsonEncode({'id': 7, 'email': 'u7@nutriscan.ai', 'full_name': 'User Seven', 'is_active': true}),
            );
          }
          return const NutriRawHttpResponse(statusCode: 200, body: '[]');
        },
      );

      // 3 concurrent authenticated calls when 401 happens must trigger only 1 refresh
      final results = await Future.wait([
        api.fetchMe(),
        api.listCustomFoods(),
        api.listSavedRecipes(),
      ]);
      expect((results[0] as NutriUser).id, 7);
      expect(refreshCalls, 1);
      expect(await AuthStorage.instance.getRefreshToken(), 'refresh-v2');

      // Proactive refresh when stored access token is already expired
      await AuthStorage.instance.setToken(expiredToken);
      await AuthStorage.instance.setRefreshToken('refresh-v1');
      final me = await api.fetchMe();
      expect(me.email, 'u7@nutriscan.ai');
      expect(refreshCalls, 2);

      // Revoked refresh token clears session and invokes onSessionExpired
      await AuthStorage.instance.setToken(expiredToken);
      await AuthStorage.instance.setRefreshToken('revoked-refresh-token');
      await expectLater(api.fetchMe(), throwsA(isA<NutriApiException>()));
      expect(expiredCallbackCount, 1);
      expect(await AuthStorage.instance.getToken(), isNull);
      expect(await AuthStorage.instance.getRefreshToken(), isNull);
    });

    test('NutriState isolates pantry/grocery/coach cache per user and clears on logout', () async {
      await AuthStorage.instance.setToken('tok-a');
      await AuthStorage.instance.setRefreshToken('rt-a');
      await AuthStorage.instance.setUserId(101);
      await AuthStorage.instance.setEmail('usera@nutriscan.ai');
      await AuthStorage.instance.setFullName('User A');

      await nutri.init(pingRemote: false);
      expect(nutri.isAuthenticated, isTrue);
      expect(nutri.user?.id, 101);

      await nutri.addPantryItem(name: 'User A Paneer', quantity: 200, unit: 'g');
      expect(nutri.pantryItems.length, 1);

      // Logout clears User A's in-memory pantry & switches to guest scope
      await nutri.logout();
      expect(nutri.isAuthenticated, isFalse);
      expect(nutri.pantryItems, isEmpty);

      // User B signs in -> must NOT see User A's pantry
      await AuthStorage.instance.setToken('tok-b');
      await AuthStorage.instance.setRefreshToken('rt-b');
      await AuthStorage.instance.setUserId(202);
      await AuthStorage.instance.setEmail('userb@nutriscan.ai');
      await nutri.init(pingRemote: false);
      expect(nutri.user?.id, 202);
      expect(nutri.pantryItems, isEmpty);

      // Switching back to User A restores User A's scoped pantry
      await AuthStorage.instance.setToken('tok-a');
      await AuthStorage.instance.setRefreshToken('rt-a');
      await AuthStorage.instance.setUserId(101);
      await AuthStorage.instance.setEmail('usera@nutriscan.ai');
      await nutri.init(pingRemote: false);
      expect(nutri.pantryItems.length, 1);
      expect(nutri.pantryItems.first.name, 'User A Paneer');
    });

    test('Server URL defaults: physical Android vs emulator vs desktop, and stale 10.0.2.2 migration', () async {
      final api = NutriScanApi();

      // 1. Desktop / non-Android preserves 127.0.0.1:8000
      AuthStorage.isAndroidOverride = false;
      expect(AuthStorage.defaultServerUrl, AuthStorage.desktopDefaultUrl);
      expect(NutriScanApi.defaultServerUrl, AuthStorage.desktopDefaultUrl);
      expect(await AuthStorage.instance.getServerUrl(), AuthStorage.desktopDefaultUrl);
      expect(await api.getBaseUrl(), AuthStorage.desktopDefaultUrl);

      // 2. Physical Android phone defaults to http://10.70.9.111:8000
      AuthStorage.resetForTesting();
      AuthStorage.isAndroidOverride = true;
      final memChannelStore = <String, String?>{'server_url': 'http://10.0.2.2:8000'};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('nutriscan/auth_storage'), (call) async {
        switch (call.method) {
          case 'isEmulator':
            return false;
          case 'read':
            return memChannelStore[(call.arguments as Map)['key'] as String];
          case 'write':
            final args = call.arguments as Map;
            final key = args['key'] as String;
            final value = args['value'] as String?;
            if (value == null) {
              memChannelStore.remove(key);
            } else {
              memChannelStore[key] = value;
            }
            return null;
          default:
            return null;
        }
      });

      // Stale emulator URL saved on a physical phone is cleared & migrated to LAN URL
      expect(await AuthStorage.instance.getServerUrl(), AuthStorage.physicalAndroidDefaultUrl);
      expect(memChannelStore['server_url'], isNull);
      expect(await api.getBaseUrl(), AuthStorage.physicalAndroidDefaultUrl);
      expect(AuthStorage.defaultServerUrl, AuthStorage.physicalAndroidDefaultUrl);
      expect(NutriScanApi.defaultServerUrl, AuthStorage.physicalAndroidDefaultUrl);

      await nutri.init(pingRemote: false);
      expect(nutri.serverUrl, AuthStorage.physicalAndroidDefaultUrl);

      // Custom LAN URL on physical Android is normalized and preserved
      await api.setBaseUrl('192.168.1.50:8000/');
      expect(await AuthStorage.instance.getServerUrl(), 'http://192.168.1.50:8000');
      expect(await api.getBaseUrl(), 'http://192.168.1.50:8000');

      // Resetting back to empty or default restores physical Android default
      await api.setBaseUrl('');
      expect(await api.getBaseUrl(), AuthStorage.physicalAndroidDefaultUrl);

      // 3. Android Emulator continues using http://10.0.2.2:8000
      AuthStorage.resetForTesting();
      AuthStorage.isAndroidOverride = true;
      memChannelStore.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('nutriscan/auth_storage'), (call) async {
        switch (call.method) {
          case 'isEmulator':
            return true;
          case 'read':
            return memChannelStore[(call.arguments as Map)['key'] as String];
          case 'write':
            final args = call.arguments as Map;
            final key = args['key'] as String;
            final value = args['value'] as String?;
            if (value == null) {
              memChannelStore.remove(key);
            } else {
              memChannelStore[key] = value;
            }
            return null;
          default:
            return null;
        }
      });

      expect(await AuthStorage.instance.getServerUrl(), AuthStorage.emulatorAndroidUrl);
      expect(await api.getBaseUrl(), AuthStorage.emulatorAndroidUrl);
      expect(AuthStorage.defaultServerUrl, AuthStorage.emulatorAndroidUrl);
      await nutri.init(pingRemote: false);
      expect(nutri.serverUrl, AuthStorage.emulatorAndroidUrl);
    });

    test('CatalogFood preserves null unknown micronutrients instead of zeroing', () {
      final food = CatalogFood.fromJson({
        'id': 10,
        'name': 'Idli',
        'category': 'South Indian Breakfast',
        'dietary_type': 'vegan',
        'data_source': 'ICMR_NIN_CURATED',
        'preparation_type': 'cooked_recipe',
        'data_confidence': 'verified',
        'calories_per_100g': 146.0,
        'protein_per_100g': 4.9,
        'carbs_per_100g': 29.8,
        'fat_per_100g': 0.4,
        'fiber_per_100g': 1.6,
        'sugar_per_100g': null,
        'sodium_mg_per_100g': null,
        'portions': [
          {'id': 1, 'food_id': 10, 'unit_name': 'piece', 'gram_weight': 45.0, 'is_default': true},
        ],
      });

      expect(food.fiberPer100g, 1.6);
      expect(food.sugarPer100g, isNull);
      expect(food.sodiumMgPer100g, isNull);
      expect(food.defaultPortion.unitName, 'piece');
    });

    test('NutriState pantry alerts, grocery list from recipe, and honest NutriPoints', () async {
      await nutri.addPantryItem(
        name: 'Fresh Paneer',
        quantity: 100,
        unit: 'g',
        expiryDate: DateTime.now().add(const Duration(days: 1)),
        lowStockThreshold: 150,
      );
      expect(nutri.expiringSoonPantry.length, 1);
      expect(nutri.lowStockPantry.length, 1);

      final recipe = GeneratedRecipe.fromJson({
        'title': 'Palak Paneer',
        'servings': 2,
        'ingredients': [
          {'name': 'Spinach', 'quantity': 200, 'unit': 'g', 'is_missing': true, 'is_available': false},
          {'name': 'Fresh Paneer', 'quantity': 100, 'unit': 'g', 'is_missing': false, 'is_available': true},
        ],
        'instructions': ['Cook spinach puree', 'Simmer paneer'],
        'nutrition': {
          'data_confidence': 'verified',
          'per_serving_macros': {'calories': 280, 'protein': 18, 'carbs': 8, 'fat': 19},
        },
        'safety': {'is_safe_for_allergies': true, 'is_compliant_with_diet': true},
      });

      final added = await nutri.addRecipeIngredientsToGrocery(recipe, missingOnly: true);
      expect(added, 1);
      expect(nutri.groceryItems.first.name, 'Spinach');

      fit.addWater(500);
      expect(nutri.demoNutriPoints, greaterThanOrEqualTo(10));
    });

    test('GeneratedRecipe parses real RecipeNutritionSummary & partial estimate subtotals cleanly', () {
      // Regression test for Palak Paneer Bhurji bug: backend sets complete totals to null when
      // uncataloged spices exist, while verified ingredients live in partial_* & completeness fields.
      final partialPayload = {
        'title': 'Healthy Palak Paneer Bhurji',
        'servings': 2,
        'ingredients': [
          {'name': 'Paneer', 'quantity': 200, 'unit': 'g', 'gram_weight': 200, 'in_catalog': true, 'food_id': 50, 'data_confidence': 'verified'},
          {'name': 'Palak', 'quantity': 2, 'unit': 'cups', 'gram_weight': 60, 'in_catalog': true, 'food_id': 11, 'data_confidence': 'verified'},
          {'name': 'Turmeric Powder', 'quantity': 0.5, 'unit': 'tsp', 'gram_weight': null, 'in_catalog': false, 'data_confidence': 'estimated'},
        ],
        'unresolved_ingredients': [
          "Ingredient 'Turmeric Powder' (0.5 tsp) is not in catalog.",
        ],
        'instructions': ['Cook palak paneer bhurji'],
        'nutrition': {
          'servings': 2,
          'total_weight_g': 260.0,
          'data_confidence': 'estimated',
          'calories': null,
          'protein': null,
          'carbs': null,
          'fat': null,
          'per_serving_calories': null,
          'per_serving_protein': null,
          'per_serving_carbs': null,
          'per_serving_fat': null,
          'is_partial': true,
          'verified_ingredient_count': 2,
          'unresolved_ingredient_count': 1,
          'partial_calories': 544.0,
          'partial_protein': 38.3,
          'partial_carbs': 7.4,
          'partial_fat': 41.8,
          'partial_per_serving_calories': 272.0,
          'partial_per_serving_protein': 19.15,
          'partial_per_serving_carbs': 3.7,
          'partial_per_serving_fat': 20.9,
          'calories_completeness': {
            'known_subtotal': 544.0,
            'is_complete': false,
            'missing_count': 1,
            'missing_ingredient_names': ['Turmeric Powder'],
          },
        },
        'safety': {'safety_status': 'unresolved', 'is_safe': false},
      };

      final recipe = GeneratedRecipe.fromJson(partialPayload);
      expect(recipe.isPartialEstimate, isTrue);
      expect(recipe.verifiedIngredientCount, 2);
      expect(recipe.unresolvedIngredientCount, 1);
      expect(recipe.perServingMacros, isNotNull);
      expect(recipe.perServingMacros!.calories, 272.0);
      expect(recipe.perServingMacros!.protein, 19.15);
      expect(recipe.perServingMacros!.carbs, 3.7);
      expect(recipe.perServingMacros!.fat, 20.9);
      expect(recipe.unresolvedIngredients, hasLength(1));

      // All-unknown recipe must still keep macros null (honest Unknown, never 0)
      final allUnknown = GeneratedRecipe.fromJson({
        'title': 'Mystic Broth',
        'servings': 1,
        'ingredients': [
          {'name': 'Unknown Herb', 'quantity': 1, 'unit': 'tsp', 'gram_weight': null, 'in_catalog': false},
        ],
        'unresolved_ingredients': ['Unknown Herb not in catalog'],
        'instructions': ['Steep'],
        'nutrition': {
          'servings': 1,
          'total_weight_g': 0.0,
          'data_confidence': 'estimated',
          'calories': null,
          'per_serving_calories': null,
          'is_partial': false,
          'verified_ingredient_count': 0,
          'unresolved_ingredient_count': 1,
          'calories_completeness': {'known_subtotal': 0.0, 'is_complete': false, 'missing_count': 1},
        },
        'safety': {'safety_status': 'unresolved', 'is_safe': false},
      });
      expect(allUnknown.isPartialEstimate, isFalse);
      expect(allUnknown.perServingMacros, isNull);
    });
  });

  group('NutriScan UI screens draw without exceptions', () {
    Widget wrap(Widget child) => MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(body: child),
        );

    testWidgets('NutriDashboardCard pumps cleanly', (tester) async {
      await tester.pumpWidget(wrap(const SingleChildScrollView(child: NutriDashboardCard())));
      expect(find.text('NUTRISCAN AI'), findsOneWidget);
      expect(find.text('AI Recipe'), findsOneWidget);
      expect(find.text('AI Coach'), findsOneWidget);
    });

    testWidgets('AiRecipeGeneratorScreen pumps cleanly and renders partial nutrition', (tester) async {
      final partialRecipe = GeneratedRecipe.fromJson({
        'title': 'Healthy Palak Paneer Bhurji',
        'servings': 2,
        'ingredients': [
          {'name': 'Paneer', 'quantity': 200, 'unit': 'g', 'gram_weight': 200, 'in_catalog': true, 'food_id': 50},
          {'name': 'Turmeric Powder', 'quantity': 0.5, 'unit': 'tsp', 'gram_weight': null, 'in_catalog': false},
        ],
        'unresolved_ingredients': ["Ingredient 'Turmeric Powder' (0.5 tsp) is not in catalog."],
        'instructions': ['Saute paneer with palak'],
        'nutrition': {
          'servings': 2,
          'data_confidence': 'estimated',
          'is_partial': true,
          'verified_ingredient_count': 1,
          'unresolved_ingredient_count': 1,
          'partial_per_serving_calories': 265.0,
          'partial_per_serving_protein': 18.3,
          'partial_per_serving_carbs': 2.6,
          'partial_per_serving_fat': 20.8,
        },
        'safety': {'safety_status': 'unresolved', 'is_safe': false},
      });
      await tester.pumpWidget(wrap(AiRecipeGeneratorScreen(initialRecipe: partialRecipe)));
      expect(find.text('AI Recipe Studio'), findsOneWidget);
      expect(find.text('Generate Recipe with AI'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Partial Estimate'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.scrollUntilVisible(
        find.text('~265'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Partial Estimate'), findsOneWidget);
      expect(find.text('~265'), findsOneWidget);
      expect(find.text('~18.3g'), findsOneWidget);
      expect(find.textContaining('1 verified • 1 unresolved'), findsOneWidget);
    });

    testWidgets('AiCoachScreen pumps cleanly', (tester) async {
      await tester.pumpWidget(wrap(const AiCoachScreen()));
      expect(find.text('AI Nutrition Coach'), findsOneWidget);
      expect(find.text('What should I eat today?'), findsOneWidget);
    });

    testWidgets('PantryGroceryScreen pumps cleanly', (tester) async {
      await tester.pumpWidget(wrap(const PantryGroceryScreen()));
      expect(find.text('Smart Pantry & Grocery'), findsOneWidget);
      expect(find.text('Load Starter Staples'), findsOneWidget);
    });

    testWidgets('NutriEngagementScreen shows explicit demo disclaimer', (tester) async {
      await tester.pumpWidget(wrap(const NutriEngagementScreen()));
      expect(find.textContaining('LOCAL PROTOTYPE / DEMO DATA'), findsOneWidget);
    });

    testWidgets('IndianFoodScreen pumps cleanly without pending sockets', (tester) async {
      await tester.pumpWidget(wrap(const IndianFoodScreen(autoLoad: false)));
      expect(find.text('Indian Food Catalog'), findsOneWidget);
      expect(find.text('Custom'), findsOneWidget);
    });
  });

  group('NutriScan cinematic startup intro', () {
    testWidgets(
        'audioplayers automatically plays SFX-only track on first launch, stops on pause without resume replay, silent on subsequent launch',
        (tester) async {
      final calls = <(String method, dynamic args)>[];
      final sinks = <String, MockStreamHandlerEventSink>{};
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers.global'), (c) async {
        calls.add(('global:${c.method}', c.arguments));
        return null;
      });
      messenger.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers'), (c) async {
        calls.add((c.method, c.arguments));
        final args = c.arguments as Map?;
        final playerId = args?['playerId']?.toString();
        if (c.method == 'create' && playerId != null) {
          messenger.setMockStreamHandler(
            EventChannel('xyz.luan/audioplayers/events/$playerId'),
            MockStreamHandler.inline(
              onListen: (arguments, eventSink) {
                sinks[playerId] = eventSink;
              },
              onCancel: (arguments) {
                sinks.remove(playerId);
              },
            ),
          );
        } else if (c.method == 'setSourceUrl' && playerId != null) {
          sinks[playerId]?.success(<String, dynamic>{'event': 'audio.onPrepared', 'value': true});
        }
        return null;
      });
      final sfxFile = File('assets/audio/nutriscan_sfx.mp3').absolute;
      final voiceFile = File('assets/audio/nutriscan_voice.mp3').absolute;
      expect(sfxFile.existsSync(), isTrue);
      expect(voiceFile.existsSync(), isFalse);
      AudioCache.instance.loadedFiles['audio/nutriscan_sfx.mp3'] = Uri.file(sfxFile.path);
      addTearDown(() {
        for (final id in sinks.keys.toList()) {
          messenger.setMockStreamHandler(EventChannel('xyz.luan/audioplayers/events/$id'), null);
        }
        AudioCache.instance.loadedFiles.remove('audio/nutriscan_sfx.mp3');
        messenger.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers.global'), null);
        messenger.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers'), null);
      });

      // First launch: automatically preloads and plays SFX-only master track without user tap
      expect(Store.instance.note('nutriscan_intro_seen'), isNull);
      fit.onboarded = false;
      await tester.pumpWidget(const GymManeApp());
      await tester.pump();
      expect(tester.widget<NutriLaunchIntro>(find.byType(NutriLaunchIntro)).fullSequence, isTrue);
      await tester.pump(const Duration(milliseconds: 200));

      final sources = calls
          .where((e) => e.$1 == 'setSourceUrl')
          .map((e) => (e.$2 as Map)['url']?.toString() ?? '')
          .toList();
      expect(sources.any((u) => u.contains('nutriscan_sfx.mp3')), isTrue, reason: 'calls=$calls');
      expect(sources.any((u) => u.contains('nutriscan_voice.mp3')), isFalse);
      expect(calls.where((e) => e.$1 == 'resume').length, 1);

      // Background pause stops SFX and resuming from background must not replay sounds
      await tester.pump(const Duration(milliseconds: 2000));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(calls.where((e) => e.$1 == 'stop').length, greaterThanOrEqualTo(1));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 5800));
      await tester.pumpAndSettle();
      expect(calls.where((e) => e.$1 == 'resume').length, 1);

      // Subsequent launch: completely silent (no new audioplayers calls)
      calls.clear();
      Store.instance.setNote('nutriscan_intro_seen', '1');
      fit.onboarded = true;
      await tester.pumpWidget(const GymManeApp());
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
    });

    testWidgets(
        'first launch plays Deep Navy + 3D N emblem, falling-letter reveal, nutrition pop-art cuts, runner leap/impact, 3D plate flip, and reveals OnboardingScreen',
        (tester) async {
      fit.onboarded = false;
      expect(Store.instance.note('nutriscan_intro_seen'), isNull);

      await tester.pumpWidget(const GymManeApp());
      await tester.pump(const Duration(milliseconds: 100));

      final intro = tester.widget<NutriLaunchIntro>(find.byType(NutriLaunchIntro));
      expect(intro.fullSequence, isTrue);
      expect(intro.onWelcomeTarget, isTrue);

      // NutriScan AI Deep Navy base background (#0B162C)
      expect(
        find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(0xFF0B162C)),
        findsAtLeastNWidgets(1),
      );

      // Individual falling 3D letters assembling NUTRISCAN AI (~1.30s -> t ≈ 0.167, staggered fall)
      await tester.pump(const Duration(milliseconds: 1200));
      final firstCharY = tester.getTopLeft(find.text('U').first).dy;
      final laterCharY = tester.getTopLeft(find.text('C').first).dy;
      expect(laterCharY, lessThan(firstCharY));

      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('R'), findsOneWidget);
      expect(find.text('S'), findsOneWidget);
      expect(find.text('I'), findsWidgets);

      // Terracotta #D96B43 AI Food Scanner cut (t ≈ 0.43 -> ~3.35s)
      await tester.pump(const Duration(milliseconds: 1800));
      expect(
        find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(0xFFD96B43)),
        findsOneWidget,
      );
      expect(find.text('AI FOOD SCANNER & ANALYSIS'), findsOneWidget);

      // Berry Plum #8F2D56 runner leap/360° flip cut (t ≈ 0.52 -> ~4.05s)
      await tester.pump(const Duration(milliseconds: 700));
      expect(
        find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(0xFF8F2D56)),
        findsOneWidget,
      );

      // 3D diagonal flip into Nutrition Teal / Warm Gold NUTRISCAN AI brand plate (t ≈ 0.78 -> ~6.1s)
      await tester.pump(const Duration(milliseconds: 2050));
      expect(find.text('NUTRISCAN AI'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.byType(NutriLaunchIntro), findsNothing);
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(Store.instance.note('nutriscan_intro_seen'), '1');

      // Completing onboarding / navigating must never replay the intro
      fit.completeOnboarding();
      await tester.pumpAndSettle();
      expect(find.byType(NutriLaunchIntro), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('first launch SKIP jumps cleanly to OnboardingScreen and marks seen', (tester) async {
      fit.onboarded = false;
      await tester.pumpWidget(const GymManeApp());
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.text('SKIP'), findsOneWidget);
      await tester.tap(find.text('SKIP'));
      await tester.pumpAndSettle();

      expect(find.byType(NutriLaunchIntro), findsNothing);
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(Store.instance.note('nutriscan_intro_seen'), '1');
    });

    testWidgets('subsequent launch plays short 1.45s runner intro and lands on HomeScreen when onboarded',
        (tester) async {
      Store.instance.setNote('nutriscan_intro_seen', '1');
      fit.onboarded = true;
      fit.resetRoute('home');

      await tester.pumpWidget(const GymManeApp());
      await tester.pump(const Duration(milliseconds: 400));

      final intro = tester.widget<NutriLaunchIntro>(find.byType(NutriLaunchIntro));
      expect(intro.fullSequence, isFalse);
      expect(intro.onWelcomeTarget, isFalse);
      expect(find.text('AI FOOD SCANNER & ANALYSIS'), findsNothing);

      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump();
      expect(find.byType(NutriLaunchIntro), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);

      // Navigating across tabs does not replay intro
      fit.goProgress();
      await tester.pumpAndSettle();
      expect(find.byType(NutriLaunchIntro), findsNothing);
    });
  });
}
