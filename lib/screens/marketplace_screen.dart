import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/nutriscan_strings.dart';
import '../models/marketplace.dart';
import '../models/nutriscan_models.dart';
import '../services/nutriscan_api.dart';
import '../state/fit_state.dart';
import '../state/nutriscan_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';
import 'nutriscan/auth_sheet.dart';
import 'nutriscan/recipe_generator_screen.dart';

/// Standalone SmartMeal Marketplace route integrated with NutriScan AI auth,
/// recipe generation, and food diary APIs.
class MarketplaceScreen extends StatefulWidget {
  const MarketplaceScreen({super.key, this.api});

  /// Optional injected API client for widget testing.
  final NutriScanApi? api;

  @override
  State<MarketplaceScreen> createState() => _MarketplaceScreenState();
}

class _MarketplaceScreenState extends State<MarketplaceScreen> {
  static const List<String> _quickIngredients = [
    'Paneer',
    'Chicken',
    'Rice',
    'Egg',
    'Moong Dal',
    'Spinach',
    'Tomato',
    'Onion',
  ];

  static const List<String> _commonAllergens = [
    'dairy',
    'gluten',
    'egg',
    'peanuts',
    'tree_nuts',
    'soy',
  ];

  static const List<String> _mealOptions = ['Breakfast', 'Lunch', 'Dinner', 'Snacks'];
  static const List<String> _nutritionOptions = [
    'High Protein',
    'Balanced',
    'Lower Calorie',
    'Higher Fibre',
    'Vegetarian Protein',
    'Normal Meal',
  ];
  static const List<String> _cuisineOptions = [
    'Any cuisine',
    'South Indian',
    'North Indian',
    'Indian',
    'Continental',
  ];
  static const List<String> _dietOptions = [
    'Any diet',
    'Vegetarian',
    'Eggetarian',
    'Non Vegetarian',
    'Vegan',
  ];

  late final NutriScanApi _api = widget.api ?? NutriScanApi();
  final _ingredientCtrl = TextEditingController();
  final _excludeCtrl = TextEditingController();

  final _ingredients = <String>[];
  final _selectedAllergies = <String>{};
  final _excludedIngredients = <String>[];
  final _cart = <MarketplaceDish, int>{};
  final _restaurants = <MarketplaceRestaurant>[];
  final _orders = <MarketplaceOrder>[];
  final _recommendations = <Map<String, dynamic>>[];
  final _ownerMenu = <MarketplaceDish>[];
  final _diaryAddedOrderIds = <String>{};

  Map<String, dynamic>? _homeRecipe;
  String? _aiStatus;
  Map<String, dynamic> _dashboard = const {};
  String _ownerRestaurant = '';
  bool _ownerIsOpen = true;
  Timer? _refreshTimer;
  bool _loading = true;
  bool _busy = false;
  bool _restaurantMode = false;
  String? _pendingOrderKey;
  String _error = '';
  int? _errorStatus;
  bool _ownerUnassigned = false;
  String _meal = 'Lunch';
  String _nutrition = 'High Protein';
  String _cuisine = 'Any cuisine';
  String _diet = 'Any diet';
  int _budget = 250;

  @override
  void initState() {
    super.initState();
    final profileAllergies = nutri.profile?.allergies ?? const [];
    for (final a in profileAllergies) {
      final clean = a.trim().toLowerCase();
      if (clean.isNotEmpty) {
        _selectedAllergies.add(clean);
      }
    }
    nutri.addListener(_onAuthChanged);
    _load();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted || _busy || _loading) {
        return;
      }
      if (_restaurantMode) {
        if (nutri.isAuthenticated) {
          _loadOwner(silent: true);
        }
      } else {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    nutri.removeListener(_onAuthChanged);
    _ingredientCtrl.dispose();
    _excludeCtrl.dispose();
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _onAuthChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
  }

  void _invalidateOrderKey() {
    _pendingOrderKey = null;
  }

  static String _restaurantImageAsset(MarketplaceRestaurant r) {
    final slug = r.name.toLowerCase();
    if (slug.contains('protein')) return 'assets/food/chicken-breast.webp';
    if (slug.contains('south indian')) return 'assets/food/lentils.webp';
    if (slug.contains('green bowl')) return 'assets/food/quinoa.webp';
    return 'assets/food/rice.webp';
  }

  static String _dishImageAsset(MarketplaceDish d) {
    const exact = <String, String>{
      'grilled chicken protein bowl': 'assets/food/chicken-breast.webp',
      'chicken rice bowl': 'assets/food/rice.webp',
      'egg protein meal': 'assets/food/egg.webp',
      'paneer protein bowl': 'assets/food/cottage-cheese.webp',
      'high protein chicken wrap': 'assets/food/tortilla.webp',
      'boiled egg meal': 'assets/food/egg-white.webp',
      'pesarattu': 'assets/food/brown-lentils.webp',
      'idli with sambar': 'assets/food/parboiled-rice.webp',
      'ragi dosa': 'assets/food/lentils.webp',
      'egg dosa': 'assets/food/egg.webp',
      'vegetable upma': 'assets/food/carrot.webp',
      'south indian veg meal': 'assets/food/rice.webp',
      'paneer power bowl': 'assets/food/cottage-cheese.webp',
      'millet vegetable bowl': 'assets/food/broccoli.webp',
      'chickpea protein salad': 'assets/food/chickpeas.webp',
      'mixed vegetable meal': 'assets/food/brown-long-grain-rice.webp',
      'healthy curd rice': 'assets/food/plain-yogurt.webp',
      'sprouts salad': 'assets/food/bean-sprouts.webp',
    };
    final hit = exact[d.name.trim().toLowerCase()];
    if (hit != null) return hit;
    final haystack = '${d.name} ${d.ingredients.join(' ')}'.toLowerCase();
    if (haystack.contains('chicken')) return 'assets/food/chicken-breast.webp';
    if (haystack.contains('paneer')) return 'assets/food/cottage-cheese.webp';
    if (haystack.contains('egg')) return 'assets/food/egg.webp';
    if (haystack.contains('chickpea')) return 'assets/food/chickpeas.webp';
    if (haystack.contains('sprout')) return 'assets/food/bean-sprouts.webp';
    if (haystack.contains('broccoli')) return 'assets/food/broccoli.webp';
    if (haystack.contains('spinach')) return 'assets/food/spinach.webp';
    if (haystack.contains('lentil') || haystack.contains('dal')) return 'assets/food/lentils.webp';
    if (haystack.contains('curd') || haystack.contains('yogurt')) return 'assets/food/plain-yogurt.webp';
    if (haystack.contains('quinoa')) return 'assets/food/quinoa.webp';
    if (haystack.contains('rice')) return 'assets/food/rice.webp';
    return 'assets/food/tomato.webp';
  }

