import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/l10n/nutriscan_strings.dart';
import 'package:gymmane/models/marketplace.dart';
import 'package:gymmane/models/nutriscan_models.dart';
import 'package:gymmane/screens/marketplace_screen.dart';
import 'package:gymmane/services/auth_storage.dart';
import 'package:gymmane/services/nutriscan_api.dart';
import 'package:gymmane/state/nutriscan_state.dart';
import 'package:gymmane/theme/app_theme.dart';

NutriScanApi _fakeApi(
  Future<NutriRawHttpResponse> Function(String method, Uri uri, String? body) handler,
) {
  return NutriScanApi(
    storage: AuthStorage.instance,
    transport: (method, uri, headers, bodyJson, timeout) => handler(method, uri, bodyJson),
  );
}

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.dark,
  home: child,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('nutriscan/auth_storage');
  final store = <String, String?>{};

  setUp(() async {
    store.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'read':
          return store[(call.arguments as Map)['key'] as String];
        case 'write':
          final args = call.arguments as Map;
          final key = args['key'] as String;
          final val = args['value'] as String?;
          if (val == null) {
            store.remove(key);
          } else {
            store[key] = val;
          }
          return null;
        case 'isEmulator':
          return true;
        default:
          return null;
      }
    });
    await AuthStorage.instance.clearSession();
    nutri.user = null;
    nutri.profile = null;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    nutri.user = null;
    nutri.profile = null;
  });

  group('SmartMeal marketplace DTOs & formatting', () {
    test('formatInr formats whole rupees and paise cleanly', () {
      expect(formatInr(20000), '₹200');
      expect(formatInr(19950), '₹199.50');
    });

    test('maps active restaurant menu and keeps nutrition provenance', () {
      final restaurant = MarketplaceRestaurant.fromJson({
        'id': 7,
        'name': 'Protein Kitchen',
        'cuisine': 'Fitness Meals',
        'description': 'DEMO MARKETPLACE fictional restaurant',
        'is_open': true,
        'pickup_enabled': true,
        'menu_items': [
          {
            'id': 41,
            'name': 'Chicken bowl',
            'price_paise': 21900,
            'nutrition': {'calories': 520, 'protein': 42, 'carbs': 48, 'fat': 12, 'fiber': 6},
            'nutrition_status': 'estimated',
            'diet': 'non_vegetarian',
            'ingredients': ['chicken', 'rice'],
            'allergens': [],
            'is_available': true,
            'prep_minutes': 20,
            'allergy_safety_status': 'no_declared_match',
            'allergy_safe': true,
          },
        ],
      });

      expect(restaurant.isOpen, isTrue);
      expect(restaurant.items.single.price, 219);
      expect(restaurant.items.single.effectivePricePaise, 21900);
      expect(restaurant.items.single.protein, 42);
      expect(restaurant.items.single.fiber, 6);
      expect(restaurant.items.single.nutritionStatus, 'estimated');
      expect(restaurant.items.single.isVerifiedNutrition, isFalse);
      expect(restaurant.items.single.allergySafetyStatus, 'no_declared_match');
    });

    test('maps persisted customer order and quantity snapshots', () {
      final order = MarketplaceOrder.fromJson({
        'id': 101,
        'order_number': 'SM-00101',
        'status': 'DELIVERED',
        'restaurant_name': 'Green Bowl Cafe',
        'total_paise': 33800,
        'payment_status': 'DEMO_COMPLETED',
        'created_at': '2026-12-22T05:00:00+00:00',
        'items': [
          {
            'name': 'Millet bowl',
            'quantity': 2,
            'nutrition': {'calories': 360, 'protein': 12},
          },
        ],
      });

      expect(order.total, 338);
      expect(order.displayOrderNumber, 'SM-00101');
      expect(order.status, 'DELIVERED');
      expect(order.isRefunded, isFalse);
      expect(order.displayPaymentStatus, 'Simulated · Completed');
      expect(order.items.single['quantity'], 2);
      expect(order.createdAt, isNotNull);
    });

    test('displayPaymentStatus hides raw internal enum labels', () {
      for (final entry in {
        'DEMO_AUTHORIZED': 'Simulated · Authorized',
        'DEMO_COMPLETED': 'Simulated · Completed',
        'DEMO_REFUNDED': 'Simulated · Refunded',
        'DEMO_VOIDED': 'Simulated · Voided',
      }.entries) {
        final order = MarketplaceOrder.fromJson({
          'id': 1,
          'payment_status': entry.key,
        });
        expect(order.displayPaymentStatus, entry.value);
        expect(order.displayPaymentStatus.toLowerCase(), isNot(contains('demo')));
      }
    });

    test('MarketplaceDiaryLine multiplies nutrition accurately for quantities 1, 2, and 3', () {
      Map<String, dynamic> line(dynamic qty, {bool includeFiber = true}) => {
        'name': 'Grilled Chicken Protein Bowl',
        'quantity': qty,
        'nutrition_status': 'estimated',
        'nutrition': {
          'calories': 520,
          'protein': 42,
          'carbs': 48,
          'fat': 12,
          if (includeFiber) 'fiber': 6,
        },
      };

      final q1 = MarketplaceDiaryLine.fromOrderItem(line(1));
      expect(q1.isValid, isTrue);
      expect(q1.quantity, 1);
      expect(q1.calories, 520);
      expect(q1.protein, 42);
      expect(q1.carbs, 48);
      expect(q1.fat, 12);
      expect(q1.fiber, 6);

      final q2 = MarketplaceDiaryLine.fromOrderItem(line(2));
      expect(q2.isValid, isTrue);
      expect(q2.quantity, 2);
      expect(q2.calories, 1040);
      expect(q2.protein, 84);
      expect(q2.carbs, 96);
      expect(q2.fat, 24);
      expect(q2.fiber, 12);

      final q3 = MarketplaceDiaryLine.fromOrderItem(line(3));
      expect(q3.isValid, isTrue);
      expect(q3.quantity, 3);
      expect(q3.calories, 1560);
      expect(q3.protein, 126);
      expect(q3.carbs, 144);
      expect(q3.fat, 36);
      expect(q3.fiber, 18);

      final noFiber = MarketplaceDiaryLine.fromOrderItem(line(2, includeFiber: false));
      expect(noFiber.isValid, isTrue);
      expect(noFiber.fiber, isNull);
    });

    test('MarketplaceDiaryLine handles zero and invalid quantities safely', () {
      for (final badQty in [0, -2, null, 'abc', double.nan, double.infinity]) {
        final parsed = MarketplaceDiaryLine.fromOrderItem({
          'name': 'Bad line',
          'quantity': badQty,
          'nutrition': {'calories': 500, 'protein': 30, 'carbs': 40, 'fat': 10, 'fiber': 5},
        });
        expect(parsed.isValid, isFalse, reason: 'Expected invalid for qty=$badQty');
        expect(parsed.quantity, 0);
        expect(parsed.calories, 0);
      }

      final totals = MarketplaceDiaryLine.sumTotals([
        MarketplaceDiaryLine.fromOrderItem({
          'name': 'Valid',
          'quantity': 2,
          'nutrition': {'calories': 520, 'protein': 42, 'carbs': 48, 'fat': 12, 'fiber': 6},
        }),
        MarketplaceDiaryLine.fromOrderItem({
          'name': 'Invalid',
          'quantity': 0,
          'nutrition': {'calories': 500, 'protein': 30, 'carbs': 40, 'fat': 10, 'fiber': 5},
        }),
      ]);
      expect(totals.isValid, isTrue);
      expect(totals.calories, 1040);
      expect(totals.protein, 84);
      expect(totals.carbs, 96);
      expect(totals.fat, 24);
      expect(totals.fiber, 12);

      final onlyInvalid = MarketplaceDiaryLine.sumTotals([
        MarketplaceDiaryLine.fromOrderItem({'name': 'Zero', 'quantity': 0}),
      ]);
      expect(onlyInvalid.isValid, isFalse);
    });
  });

  group('MarketplaceScreen widget behavior', () {
    final sampleRestaurants = [
      {
        'id': 1,
        'name': 'Protein Kitchen',
        'cuisine': 'High Protein / Fitness Meals',
        'description': 'Macro-friendly bowls and lean protein meals.',
        'is_open': true,
        'menu_items': [
          {
            'id': 10,
            'name': 'Grilled Chicken Bowl',
            'description': 'Freshly prepared single-serving meal. Nutrition values are estimated.',
            'price_paise': 21900,
            'nutrition': {'calories': 520, 'protein': 42, 'carbs': 48, 'fat': 12, 'fiber': 6},
            'nutrition_status': 'estimated',
            'diet': 'non_vegetarian',
            'ingredients': ['chicken', 'rice'],
            'allergens': [],
            'is_available': true,
            'prep_minutes': 20,
          },
        ],
      },
    ];

    testWidgets('guest user sees public demo restaurants without auth error', (tester) async {
      final api = _fakeApi((method, uri, body) async {
        if (uri.path.endsWith('/restaurants')) {
          return NutriRawHttpResponse(statusCode: 200, body: jsonEncode(sampleRestaurants));
        }
        fail('Guest load should not call protected endpoint: ${uri.path}');
      });

      await tester.pumpWidget(_wrap(MarketplaceScreen(api: api)));
      await tester.pumpAndSettle();

      expect(find.text(NsCopy.marketplaceTitle), findsOneWidget);
      expect(find.text(NsCopy.marketplaceSignInBtn), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Protein Kitchen'), 300);
      expect(find.text('Protein Kitchen'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Grilled Chicken Bowl'), 200);
      expect(find.text('Grilled Chicken Bowl'), findsOneWidget);
      expect(find.text(NsCopy.marketplaceUnavailable), findsNothing);

      // Customer-facing branding must never show internal demo/fictional labels.
      final allTexts = tester.widgetList<Text>(find.byType(Text)).map((t) => (t.data ?? '').toLowerCase());
      for (final text in allTexts) {
        expect(text, isNot(contains('demo')));
        expect(text, isNot(contains('fictional')));
        expect(text, isNot(contains('sample restaurant')));
      }
    });

    testWidgets('customer can add dish to cart, increment quantity, and see subtotal', (tester) async {
      final api = _fakeApi((method, uri, body) async {
        if (uri.path.endsWith('/restaurants')) {
          return NutriRawHttpResponse(statusCode: 200, body: jsonEncode(sampleRestaurants));
        }
        return const NutriRawHttpResponse(statusCode: 200, body: '{"items": []}');
      });

      await tester.pumpWidget(_wrap(MarketplaceScreen(api: api)));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.byIcon(Icons.add_shopping_cart), 300);
      await tester.ensureVisible(find.byIcon(Icons.add_shopping_cart));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add_shopping_cart));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.textContaining('₹219 × 1 = ₹219'), 300);
      expect(find.text(NsCopy.marketplaceCart), findsOneWidget);
      expect(find.textContaining('₹219 × 1 = ₹219'), findsOneWidget);

      await tester.scrollUntilVisible(find.byIcon(Icons.add_circle_outline), 200);
      await tester.ensureVisible(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.textContaining('₹219 × 2 = ₹438'), 200);
      expect(find.textContaining('₹219 × 2 = ₹438'), findsOneWidget);
    });

    testWidgets('owner dashboard shows KPI cards and menu items for authenticated owner', (tester) async {
      store['access_token'] = 'test-token';
      store['user_id'] = '2';
      nutri.user = const NutriUser(id: 2, email: 'owner@example.test', fullName: 'Owner');

      final api = _fakeApi((method, uri, body) async {
        if (uri.path.endsWith('/restaurants')) {
          return NutriRawHttpResponse(statusCode: 200, body: jsonEncode(sampleRestaurants));
        }
        if (uri.path.endsWith('/restaurant/orders')) {
          return NutriRawHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'restaurant': {'id': 1, 'name': 'Protein Kitchen', 'is_open': true},
              'items': [
                {
                  'id': 5,
                  'order_number': 'SM-00005',
                  'status': 'PLACED',
                  'restaurant_name': 'Protein Kitchen',
                  'customer_name': 'Demo Customer',
                  'total_paise': 21900,
                  'payment_status': 'DEMO_AUTHORIZED',
                  'items': [
                    {'name': 'Grilled Chicken Bowl', 'quantity': 1},
                  ],
                },
              ],
            }),
          );
        }
        if (uri.path.endsWith('/marketplace/orders')) {
          return const NutriRawHttpResponse(statusCode: 200, body: '{"items": []}');
        }
        if (uri.path.endsWith('/restaurant/dashboard')) {
          return NutriRawHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'restaurant': {'id': 1, 'name': 'Protein Kitchen', 'is_open': true},
              'total_orders': 4,
              'pending_orders': 1,
              'completed_orders': 3,
              'completed_food_subtotal_paise': 60000,
              'platform_commission_paise': 6000,
              'restaurant_proceeds_paise': 54000,
            }),
          );
        }
        if (uri.path.endsWith('/restaurant/menu')) {
          return NutriRawHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'restaurant': {'id': 1, 'name': 'Protein Kitchen', 'is_open': true},
              'items': sampleRestaurants.first['menu_items'],
            }),
          );
        }
        return const NutriRawHttpResponse(statusCode: 404, body: '{"detail": "Not found"}');
      });

      await tester.pumpWidget(_wrap(MarketplaceScreen(api: api)));
      await tester.pumpAndSettle();

      await tester.tap(find.text(NsCopy.marketplaceOrders));
      await tester.pumpAndSettle();

      expect(find.text(NsCopy.marketplaceOwnerDashboard), findsOneWidget);
      expect(find.text('₹600'), findsOneWidget);
      expect(find.text('₹60'), findsOneWidget);
      expect(find.text('₹540'), findsOneWidget);
      expect(find.text(NsCopy.marketplaceAddDish), findsOneWidget);
      await tester.scrollUntilVisible(find.textContaining('SM-00005'), 300);
      expect(find.textContaining('SM-00005'), findsOneWidget);
    });

    testWidgets('shows friendly error card when backend is unavailable', (tester) async {
      final api = _fakeApi((method, uri, body) async {
        return const NutriRawHttpResponse(statusCode: 503, body: '{"detail": "Service down"}');
      });

      await tester.pumpWidget(_wrap(MarketplaceScreen(api: api)));
      await tester.pumpAndSettle();

      expect(find.text(NsCopy.marketplaceUnavailable), findsOneWidget);
      expect(find.text(NsCopy.marketplaceRetry), findsOneWidget);
    });

    testWidgets('404 on marketplace routes shows actionable server settings card and hides false owner-unassigned copy', (tester) async {
      store['access_token'] = 'test-token';
      store['user_id'] = '2';
      nutri.user = const NutriUser(id: 2, email: 'owner@example.test', fullName: 'Owner');

      final api = _fakeApi((method, uri, body) async {
        return const NutriRawHttpResponse(statusCode: 404, body: '{"detail": "Not Found"}');
      });

      await tester.pumpWidget(_wrap(MarketplaceScreen(api: api)));
      await tester.pumpAndSettle();

      expect(find.text(NsCopy.marketplaceRouteMissingTitle), findsOneWidget);
      expect(find.text(NsCopy.marketplaceServerSettingsBtn), findsOneWidget);
      expect(find.text(NsCopy.marketplaceRetry), findsOneWidget);

      await tester.tap(find.text(NsCopy.marketplaceOrders));
      await tester.pumpAndSettle();

      expect(find.text(NsCopy.marketplaceRouteMissingTitle), findsOneWidget);
      expect(find.text(NsCopy.marketplaceOwnerUnassignedTitle), findsNothing);
      expect(find.text(NsCopy.marketplaceOwnerNotAssigned), findsNothing);
    });

    testWidgets('403 on owner tab shows clean unassigned-restaurant card without backend-unavailable error', (tester) async {
      store['access_token'] = 'test-token';
      store['user_id'] = '9';
      nutri.user = const NutriUser(id: 9, email: 'customer@example.test', fullName: 'Customer');

      final api = _fakeApi((method, uri, body) async {
        if (uri.path.endsWith('/restaurants')) {
          return NutriRawHttpResponse(statusCode: 200, body: jsonEncode(sampleRestaurants));
        }
        if (uri.path.endsWith('/restaurant/orders')) {
          return const NutriRawHttpResponse(
            statusCode: 403,
            body: '{"detail": "No active restaurant is assigned to this account."}',
          );
        }
        return const NutriRawHttpResponse(statusCode: 200, body: '{"items": []}');
      });

      await tester.pumpWidget(_wrap(MarketplaceScreen(api: api)));
      await tester.pumpAndSettle();

      await tester.tap(find.text(NsCopy.marketplaceOrders));
      await tester.pumpAndSettle();

      expect(find.text(NsCopy.marketplaceOwnerUnassignedTitle), findsOneWidget);
      expect(find.text(NsCopy.marketplaceSwitchAccountBtn), findsOneWidget);
      expect(find.text(NsCopy.marketplaceUnavailable), findsNothing);
      expect(find.text(NsCopy.marketplaceRouteMissingTitle), findsNothing);
    });

    testWidgets('diary review modal displays multiplied totals, sends exact payload once, and blocks duplicates', (tester) async {
      store['access_token'] = 'test-token';
      store['user_id'] = '1';
      nutri.user = const NutriUser(id: 1, email: 'cust@example.test', fullName: 'Customer');

      final diaryPosts = <Map<String, dynamic>>[];
      final deliveredOrder = {
        'id': 77,
        'order_number': 'SM-00077',
        'status': 'DELIVERED',
        'restaurant_id': 1,
        'restaurant_name': 'Protein Kitchen',
        'total_paise': 56700,
        'payment_status': 'DEMO_COMPLETED',
        'created_at': '2026-12-22T06:00:00+00:00',
        'items': [
          {
            'name': 'Grilled Chicken Bowl',
            'quantity': 2,
            'unit_price_paise': 21900,
            'nutrition_status': 'estimated',
            'nutrition': {'calories': 520, 'protein': 42, 'carbs': 48, 'fat': 12, 'fiber': 6},
          },
          {
            'name': 'Sprouts Salad',
            'quantity': 1,
            'unit_price_paise': 12900,
            'nutrition_status': 'estimated',
            'nutrition': {'calories': 210, 'protein': 14, 'carbs': 26, 'fat': 4, 'fiber': 8},
          },
          {
            'name': 'Corrupted Item',
            'quantity': 0,
            'unit_price_paise': 10000,
            'nutrition_status': 'estimated',
            'nutrition': {'calories': 300, 'protein': 10, 'carbs': 30, 'fat': 10, 'fiber': 2},
          },
        ],
        'timeline': [
          {'status': 'PLACED', 'created_at': '2026-12-22T06:00:00+00:00'},
          {'status': 'DELIVERED', 'created_at': '2026-12-22T06:20:00+00:00'},
        ],
      };

      final api = _fakeApi((method, uri, body) async {
        if (uri.path.endsWith('/restaurants')) {
          return NutriRawHttpResponse(statusCode: 200, body: jsonEncode(sampleRestaurants));
        }
        if (uri.path.endsWith('/marketplace/orders/77')) {
          return NutriRawHttpResponse(statusCode: 200, body: jsonEncode(deliveredOrder));
        }
        if (uri.path.endsWith('/marketplace/orders')) {
          return NutriRawHttpResponse(statusCode: 200, body: jsonEncode({'items': [deliveredOrder]}));
        }
        if (method == 'POST' && uri.path.endsWith('/api/v1/diary/entries')) {
          final decoded = jsonDecode(body!) as Map<String, dynamic>;
          diaryPosts.add(decoded);
          return NutriRawHttpResponse(
            statusCode: 201,
            body: jsonEncode({
              'id': diaryPosts.length,
              'user_id': 1,
              'client_id': decoded['client_id'],
              'entry_source': decoded['entry_source'],
              'date': '2026-12-22',
              'meal_type': decoded['meal_type'],
              'food_name': decoded['food_name'],
              'portion_unit': decoded['portion_unit'],
              'portion_quantity': decoded['portion_quantity'],
              'gram_weight_consumed': 100,
              'calories': decoded['calories'],
              'protein': decoded['protein'],
              'carbs': decoded['carbs'],
              'fat': decoded['fat'],
              'fiber': decoded['fiber'],
              'data_confidence': decoded['data_confidence'],
              'logged_at': '2026-12-22T06:25:00+00:00',
              'created_at': '2026-12-22T06:25:00+00:00',
              'updated_at': '2026-12-22T06:25:00+00:00',
            }),
          );
        }
        return const NutriRawHttpResponse(statusCode: 404, body: '{"detail": "Not found"}');
      });

      await tester.pumpWidget(_wrap(MarketplaceScreen(api: api)));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.textContaining('SM-00077'), 300);
      await tester.tap(find.textContaining('SM-00077'));
      await tester.pumpAndSettle();

      await tester.tap(find.text(NsCopy.marketplaceAddDiary));
      await tester.pumpAndSettle();

      // Modal shows multiplied line values (qty 2 -> 1040 kcal, qty 1 -> 210 kcal) and combined total (1250 kcal)
      expect(find.text(NsCopy.marketplaceDiaryReviewTitle), findsOneWidget);
      expect(find.textContaining('1040 kcal · 84g protein · 96g carbs · 24g fat · 12g fiber'), findsOneWidget);
      expect(find.textContaining('210 kcal · 14g protein · 26g carbs · 4g fat · 8g fiber'), findsOneWidget);
      expect(find.text(NsCopy.marketplaceDiaryInvalidQty), findsOneWidget);
      expect(find.textContaining('1250 kcal · 98g protein · 122g carbs · 28g fat · 20g fiber'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, NsCopy.marketplaceAddDiary));
      await tester.pumpAndSettle();

      // Invalid qty=0 line skipped; valid lines sent once with exact multiplied macros and stable client_ids
      expect(diaryPosts.length, 2);
      expect(diaryPosts[0]['client_id'], 'smartmeal-order-77-item-0');
      expect(diaryPosts[0]['portion_quantity'], 2.0);
      expect(diaryPosts[0]['calories'], 1040.0);
      expect(diaryPosts[0]['protein'], 84.0);
      expect(diaryPosts[0]['carbs'], 96.0);
      expect(diaryPosts[0]['fat'], 24.0);
      expect(diaryPosts[0]['fiber'], 12.0);
      expect(diaryPosts[1]['client_id'], 'smartmeal-order-77-item-1');
      expect(diaryPosts[1]['portion_quantity'], 1.0);
      expect(diaryPosts[1]['calories'], 210.0);
      expect(diaryPosts[1]['fiber'], 8.0);

      // Re-opening order dialog shows "Added to diary" disabled (duplicate prevention)
      await tester.tap(find.textContaining('SM-00077'));
      await tester.pumpAndSettle();
      expect(find.text(NsCopy.marketplaceDiaryAlreadyAdded), findsOneWidget);
    });
  });
}