  Widget _foodThumb(
    GymColors gc,
    String assetPath, {
    double size = 56,
    IconData fallbackIcon = Icons.restaurant,
    Color? fallbackColor,
  }) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        assetPath,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          color: gc.bgRaised2,
          child: Icon(fallbackIcon, color: fallbackColor ?? gc.sage),
        ),
      ),
    ),
  );

  void _setError(Object e, {bool ownerContext = false}) {
    final status = e is NutriApiException ? e.statusCode : null;
    if (ownerContext && status == 403) {
      setState(() {
        _ownerUnassigned = true;
        _ownerRestaurant = '';
        _ownerMenu.clear();
        _dashboard = const {};
        _orders.clear();
        _error = '';
        _errorStatus = null;
      });
      return;
    }
    setState(() {
      _error = '$e';
      _errorStatus = status;
      if (ownerContext) {
        _ownerUnassigned = false;
      }
    });
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = '';
        _errorStatus = null;
      });
    }
    try {
      final raw = await _api.marketplaceRequest(
        'GET',
        '/restaurants?include_menu=true',
        auth: false,
      );
      final list = (raw as List? ?? [])
          .whereType<Map>()
          .map((e) => MarketplaceRestaurant.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final loadedOrders = <MarketplaceOrder>[];
      if (nutri.isAuthenticated) {
        final history = await _api.marketplaceRequest('GET', '/orders');
        final rawOrders = (history is Map ? history['items'] as List? : history as List?) ?? const [];
        loadedOrders.addAll(
          rawOrders.whereType<Map>().map((e) => MarketplaceOrder.fromJson(Map<String, dynamic>.from(e))),
        );
      }
      if (mounted) {
        setState(() {
          _restaurants
            ..clear()
            ..addAll(list);
          _orders
            ..clear()
            ..addAll(loadedOrders);
          _error = '';
          _errorStatus = null;
        });
      }
    } catch (e) {
      if (mounted) {
        _setError(e);
      }
    }
    if (mounted && !silent) {
      setState(() => _loading = false);
    }
  }

  Future<void> _findMeals() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      if (nutri.isAuthenticated && _ingredients.isNotEmpty) {
        final result = await _api.marketplaceRequest(
          'POST',
          '/meal-recommendations',
          body: {
            'ingredients': _ingredients,
            'meal_type': _meal.toLowerCase(),
            'nutrition_preference': _nutrition.toLowerCase().replaceAll(' ', '_'),
            'cuisine': _cuisine,
            'diet': _diet.toLowerCase().replaceAll(' ', '_'),
            'max_price': _budget,
            'allergies': _selectedAllergies.toList(),
            'excluded_ingredients': _excludedIngredients,
          },
        );
        final values = (result is Map ? result['recommendations'] as List? : null) ?? const [];
        if (mounted) {
          setState(() {
            _recommendations
              ..clear()
              ..addAll(values.whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
            _homeRecipe = result is Map && result['home_recipe'] is Map
                ? Map<String, dynamic>.from(result['home_recipe'] as Map)
                : null;
            _aiStatus = result is Map ? result['ai_status'] as String? : null;
          });
        }
      } else {
        final result = await _api.marketplaceRequest(
          'POST',
          '/search',
          auth: false,
          body: {
            'ingredients': _ingredients,
            'meal_type': _meal.toLowerCase(),
            'nutrition_preference': _nutrition.toLowerCase().replaceAll(' ', '_'),
            'cuisine': _cuisine,
            'diet': _diet.toLowerCase().replaceAll(' ', '_'),
            'max_price': _budget,
            'allergies': _selectedAllergies.toList(),
            'excluded_ingredients': _excludedIngredients,
          },
        );
        final values = (result is Map ? result['items'] as List? : null) ?? const [];
        if (mounted) {
          setState(() {
            _recommendations
              ..clear()
              ..addAll(values.whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
            _homeRecipe = null;
            _aiStatus = null;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    }
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  Future<void> _addIngredient() async {
    _ingredientCtrl.clear();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(NsCopy.marketplaceAddIngredientTitle),
        content: TextField(
          controller: _ingredientCtrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(NsCopy.marketplaceCancel)),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _ingredientCtrl.text),
            child: const Text(NsCopy.marketplaceAdd),
          ),
        ],
      ),
    );
    final trimmed = value?.trim() ?? '';
    if (trimmed.isNotEmpty && trimmed.length <= 60) {
      if (!_ingredients.any((e) => e.toLowerCase() == trimmed.toLowerCase())) {
        setState(() => _ingredients.add(trimmed));
      }
    }
  }

  Future<void> _addExcludedIngredient() async {
    _excludeCtrl.clear();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(NsCopy.marketplaceExcludeHint),
        content: TextField(
          controller: _excludeCtrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(NsCopy.marketplaceCancel)),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _excludeCtrl.text),
            child: const Text(NsCopy.marketplaceAddExcluded),
          ),
        ],
      ),
    );
    final trimmed = value?.trim() ?? '';
    if (trimmed.isNotEmpty && trimmed.length <= 60) {
      if (!_excludedIngredients.any((e) => e.toLowerCase() == trimmed.toLowerCase())) {
        setState(() => _excludedIngredients.add(trimmed));
      }
    }
  }

  void _openRecipeStudio({GeneratedRecipe? recipe}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeCtx) => Scaffold(
          backgroundColor: routeCtx.gc.bg,
          body: AiRecipeGeneratorScreen(
            initialIngredients: List<String>.from(_ingredients),
            initialRecipe: recipe,
            onBack: () => Navigator.of(routeCtx).pop(),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmAndCheckout(MarketplaceRestaurant restaurant) async {
    if (!nutri.isAuthenticated) {
      await showNutriAuthSheet(context);
      if (!nutri.isAuthenticated || !mounted) {
        return;
      }
    }
    final items = _cart.entries.where((e) => restaurant.items.any((d) => d.id == e.key.id)).toList();
    if (items.isEmpty || _busy) {
      return;
    }
    final notesCtrl = TextEditingController();
    final subtotalPaise = items.fold<int>(0, (sum, e) => sum + e.key.effectivePricePaise * e.value);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(NsCopy.marketplaceDemoCheckoutTitle),
        content: SizedBox(
          width: 360,
          child: ListView(
            shrinkWrap: true,
            children: [
              Text(restaurant.name, style: AppTheme.f(15, weight: FontWeight.w800, color: ctx.gc.text)),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: ctx.gc.warn.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  NsCopy.marketplaceDemoCheckoutNotice,
                  style: AppTheme.f(12, weight: FontWeight.w600, color: ctx.gc.text),
                ),
              ),
              const SizedBox(height: 10),
              for (final entry in items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: Text('${entry.value} × ${entry.key.name}')),
                      Text(formatInr(entry.key.effectivePricePaise * entry.value)),
                    ],
                  ),
                ),
              const Divider(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(NsCopy.marketplaceSubtotal, style: TextStyle(fontWeight: FontWeight.w800)),
                  Text(formatInr(subtotalPaise), style: const TextStyle(fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: NsCopy.marketplaceInstructionsLabel,
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(NsCopy.marketplaceCancelAction),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(NsCopy.marketplacePlaceDemoOrder),
          ),
        ],
      ),
    );
    final instructions = notesCtrl.text.trim();
    notesCtrl.dispose();
    if (confirmed != true) {
      return;
    }
    await _checkout(restaurant, instructions: instructions);
  }

  Future<void> _checkout(MarketplaceRestaurant restaurant, {String instructions = ''}) async {
    final items = _cart.entries.where((e) => restaurant.items.any((d) => d.id == e.key.id)).toList();
    if (items.isEmpty || _busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final result = await _api.marketplaceRequest(
        'POST',
        '/orders',
        body: {
          'restaurant_id': int.tryParse(restaurant.id) ?? restaurant.id,
          'fulfillment': 'pickup',
          'payment_method': 'demo',
          'instructions': instructions,
          'idempotency_key': _pendingOrderKey ??= 'smartmeal-${DateTime.now().microsecondsSinceEpoch}',
          'items': [
            for (final e in items)
              {'menu_item_id': int.tryParse(e.key.id) ?? e.key.id, 'quantity': e.value},
          ],
        },
      );
      if (result is Map) {
        final order = MarketplaceOrder.fromJson(Map<String, dynamic>.from(result));
        if (mounted) {
          setState(() {
            _orders.removeWhere((o) => o.id == order.id);
            _orders.insert(0, order);
            _cart.clear();
            _invalidateOrderKey();
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text(NsCopy.marketplaceOrderPlaced)),
          );
        }
        await _load(silent: true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    }
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  void _addToCart(MarketplaceRestaurant restaurant, MarketplaceDish dish) {
    final otherRestaurant = _cart.keys.any(
      (item) => !restaurant.items.any((candidate) => candidate.id == item.id),
    );
    if (otherRestaurant) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(NsCopy.marketplaceSingleRestaurant)),
      );
      return;
    }
    setState(() {
      _invalidateOrderKey();
      _cart.update(dish, (n) => (n + 1).clamp(1, 20), ifAbsent: () => 1);
    });
  }

  void _updateCartQty(MarketplaceDish dish, int delta) {
    setState(() {
      _invalidateOrderKey();
      final next = (_cart[dish] ?? 0) + delta;
      if (next <= 0) {
        _cart.remove(dish);
      } else {
        _cart[dish] = next.clamp(1, 20);
      }
    });
  }

  Future<void> _loadOwner({bool silent = false}) async {
    if (!nutri.isAuthenticated) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '';
          _errorStatus = null;
          _ownerUnassigned = false;
          _ownerRestaurant = '';
          _ownerMenu.clear();
          _dashboard = const {};
        });
      }
      return;
    }
    if (!silent) {
      setState(() {
        _loading = true;
        _error = '';
        _errorStatus = null;
        _ownerUnassigned = false;
      });
    }
    try {
      final raw = await _api.marketplaceRequest('GET', '/restaurant/orders');
      final values = (raw is Map ? raw['items'] as List? : raw as List?) ?? const [];
      final summary = await _api.marketplaceRequest('GET', '/restaurant/dashboard');
      final menu = await _api.marketplaceRequest('GET', '/restaurant/menu');
      if (mounted) {
        final restMap = (raw is Map ? raw['restaurant'] as Map? : null);
        setState(() {
          _error = '';
          _errorStatus = null;
          _ownerUnassigned = false;
          _orders
            ..clear()
            ..addAll(
              values.whereType<Map>().map((e) => MarketplaceOrder.fromJson(Map<String, dynamic>.from(e))),
            );
          _dashboard = summary is Map ? Map<String, dynamic>.from(summary) : const {};
          _ownerRestaurant = (restMap?['name'] as String?) ?? '';
          _ownerIsOpen = restMap?['is_open'] as bool? ?? true;
          _ownerMenu
            ..clear()
            ..addAll(
              ((menu is Map ? menu['items'] as List? : null) ?? const []).whereType<Map>().map(
                (e) => MarketplaceDish.fromJson(Map<String, dynamic>.from(e)),
              ),
            );
        });
      }
    } catch (e) {
      if (mounted) {
        _setError(e, ownerContext: true);
      }
    }
    if (mounted && !silent) {
      setState(() => _loading = false);
    }
  }

  Future<void> _refresh() => _restaurantMode ? _loadOwner() : _load();

  Future<void> _showOrder(MarketplaceOrder order, {bool ownerView = false}) async {
    try {
      final path = ownerView ? '/restaurant/orders/${order.id}' : '/orders/${order.id}';
      final value = await _api.marketplaceRequest('GET', path);
      if (!mounted || value is! Map) {
        return;
      }
      final detail = MarketplaceOrder.fromJson(Map<String, dynamic>.from(value));
      final alreadyLogged = _diaryAddedOrderIds.contains(detail.id);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(detail.displayOrderNumber),
          content: SizedBox(
            width: 380,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(
                  '${detail.restaurant} · ${detail.status.replaceAll('_', ' ')}',
                  style: AppTheme.f(14, weight: FontWeight.w700, color: ctx.gc.text),
                ),
                const SizedBox(height: 4),
                Text(
                  '${NsCopy.marketplacePaymentDetails} (${detail.displayPaymentStatus})',
                  style: AppTheme.f(12, color: ctx.gc.textSecondary),
                ),
                if (detail.rejectionReason != null && detail.rejectionReason!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${NsCopy.marketplaceReason}: ${detail.rejectionReason}',
                    style: AppTheme.f(12.5, color: ctx.gc.danger),
                  ),
                ],
                if (ownerView && detail.customerName.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${NsCopy.marketplaceCustomerLabel}: ${detail.customerName}${detail.customerPhone.isNotEmpty ? ' · ${detail.customerPhone}' : ''}',
                    style: AppTheme.f(12.5, color: ctx.gc.text),
                  ),
                ],
                if (detail.instructions.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${NsCopy.marketplaceInstructionsLabel}: ${detail.instructions}',
                    style: AppTheme.f(12.5, color: ctx.gc.textSecondary),
                  ),
                ],
                const SizedBox(height: 10),
                Text(NsCopy.marketplaceOrderTimeline, style: kickerStyle(ctx.gc)),
                for (final event in detail.timeline)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.circle, size: 9, color: ctx.gc.accent),
                    title: Text('${event['status']}'.replaceAll('_', ' ')),
                    subtitle: Text(
                      [
                        if (event['created_at'] != null && '${event['created_at']}'.isNotEmpty)
                          '${event['created_at']}',
                        if (event['reason'] != null && '${event['reason']}'.isNotEmpty)
                          '${event['reason']}',
                      ].join(' · '),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(NsCopy.marketplaceItemsLabel, style: kickerStyle(ctx.gc)),
                const SizedBox(height: 4),
                for (final item in detail.items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '${item['quantity']} × ${item['name']}${item['unit_price_paise'] is num ? ' (${formatInr((item['unit_price_paise'] as num).round())})' : ''}',
                    ),
                  ),
                const Divider(),
                Text(
                  '${NsCopy.marketplaceSubtotal}: ${formatInr(detail.effectiveTotalPaise)}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
          actions: [
            if (!ownerView && detail.status == 'PLACED')
              TextButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  try {
                    await _api.marketplaceRequest('POST', '/orders/${detail.id}/cancel');
                    await _load();
                  } catch (e) {
                    if (mounted) {
                      setState(() => _error = '$e');
                    }
                  }
                },
                child: const Text(NsCopy.marketplaceCancelOrder),
              ),
            if (!ownerView && detail.status == 'DELIVERED' && !detail.isRefunded)
              TextButton.icon(
                onPressed: alreadyLogged
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _reviewAndAddOrderToDiary(detail);
                      },
                icon: Icon(alreadyLogged ? Icons.check : Icons.restaurant),
                label: Text(
                  alreadyLogged ? NsCopy.marketplaceDiaryAlreadyAdded : NsCopy.marketplaceAddDiary,
                ),
              ),
            if (ownerView && detail.status == 'DELIVERED' && !detail.isRefunded)
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _simulateRefund(detail);
                },
                icon: const Icon(Icons.undo),
                label: const Text(NsCopy.marketplaceRefundOrder),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(NsCopy.marketplaceClose)),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    }
  }

  Future<void> _reviewAndAddOrderToDiary(MarketplaceOrder order) async {
    if (order.status != 'DELIVERED' || order.isRefunded || _diaryAddedOrderIds.contains(order.id)) {
      return;
    }
    final lines = [
      for (final item in order.items) MarketplaceDiaryLine.fromOrderItem(item),
    ];
    final totals = MarketplaceDiaryLine.sumTotals(lines);
    var selectedMeal = _meal;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text(NsCopy.marketplaceDiaryReviewTitle),
          content: SizedBox(
            width: 360,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(NsCopy.marketplaceSelectMealType, style: kickerStyle(ctx.gc)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final m in _mealOptions)
                      ChoiceChip(
                        label: Text(m),
                        selected: selectedMeal == m,
                        onSelected: (_) => setLocal(() => selectedMeal = m),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final line in lines)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      line.isValid ? '${line.displayQuantity} × ${line.name}' : line.name,
                    ),
                    subtitle: Text(
                      line.isValid ? line.summaryText : NsCopy.marketplaceDiaryInvalidQty,
                      style: line.isValid ? null : TextStyle(color: ctx.gc.warn),
                    ),
                  ),
                if (totals.isValid) ...[
                  const Divider(),
                  Text(
                    NsCopy.marketplaceDiaryTotal,
                    style: AppTheme.f(13, weight: FontWeight.w800, color: ctx.gc.text),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      '${formatMacroValue(totals.calories)} kcal',
                      '${formatMacroValue(totals.protein)}g protein',
                      '${formatMacroValue(totals.carbs)}g carbs',
                      '${formatMacroValue(totals.fat)}g fat',
                      if (totals.fiber != null) '${formatMacroValue(totals.fiber!)}g fiber',
                    ].join(' · '),
                    style: AppTheme.f(12.5, weight: FontWeight.w700, color: ctx.gc.text),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text(NsCopy.marketplaceCancelAction),
            ),
            FilledButton(
              onPressed: totals.isValid ? () => Navigator.pop(ctx, true) : null,
              child: const Text(NsCopy.marketplaceAddDiary),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !totals.isValid) {
      return;
    }
    try {
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (!line.isValid) {
          continue;
        }
        await _api.createDiaryEntry(
          clientId: 'smartmeal-order-${order.id}-item-$i',
          entrySource: 'custom',
          mealType: selectedMeal.toLowerCase(),
          foodName: '${line.name} (marketplace order)',
          portionQuantity: line.quantity,
          portionUnit: 'serving(s)',
          calories: line.calories,
          protein: line.protein,
          carbs: line.carbs,
          fat: line.fat,
          fiber: line.fiber,
          dataConfidence: 'restaurant_${line.nutritionStatus}',
        );
      }
      if (mounted) {
        setState(() => _diaryAddedOrderIds.add(order.id));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(NsCopy.marketplaceDiaryAdded)),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    }
  }

  Future<void> _simulateRefund(MarketplaceOrder order) async {
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(NsCopy.marketplaceRefundTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(NsCopy.marketplaceRefundNotice),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: NsCopy.marketplaceReason,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(NsCopy.marketplaceCancel)),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, reasonCtrl.text.trim()),
            child: const Text(NsCopy.marketplaceConfirmAction),
          ),
        ],
      ),
    );
    reasonCtrl.dispose();
    if (reason == null || reason.length < 3) {
      return;
    }
    try {
      await _api.marketplaceRequest(
        'POST',
        '/restaurant/orders/${order.id}/refund',
        body: {'reason': reason},
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(NsCopy.marketplaceRefundSuccess)),
        );
      }
      await _loadOwner();
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    }
  }

  Future<void> _ownerTransition(MarketplaceOrder order, String status) async {
    String? reason;
    if (status == 'REJECTED') {
      final controller = TextEditingController();
      reason = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text(NsCopy.marketplaceRejectOrder),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(labelText: NsCopy.marketplaceReason),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(NsCopy.marketplaceCancel)),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text(NsCopy.marketplaceReject),
            ),
          ],
        ),
      );
      controller.dispose();
      if (reason == null || reason.trim().isEmpty) {
        return;
      }
    }
    try {
      await _api.marketplaceRequest(
        'PATCH',
        '/restaurant/orders/${order.id}/status',
        body: {'status': status, 'reason': ?reason},
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(NsCopy.marketplaceStatusUpdated)),
        );
      }
      await _loadOwner();
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    }
  }

  Future<void> _editPrice(MarketplaceDish dish) async {
    final controller = TextEditingController(text: '${dish.price}');
    final value = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${NsCopy.marketplaceDishPrice} · ${dish.name}'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(prefixText: '₹'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(NsCopy.marketplaceCancel)),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(controller.text)),
            child: const Text(NsCopy.marketplaceSave),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value <= 0) {
      return;
    }
    try {
      await _api.marketplaceRequest(
        'PATCH',
        '/restaurant/menu/${dish.id}/price',
        body: {'price_paise': value * 100},
      );
      await _loadOwner();
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    }
  }

  Future<void> _openDishEditor({MarketplaceDish? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final priceCtrl = TextEditingController(text: existing != null ? '${existing.price}' : '150');
    final ingCtrl = TextEditingController(text: existing?.ingredients.join(', ') ?? '');
    final allCtrl = TextEditingController(text: existing?.allergens.join(', ') ?? '');
    final calCtrl = TextEditingController(text: existing != null ? '${existing.calories}' : '350');
    final proCtrl = TextEditingController(
      text: existing != null ? existing.protein.toStringAsFixed(0) : '18',
    );
    final carbCtrl = TextEditingController(
      text: existing != null ? existing.carbs.toStringAsFixed(0) : '40',
    );
    final fatCtrl = TextEditingController(
      text: existing != null ? existing.fat.toStringAsFixed(0) : '10',
    );
    final fibCtrl = TextEditingController(
      text: existing != null ? existing.fiber.toStringAsFixed(0) : '5',
    );
    final prepCtrl = TextEditingController(text: existing != null ? '${existing.prepMinutes}' : '20');
    var diet = existing?.diet ?? 'vegetarian';

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? NsCopy.marketplaceAddDish : NsCopy.marketplaceEditDish),
          content: SizedBox(
            width: 380,
            child: ListView(
              shrinkWrap: true,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: NsCopy.marketplaceDishName),
                ),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: NsCopy.marketplaceDishDesc),
                ),
                TextField(
                  controller: priceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: NsCopy.marketplaceDishPrice, prefixText: '₹'),
                ),
                TextField(
                  controller: ingCtrl,
                  decoration: const InputDecoration(labelText: NsCopy.marketplaceDishIngredients),
                ),
                TextField(
                  controller: allCtrl,
                  decoration: const InputDecoration(labelText: NsCopy.marketplaceDishAllergens),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: calCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: NsCopy.marketplaceDishCalories),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: proCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: NsCopy.marketplaceDishProtein),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: carbCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: NsCopy.marketplaceDishCarbs),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: fatCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: NsCopy.marketplaceDishFat),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: fibCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: NsCopy.marketplaceDishFiber),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: prepCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: NsCopy.marketplaceDishPrep),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final d in const ['vegetarian', 'vegan', 'eggitarian', 'non_vegetarian'])
                      ChoiceChip(
                        label: Text(d.replaceAll('_', ' ')),
                        selected: diet == d,
                        onSelected: (_) => setLocal(() => diet = d),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text(NsCopy.marketplaceCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(NsCopy.marketplaceSave),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      final name = nameCtrl.text.trim();
      final price = int.tryParse(priceCtrl.text.trim()) ?? 0;
      if (name.length >= 2 && price > 0) {
        final body = {
          'name': name,
          'description': descCtrl.text.trim(),
          'price_paise': price * 100,
          'ingredients': ingCtrl.text
              .split(',')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList(),
          'allergens': allCtrl.text
              .split(',')
              .map((s) => s.trim().toLowerCase())
              .where((s) => s.isNotEmpty)
              .toList(),
          'nutrition': {
            'calories': double.tryParse(calCtrl.text.trim()) ?? 0,
            'protein': double.tryParse(proCtrl.text.trim()) ?? 0,
            'carbs': double.tryParse(carbCtrl.text.trim()) ?? 0,
            'fat': double.tryParse(fatCtrl.text.trim()) ?? 0,
            'fiber': double.tryParse(fibCtrl.text.trim()) ?? 0,
          },
          'nutrition_status': existing?.nutritionStatus ?? 'estimated',
          'diet': diet,
          'meal_types': existing?.mealTypes.isNotEmpty == true ? existing!.mealTypes : ['lunch', 'dinner'],
          'prep_minutes': (int.tryParse(prepCtrl.text.trim()) ?? 20).clamp(1, 180),
        };
        try {
          if (existing == null) {
            await _api.marketplaceRequest('POST', '/restaurant/menu', body: body);
          } else {
            await _api.marketplaceRequest('PATCH', '/restaurant/menu/${existing.id}', body: body);
          }
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text(NsCopy.marketplaceDishSaved)),
            );
          }
          await _loadOwner();
        } catch (e) {
          if (mounted) {
            setState(() => _error = '$e');
          }
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(NsCopy.marketplaceDishName)),
        );
      }
    }

    nameCtrl.dispose();
    descCtrl.dispose();
    priceCtrl.dispose();
    ingCtrl.dispose();
    allCtrl.dispose();
    calCtrl.dispose();
    proCtrl.dispose();
    carbCtrl.dispose();
    fatCtrl.dispose();
    fibCtrl.dispose();
    prepCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Scaffold(
      backgroundColor: gc.bg,
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 36),
                  children: [
                    Row(
                      children: [
                        IconButton(onPressed: fit.popRoute, icon: const Icon(Icons.arrow_back)),
                        Expanded(
                          child: Text(
                            NsCopy.marketplaceTitle,
                            style: AppTheme.f(22, weight: FontWeight.w800, color: gc.text),
                          ),
                        ),
                        IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: gc.bgRaised,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: gc.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            NsCopy.marketplaceTagline,
                            style: AppTheme.f(17, weight: FontWeight.w800, color: gc.text),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: gc.sage.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Text(
                              NsCopy.marketplaceDemoLabel,
                              style: AppTheme.f(11, weight: FontWeight.w700, color: gc.text),
                            ),
                          ),
                          const SizedBox(height: 14),
                          SegmentedButton<bool>(
                            segments: const [
                              ButtonSegment(
                                value: false,
                                label: Text(NsCopy.marketplaceDiscover),
                                icon: Icon(Icons.search),
                              ),
                              ButtonSegment(
                                value: true,
                                label: Text(NsCopy.marketplaceOrders),
                                icon: Icon(Icons.storefront),
                              ),
                            ],
                            selected: {_restaurantMode},
                            onSelectionChanged: (v) {
                              setState(() => _restaurantMode = v.first);
                              if (v.first) {
                                _loadOwner();
                              } else {
                                _load();
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    if (_error.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Card(
                          color: gc.bgRaised,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(Icons.cloud_off, color: gc.warn),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _errorStatus == 404
                                                ? NsCopy.marketplaceRouteMissingTitle
                                                : NsCopy.marketplaceUnavailable,
                                            style: AppTheme.f(14.5, weight: FontWeight.w800, color: gc.text),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            _errorStatus == 404
                                                ? NsCopy.marketplaceRouteMissingBody
                                                : _error,
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTheme.f(12.5, color: gc.textSecondary),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    FilledButton.tonal(
                                      onPressed: _refresh,
                                      child: const Text(NsCopy.marketplaceRetry),
                                    ),
                                    if (_errorStatus == 404)
                                      OutlinedButton(
                                        onPressed: () async {
                                          await showNutriAuthSheet(context);
                                          if (mounted) {
                                            _refresh();
                                          }
                                        },
                                        child: const Text(NsCopy.marketplaceServerSettingsBtn),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_restaurantMode) ..._ownerDashboard(gc) else ..._discovery(gc),
                  ],
                ),
              ),
      ),
    );
  }

  List<Widget> _discovery(GymColors gc) {
    final totalCartPaise = _cart.entries.fold<int>(0, (sum, e) => sum + e.key.effectivePricePaise * e.value);
    final anyDishShown = _restaurants.any(
      (r) => r.isOpen && r.items.any((d) => d.available && d.price <= _budget),
    );
    return [
      const SizedBox(height: 14),
      if (!nutri.isAuthenticated)
        Card(
          color: gc.bgRaised,
          child: ListTile(
            leading: Icon(Icons.person_outline, color: gc.accent),
            subtitle: const Text(NsCopy.marketplaceSignInOrderHint),
            trailing: FilledButton(
              onPressed: () async {
                await showNutriAuthSheet(context);
                if (nutri.isAuthenticated && mounted) {
                  _load();
                }
              },
              child: const Text(NsCopy.marketplaceSignInBtn),
            ),
          ),
        ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _openRecipeStudio,
              icon: const Icon(Icons.soup_kitchen_outlined),
              label: const Text(NsCopy.marketplaceCookAtHome),
            ),
          ),
        ],
      ),
      const SizedBox(height: 18),
      Text(NsCopy.marketplaceFindMeal, style: AppTheme.f(19, weight: FontWeight.w800, color: gc.text)),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final x in _ingredients)
            InputChip(
              label: Text(x),
              onDeleted: () => setState(() => _ingredients.remove(x)),
            ),
          ActionChip(
            avatar: const Icon(Icons.add, size: 17),
            label: const Text(NsCopy.marketplaceIngredient),
            onPressed: _addIngredient,
          ),
        ],
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final q in _quickIngredients)
            if (!_ingredients.any((e) => e.toLowerCase() == q.toLowerCase()))
              ActionChip(
                label: Text('+ $q', style: AppTheme.f(11.5, color: gc.textSecondary)),
                onPressed: () => setState(() => _ingredients.add(q)),
              ),
        ],
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          _select(NsCopy.marketplaceMealLabel, _meal, _mealOptions, (v) => _meal = v),
          _select(NsCopy.marketplaceNutritionLabel, _nutrition, _nutritionOptions, (v) => _nutrition = v),
          _select(NsCopy.marketplaceCuisineLabel, _cuisine, _cuisineOptions, (v) => _cuisine = v),
          _select(NsCopy.marketplaceDietLabel, _diet, _dietOptions, (v) => _diet = v),
        ],
      ),
      const SizedBox(height: 12),
      Text(NsCopy.marketplaceAllergiesKicker, style: kickerStyle(gc)),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final allergen in _commonAllergens)
            FilterChip(
              label: Text(allergen.replaceAll('_', ' ')),
              selected: _selectedAllergies.contains(allergen),
              onSelected: (on) => setState(() {
                if (on) {
                  _selectedAllergies.add(allergen);
                } else {
                  _selectedAllergies.remove(allergen);
                }
              }),
            ),
          for (final ex in _excludedIngredients)
            InputChip(
              label: Text(ex),
              onDeleted: () => setState(() => _excludedIngredients.remove(ex)),
            ),
          ActionChip(
            avatar: const Icon(Icons.block, size: 15),
            label: const Text(NsCopy.marketplaceAddExcluded),
            onPressed: _addExcludedIngredient,
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        NsCopy.marketplaceAllergyDisclaimer,
        style: AppTheme.f(11, color: gc.textSecondary),
      ),
      const SizedBox(height: 12),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('Budget up to ₹$_budget', style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text)),
          TextButton(
            onPressed: () => setState(() {
              _ingredients.clear();
              _excludedIngredients.clear();
              _meal = 'Lunch';
              _nutrition = 'High Protein';
              _cuisine = 'Any cuisine';
              _diet = 'Any diet';
              _budget = 250;
              _recommendations.clear();
              _homeRecipe = null;
              _aiStatus = null;
            }),
            child: const Text(NsCopy.marketplaceClearFilters),
          ),
        ],
      ),
      Slider(
        value: _budget.toDouble(),
        min: 100,
        max: 500,
        divisions: 8,
        label: '₹$_budget',
        onChanged: (v) => setState(() => _budget = v.round()),
      ),
      FilledButton.icon(
        onPressed: _busy ? null : _findMeals,
        icon: const Icon(Icons.auto_awesome),
        label: Text(_busy ? NsCopy.marketplaceFindingMatches : NsCopy.marketplaceFindMatches),
      ),
      if (_homeRecipe != null) _homeRecipeCard(gc, _homeRecipe!),
      if (_homeRecipe == null && _aiStatus != null && _aiStatus != 'ok')
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Card(
            color: gc.bgRaised,
            child: const ListTile(
              leading: Icon(Icons.info_outline),
              subtitle: Text(NsCopy.marketplaceAiUnavailable),
            ),
          ),
        ),
      if (_recommendations.isNotEmpty) ...[
        const SizedBox(height: 18),
        for (final item in _recommendations) _recommendationTile(gc, item),
      ],
      const SizedBox(height: 22),
      Text(NsCopy.marketplaceRestaurants, style: AppTheme.f(19, weight: FontWeight.w800, color: gc.text)),
      for (final r in _restaurants) _restaurantSection(gc, r),
      if (_restaurants.isNotEmpty && !anyDishShown)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            NsCopy.marketplaceNoMatchingDishes,
            style: AppTheme.f(13, color: gc.textSecondary),
          ),
        ),
      if (_restaurants.isEmpty && _error.isEmpty)
        const Padding(padding: EdgeInsets.all(24), child: Text(NsCopy.marketplaceNoRestaurants)),
      if (_cart.isNotEmpty) ..._cartSection(gc, totalCartPaise),
      if (_orders.isNotEmpty) ...[
        const SizedBox(height: 24),
        Text(NsCopy.marketplaceRecentOrders, style: AppTheme.f(19, weight: FontWeight.w800, color: gc.text)),
        const SizedBox(height: 6),
        for (final o in _orders.take(10))
          Card(
            color: gc.bgRaised,
            child: ListTile(
              leading: Icon(Icons.receipt_long, color: gc.accent),
              title: Text(
                '${o.displayOrderNumber} · ${o.restaurant}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${formatInr(o.effectiveTotalPaise)} · ${o.status.replaceAll('_', ' ')}${o.isRefunded ? ' (${NsCopy.marketplaceRefunded})' : ''}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _showOrder(o),
            ),
          ),
      ],
      const SizedBox(height: 18),
      Text(
        NsCopy.marketplaceDemoFooter,
        textAlign: TextAlign.center,
        style: AppTheme.f(11, color: gc.textSecondary),
      ),
    ];
  }

  Widget _homeRecipeCard(GymColors gc, Map<String, dynamic> raw) {
    final recipe = GeneratedRecipe.fromJson(raw);
    final macros = recipe.perServingMacros;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Card(
        color: gc.bgRaised,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.soup_kitchen, color: gc.sage),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      NsCopy.marketplaceAiHomeTitle,
                      style: AppTheme.f(12, weight: FontWeight.w700, color: gc.sage),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(recipe.title, style: AppTheme.f(16, weight: FontWeight.w800, color: gc.text)),
              if ((recipe.description ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(recipe.description!, style: AppTheme.f(12.5, color: gc.textSecondary)),
              ],
              if (macros != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Estimated per serving: ${(macros.calories ?? 0).round()} kcal · ${(macros.protein ?? 0).round()}g protein · ${(macros.carbs ?? 0).round()}g carbs · ${(macros.fat ?? 0).round()}g fat',
                  style: AppTheme.f(12, weight: FontWeight.w600, color: gc.text),
                ),
              ],
              if (recipe.safetyWarnings.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  recipe.safetyWarnings.join(' '),
                  style: AppTheme.f(11.5, color: gc.warn),
                ),
              ],
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _openRecipeStudio(recipe: recipe),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text(NsCopy.marketplaceOpenInStudio),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _recommendationTile(GymColors gc, Map<String, dynamic> item) {
    MarketplaceRestaurant? restaurant;
    MarketplaceDish? dish;
    final targetRestId = '${item['restaurant_id'] ?? ''}';
    final targetItemId = '${item['menu_item_id'] ?? item['id'] ?? ''}';
    for (final candidate in _restaurants) {
      if (candidate.id != targetRestId) {
        continue;
      }
      restaurant = candidate;
      for (final menuItem in candidate.items) {
        if (menuItem.id == targetItemId) {
          dish = menuItem;
          break;
        }
      }
      break;
    }
    final safetyStatus = item['allergy_safety_status'] as String? ?? 'not_checked';
    return Card(
      color: gc.bgRaised,
      child: ListTile(
        leading: Icon(Icons.auto_awesome, color: gc.accent),
        title: Text(item['name'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          [
            if ((restaurant?.name ?? item['restaurant_name'] ?? '').toString().isNotEmpty)
              '${restaurant?.name ?? item['restaurant_name']}',
            if (item['price_paise'] is num) formatInr((item['price_paise'] as num).round()),
            if ((item['reason'] ?? '').toString().isNotEmpty) '${item['reason']}',
            if (safetyStatus == 'unverified') NsCopy.marketplaceSafetyUnverified,
            if (safetyStatus == 'no_declared_match') NsCopy.marketplaceSafetyNoMatch,
          ].join(' · '),
        ),
        trailing: IconButton(
          onPressed: dish == null || restaurant == null ? null : () => _addToCart(restaurant!, dish!),
          icon: const Icon(Icons.add_shopping_cart),
        ),
      ),
    );
  }

  Widget _restaurantSection(GymColors gc, MarketplaceRestaurant r) {
    final matchingDishes = r.items.where((d) => r.isOpen && d.available && d.price <= _budget).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 6),
          child: Row(
            children: [
              _foodThumb(
                gc,
                _restaurantImageAsset(r),
                size: 48,
                fallbackIcon: Icons.storefront,
                fallbackColor: r.isOpen ? gc.sage : gc.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.name,
                      style: AppTheme.f(16, weight: FontWeight.w800, color: gc.text),
                    ),
                    Text(
                      '${r.cuisine} · ${r.isOpen ? NsCopy.marketplaceOpenBadge : NsCopy.marketplaceClosedBadge}',
                      style: AppTheme.f(12, color: gc.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Text(r.description, style: AppTheme.f(12, color: gc.textSecondary)),
        const SizedBox(height: 6),
        for (final d in matchingDishes) _dishTile(gc, r, d),
      ],
    );
  }

  Widget _dishTile(GymColors gc, MarketplaceRestaurant r, MarketplaceDish d) => Card(
    color: gc.bgRaised,
    child: ListTile(
      isThreeLine: true,
      leading: _foodThumb(gc, _dishImageAsset(d), size: 54),
      title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(
        '${formatInr(d.effectivePricePaise)} · ${d.calories} kcal · ${d.protein.toStringAsFixed(0)}g protein\n${d.description}\n${d.nutritionStatus} nutrition · ${d.prepMinutes} min · ${d.diet.replaceAll('_', ' ')}',
      ),
      trailing: IconButton(
        onPressed: () => _addToCart(r, d),
        icon: Icon(Icons.add_shopping_cart, color: gc.accent),
      ),
      onTap: () => _showDishSheet(r, d),
    ),
  );

  void _showDishSheet(MarketplaceRestaurant r, MarketplaceDish d) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
        child: ListView(
          shrinkWrap: true,
          children: [
            Row(
              children: [
                _foodThumb(ctx.gc, _dishImageAsset(d), size: 68),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(d.name, style: AppTheme.f(20, weight: FontWeight.w800, color: ctx.gc.text)),
                      const SizedBox(height: 4),
                      Text(
                        '${r.name} · ${NsCopy.marketplacePickupOnly} · ${d.prepMinutes} min',
                        style: AppTheme.f(13, color: ctx.gc.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (d.description.isNotEmpty) Text(d.description),
            const SizedBox(height: 10),
            Text(
              '${formatInr(d.effectivePricePaise)} · ${d.calories} kcal · Protein ${d.protein.toStringAsFixed(0)}g · Carbs ${d.carbs.toStringAsFixed(0)}g · Fat ${d.fat.toStringAsFixed(0)}g · Fiber ${d.fiber.toStringAsFixed(0)}g',
              style: AppTheme.f(13.5, weight: FontWeight.w700, color: ctx.gc.text),
            ),
            const SizedBox(height: 6),
            Text(
              '${NsCopy.marketplaceNutrition}: ${d.nutritionStatus}',
              style: AppTheme.f(12.5, color: ctx.gc.textSecondary),
            ),
            const SizedBox(height: 6),
            Text(
              '${NsCopy.marketplaceIngredients}: ${d.ingredients.isEmpty ? NsCopy.marketplaceNotProvided : d.ingredients.join(', ')}',
            ),
            const SizedBox(height: 4),
            Text(
              '${NsCopy.marketplaceAllergens}: ${d.allergens.isEmpty ? NsCopy.marketplaceNotProvided : d.allergens.join(', ')}',
            ),
            if (d.ingredients.isEmpty) ...[
              const SizedBox(height: 6),
              Text(NsCopy.marketplaceSafetyUnverified, style: AppTheme.f(12, color: ctx.gc.warn)),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _addToCart(r, d);
              },
              child: const Text(NsCopy.marketplaceAddToCart),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _cartSection(GymColors gc, int totalCartPaise) => [
    const SizedBox(height: 20),
    Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(NsCopy.marketplaceCart, style: AppTheme.f(19, weight: FontWeight.w800, color: gc.text)),
        TextButton(
          onPressed: () => setState(() {
            _cart.clear();
            _invalidateOrderKey();
          }),
          child: const Text(NsCopy.marketplaceClearCart),
        ),
      ],
    ),
    for (final entry in _cart.entries)
      Card(
        color: gc.bgRaised,
        child: ListTile(
          title: Text(entry.key.name, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
            '${formatInr(entry.key.effectivePricePaise)} × ${entry.value} = ${formatInr(entry.key.effectivePricePaise * entry.value)}',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                onPressed: () => _updateCartQty(entry.key, -1),
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text('${entry.value}', style: const TextStyle(fontWeight: FontWeight.w700)),
              IconButton(
                onPressed: () => _updateCartQty(entry.key, 1),
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
        ),
      ),
    const SizedBox(height: 6),
    Text(
      '${NsCopy.marketplaceSubtotal}: ${formatInr(totalCartPaise)}',
      style: AppTheme.f(16, weight: FontWeight.w800, color: gc.text),
    ),
    const SizedBox(height: 8),
    for (final r in _restaurants.where((r) => r.items.any((d) => _cart.keys.any((i) => i.id == d.id))))
      FilledButton.icon(
        onPressed: _busy ? null : () => _confirmAndCheckout(r),
        icon: const Icon(Icons.shopping_bag_outlined),
        label: Text(_busy ? NsCopy.marketplaceSubmitting : '${NsCopy.marketplacePlaceDemoOrder} · ${r.name}'),
      ),
  ];

  List<Widget> _ownerDashboard(GymColors gc) {
    if (!nutri.isAuthenticated) {
      return [
        const SizedBox(height: 20),
        Card(
          color: gc.bgRaised,
          child: ListTile(
            leading: Icon(Icons.lock_outline, color: gc.accent),
            subtitle: const Text(NsCopy.marketplaceSignInOrderHint),
            trailing: FilledButton(
              onPressed: () async {
                await showNutriAuthSheet(context);
                if (nutri.isAuthenticated && mounted) {
                  _loadOwner();
                }
              },
              child: const Text(NsCopy.marketplaceSignInBtn),
            ),
          ),
        ),
      ];
    }

    final totalOrders = (_dashboard['total_orders'] as num?)?.toInt() ?? 0;
    final pendingOrders = (_dashboard['pending_orders'] as num?)?.toInt() ?? 0;
    final completedOrders = (_dashboard['completed_orders'] as num?)?.toInt() ?? 0;
    final subtotalPaise = (_dashboard['completed_food_subtotal_paise'] as num?)?.toInt() ?? 0;
    final commissionPaise = (_dashboard['platform_commission_paise'] as num?)?.toInt() ?? 0;
    final proceedsPaise = (_dashboard['restaurant_proceeds_paise'] as num?)?.toInt() ?? 0;

    return [
      const SizedBox(height: 20),
      Text(NsCopy.marketplaceOwnerDashboard, style: AppTheme.f(20, weight: FontWeight.w800, color: gc.text)),
      if (_ownerRestaurant.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(
          '$_ownerRestaurant · ${_ownerIsOpen ? NsCopy.marketplaceOpenBadge : NsCopy.marketplaceClosedBadge}',
          style: AppTheme.f(13.5, weight: FontWeight.w600, color: gc.textSecondary),
        ),
      ] else if (_ownerUnassigned) ...[
        const SizedBox(height: 10),
        Card(
          color: gc.bgRaised,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  NsCopy.marketplaceOwnerUnassignedTitle,
                  style: AppTheme.f(15, weight: FontWeight.w800, color: gc.text),
                ),
                const SizedBox(height: 4),
                Text(
                  NsCopy.marketplaceOwnerUnassignedBody,
                  style: AppTheme.f(12.5, color: gc.textSecondary),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.tonal(
                      onPressed: _loadOwner,
                      child: const Text(NsCopy.marketplaceRetry),
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        await showNutriAuthSheet(context);
                        if (mounted) {
                          _loadOwner();
                        }
                      },
                      child: const Text(NsCopy.marketplaceSwitchAccountBtn),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
      if (_ownerRestaurant.isNotEmpty) ...[
        const SizedBox(height: 12),
        Row(
          children: [
            _kpiCard(gc, NsCopy.marketplaceTotalOrders, '$totalOrders'),
            const SizedBox(width: 8),
            _kpiCard(gc, NsCopy.marketplacePendingOrders, '$pendingOrders'),
            const SizedBox(width: 8),
            _kpiCard(gc, NsCopy.marketplaceCompletedOrders, '$completedOrders'),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _kpiCard(gc, NsCopy.marketplaceSalesSummary, formatInr(subtotalPaise)),
            const SizedBox(width: 8),
            _kpiCard(gc, NsCopy.marketplaceCommissionSummary, formatInr(commissionPaise)),
            const SizedBox(width: 8),
            _kpiCard(gc, NsCopy.marketplaceProceedsSummary, formatInr(proceedsPaise)),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _loadOwner,
              icon: const Icon(Icons.inbox),
              label: const Text(NsCopy.marketplaceRefreshIncoming),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                try {
                  await _api.marketplaceRequest(
                    'PATCH',
                    '/restaurant/open-status?is_open=${!_ownerIsOpen}',
                  );
                  await _loadOwner();
                } catch (e) {
                  if (mounted) {
                    setState(() => _error = '$e');
                  }
                }
              },
              icon: const Icon(Icons.storefront),
              label: Text(
                _ownerIsOpen ? NsCopy.marketplaceCloseRestaurant : NsCopy.marketplaceOpenRestaurant,
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => _openDishEditor(),
              icon: const Icon(Icons.add),
              label: const Text(NsCopy.marketplaceAddDish),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text(NsCopy.marketplaceMenuManagement, style: AppTheme.f(17, weight: FontWeight.w800, color: gc.text)),
        const SizedBox(height: 6),
        for (final dish in _ownerMenu)
          Card(
            color: gc.bgRaised,
            child: ListTile(
              title: Text(dish.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                '${formatInr(dish.effectivePricePaise)} · ${dish.calories} kcal · ${dish.nutritionStatus} nutrition',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: NsCopy.marketplaceEditDish,
                    onPressed: () => _openDishEditor(existing: dish),
                    icon: const Icon(Icons.tune),
                  ),
                  IconButton(
                    tooltip: NsCopy.marketplaceDishPrice,
                    onPressed: () => _editPrice(dish),
                    icon: const Icon(Icons.edit),
                  ),
                  Switch(
                    value: dish.available,
                    onChanged: (value) async {
                      try {
                        await _api.marketplaceRequest(
                          'PATCH',
                          '/restaurant/menu/${dish.id}/availability',
                          body: {'is_available': value},
                        );
                        await _loadOwner();
                      } catch (e) {
                        if (mounted) {
                          setState(() => _error = '$e');
                        }
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 18),
        Text(NsCopy.marketplaceOrderHistory, style: AppTheme.f(17, weight: FontWeight.w800, color: gc.text)),
        const SizedBox(height: 6),
        if (_orders.isEmpty)
          const Padding(padding: EdgeInsets.all(12), child: Text(NsCopy.marketplaceNoOwnerOrders)),
        for (final o in _orders)
          Card(
            color: gc.bgRaised,
            child: ListTile(
              title: Text(
                '${o.displayOrderNumber}${o.customerName.isNotEmpty ? ' · ${o.customerName}' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${o.status.replaceAll('_', ' ')} · ${formatInr(o.effectiveTotalPaise)}${o.isRefunded ? ' · ${NsCopy.marketplaceRefunded}' : ''}',
              ),
              onTap: () => _showOrder(o, ownerView: true),
              trailing: PopupMenuButton<String>(
                onSelected: (status) {
                  if (status == 'REFUND') {
                    _simulateRefund(o);
                  } else {
                    _ownerTransition(o, status);
                  }
                },
                itemBuilder: (_) => [
                  if (o.status == 'PLACED') ...const [
                    PopupMenuItem(value: 'ACCEPTED', child: Text(NsCopy.marketplaceAccept)),
                    PopupMenuItem(value: 'REJECTED', child: Text(NsCopy.marketplaceReject)),
                  ],
                  if (o.status == 'ACCEPTED')
                    const PopupMenuItem(value: 'PREPARING', child: Text(NsCopy.marketplacePreparing)),
                  if (o.status == 'PREPARING')
                    const PopupMenuItem(
                      value: 'READY_FOR_PICKUP',
                      child: Text(NsCopy.marketplaceReadyPickup),
                    ),
                  if (o.status == 'READY_FOR_PICKUP')
                    const PopupMenuItem(value: 'DELIVERED', child: Text(NsCopy.marketplaceCompletePickup)),
                  if (o.status == 'OUT_FOR_DELIVERY')
                    const PopupMenuItem(value: 'DELIVERED', child: Text(NsCopy.marketplaceMarkDelivered)),
                  if (o.status == 'DELIVERED' && !o.isRefunded)
                    const PopupMenuItem(value: 'REFUND', child: Text(NsCopy.marketplaceRefundOrder)),
                ],
              ),
            ),
          ),
      ],
    ];
  }

  Widget _kpiCard(GymColors gc, String label, String value) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: gc.bgRaised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: gc.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.f(10.5, weight: FontWeight.w600, color: gc.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: AppTheme.d(15, weight: FontWeight.w800, color: gc.text),
          ),
        ],
      ),
    ),
  );

  Widget _select(String label, String value, List<String> options, ValueChanged<String> change) =>
      PopupMenuButton<String>(
        onSelected: (v) => setState(() => change(v)),
        itemBuilder: (_) => [for (final v in options) PopupMenuItem(value: v, child: Text(v))],
        child: Chip(label: Text('$label: $value'), avatar: const Icon(Icons.expand_more, size: 17)),
      );
}
