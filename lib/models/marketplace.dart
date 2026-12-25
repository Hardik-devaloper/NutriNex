String formatInr(int paise) {
  final rupees = paise / 100.0;
  if (paise % 100 == 0) {
    return '₹${rupees.round()}';
  }
  return '₹${rupees.toStringAsFixed(2)}';
}

String formatMacroValue(double value) {
  final rounded = (value * 100).round() / 100.0;
  if (rounded == rounded.roundToDouble()) {
    return '${rounded.round()}';
  }
  final text = rounded.toStringAsFixed(2);
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

double _cleanNutrient(dynamic value) {
  final parsed = value is num ? value.toDouble() : double.tryParse('${value ?? ''}');
  if (parsed == null || !parsed.isFinite || parsed < 0) {
    return 0.0;
  }
  return parsed;
}

double? _cleanNullableNutrient(dynamic value) {
  if (value == null) {
    return null;
  }
  final parsed = value is num ? value.toDouble() : double.tryParse('$value');
  if (parsed == null || !parsed.isFinite || parsed < 0) {
    return null;
  }
  return parsed;
}

double? _parseValidQuantity(dynamic raw) {
  final parsed = raw is num ? raw.toDouble() : double.tryParse('${raw ?? ''}');
  if (parsed == null || !parsed.isFinite || parsed <= 0) {
    return null;
  }
  return parsed;
}

double _round2(double value) => (value * 100).round() / 100.0;

/// Single-source-of-truth diary nutrition calculation for a marketplace order line.
///
/// The marketplace order API returns **per-serving** nutrition snapshots while
/// `POST /api/v1/diary/entries` stores `custom` entry macros verbatim (it does
/// not multiply by `portion_quantity`). Multiplying exactly once here keeps the
/// diary review modal and persisted diary entry in sync without double-counting.
class MarketplaceDiaryLine {
  const MarketplaceDiaryLine({
    required this.name,
    required this.nutritionStatus,
    required this.quantity,
    required this.isValid,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.fiber,
  });

  final String name;
  final String nutritionStatus;
  final double quantity;
  final bool isValid;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double? fiber;

  String get displayQuantity => formatMacroValue(quantity);

  String get summaryText {
    if (!isValid) {
      return '';
    }
    final parts = <String>[
      '${formatMacroValue(calories)} kcal',
      '${formatMacroValue(protein)}g protein',
      '${formatMacroValue(carbs)}g carbs',
      '${formatMacroValue(fat)}g fat',
      if (fiber != null) '${formatMacroValue(fiber!)}g fiber',
      nutritionStatus,
    ];
    return parts.join(' · ');
  }

  factory MarketplaceDiaryLine.fromOrderItem(Map<String, dynamic> item) {
    final name = (item['name'] as String?)?.trim().isNotEmpty == true
        ? (item['name'] as String).trim()
        : 'Restaurant meal';
    final status = (item['nutrition_status'] as String?)?.trim().isNotEmpty == true
        ? (item['nutrition_status'] as String).trim()
        : 'estimated';
    final qty = _parseValidQuantity(item['quantity']);
    if (qty == null) {
      return MarketplaceDiaryLine(
        name: name,
        nutritionStatus: status,
        quantity: 0,
        isValid: false,
        calories: 0,
        protein: 0,
        carbs: 0,
        fat: 0,
      );
    }
    final nutrition = (item['nutrition'] as Map?)?.cast<String, dynamic>() ?? const {};
    final baseCalories = _cleanNutrient(nutrition['calories'] ?? nutrition['kcal']);
    final baseProtein = _cleanNutrient(nutrition['protein']);
    final baseCarbs = _cleanNutrient(nutrition['carbs']);
    final baseFat = _cleanNutrient(nutrition['fat']);
    final baseFiber = _cleanNullableNutrient(nutrition['fiber']);

    return MarketplaceDiaryLine(
      name: name,
      nutritionStatus: status,
      quantity: qty,
      isValid: true,
      calories: _round2(baseCalories * qty),
      protein: _round2(baseProtein * qty),
      carbs: _round2(baseCarbs * qty),
      fat: _round2(baseFat * qty),
      fiber: baseFiber != null ? _round2(baseFiber * qty) : null,
    );
  }

  static MarketplaceDiaryLine sumTotals(List<MarketplaceDiaryLine> lines) {
    var calories = 0.0;
    var protein = 0.0;
    var carbs = 0.0;
    var fat = 0.0;
    var fiber = 0.0;
    var hasFiber = false;
    var validCount = 0;

    for (final line in lines) {
      if (!line.isValid) {
        continue;
      }
      validCount++;
      calories += line.calories;
      protein += line.protein;
      carbs += line.carbs;
      fat += line.fat;
      if (line.fiber != null) {
        hasFiber = true;
        fiber += line.fiber!;
      }
    }

    return MarketplaceDiaryLine(
      name: 'Total',
      nutritionStatus: 'estimated',
      quantity: validCount.toDouble(),
      isValid: validCount > 0,
      calories: _round2(calories),
      protein: _round2(protein),
      carbs: _round2(carbs),
      fat: _round2(fat),
      fiber: hasFiber ? _round2(fiber) : null,
    );
  }
}

class MarketplaceRestaurant {
  const MarketplaceRestaurant({
    required this.id,
    required this.name,
    required this.cuisine,
    required this.description,
    required this.isOpen,
    required this.items,
    this.locationLabel = '',
    this.logoUrl,
    this.isDemo = true,
    this.pickupEnabled = true,
    this.deliveryEnabled = false,
    this.prepMinutes = 25,
    this.minimumOrderPaise = 0,
  });

  final String id, name, cuisine, description, locationLabel;
  final String? logoUrl;
  final bool isOpen, isDemo, pickupEnabled, deliveryEnabled;
  final int prepMinutes, minimumOrderPaise;
  final List<MarketplaceDish> items;

  factory MarketplaceRestaurant.fromJson(Map<String, dynamic> j) => MarketplaceRestaurant(
    id: '${j['id']}',
    name: j['name'] as String? ?? '',
    cuisine: j['cuisine'] as String? ?? '',
    description: j['description'] as String? ?? '',
    locationLabel: j['location_label'] as String? ?? '',
    logoUrl: j['logo_url'] as String?,
    isDemo: j['is_demo'] as bool? ?? true,
    isOpen: j['is_open'] as bool? ?? false,
    pickupEnabled: j['pickup_enabled'] as bool? ?? true,
    deliveryEnabled: j['delivery_enabled'] as bool? ?? false,
    prepMinutes: (j['prep_minutes'] as num? ?? 25).toInt(),
    minimumOrderPaise: (j['minimum_order_paise'] as num? ?? 0).toInt(),
    items: ((j['menu_items'] ?? j['items']) as List? ?? [])
        .whereType<Map>()
        .map((e) => MarketplaceDish.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
  );
}

class MarketplaceDish {
  const MarketplaceDish({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.ingredients,
    required this.allergens,
    required this.available,
    required this.prepMinutes,
    required this.nutritionStatus,
    this.pricePaise,
    this.fiber = 0,
    this.diet = 'vegetarian',
    this.mealTypes = const [],
    this.restaurantId = '',
    this.restaurantName = '',
    this.allergySafetyStatus = 'not_checked',
    this.allergySafe = true,
    this.allergyWarnings = const [],
  });

  final String id, name, description, nutritionStatus, diet, restaurantId, restaurantName;
  final String allergySafetyStatus;
  final int price, calories, prepMinutes;
  final int? pricePaise;
  final double protein, carbs, fat, fiber;
  final List<String> ingredients, allergens, mealTypes, allergyWarnings;
  final bool available, allergySafe;

  int get effectivePricePaise => pricePaise ?? price * 100;

  bool get isVerifiedNutrition => nutritionStatus.toLowerCase() == 'verified';

  @override
  bool operator ==(Object other) => identical(this, other) || (other is MarketplaceDish && other.id == id);

  @override
  int get hashCode => id.hashCode;

  factory MarketplaceDish.fromJson(Map<String, dynamic> j) {
    final nutrition = (j['nutrition'] as Map?)?.cast<String, dynamic>() ?? j;
    List<String> strings(dynamic value) => value is List ? value.map((e) => '$e').toList() : const [];
    final rawPaise = j['price_paise'] is num ? (j['price_paise'] as num).round() : null;
    final priceRupees = rawPaise != null ? (rawPaise / 100).round() : (j['price'] as num? ?? 0).round();
    return MarketplaceDish(
      id: '${j['id']}',
      restaurantId: j['restaurant_id'] != null ? '${j['restaurant_id']}' : '',
      restaurantName: j['restaurant_name'] as String? ?? '',
      name: j['name'] as String? ?? '',
      description: j['description'] as String? ?? '',
      pricePaise: rawPaise ?? priceRupees * 100,
      price: priceRupees,
      calories: (nutrition['calories'] as num? ?? nutrition['kcal'] as num? ?? 0).round(),
      protein: (nutrition['protein'] as num? ?? 0).toDouble(),
      carbs: (nutrition['carbs'] as num? ?? 0).toDouble(),
      fat: (nutrition['fat'] as num? ?? 0).toDouble(),
      fiber: (nutrition['fiber'] as num? ?? 0).toDouble(),
      ingredients: strings(j['ingredients']),
      allergens: strings(j['allergens']),
      diet: j['diet'] as String? ?? 'vegetarian',
      mealTypes: strings(j['meal_types']),
      available: j['is_available'] as bool? ?? j['available'] as bool? ?? false,
      prepMinutes: (j['prep_minutes'] as num? ?? 0).toInt(),
      nutritionStatus: j['nutrition_status'] as String? ?? 'estimated',
      allergySafetyStatus: j['allergy_safety_status'] as String? ?? 'not_checked',
      allergySafe: j['allergy_safe'] as bool? ?? true,
      allergyWarnings: strings(j['allergy_warnings']),
    );
  }
}

class MarketplaceOrder {
  const MarketplaceOrder({
    required this.id,
    required this.status,
    required this.total,
    required this.restaurant,
    required this.items,
    this.orderNumber = '',
    this.restaurantId = '',
    this.fulfillment = 'pickup',
    this.subtotalPaise,
    this.totalPaise,
    this.paymentMethod = 'demo',
    this.paymentStatus = 'DEMO_AUTHORIZED',
    this.commissionPaise = 0,
    this.commissionStatus = 'pending',
    this.rejectionReason,
    this.customerName = '',
    this.customerPhone = '',
    this.instructions = '',
    this.createdAt,
    this.timeline = const [],
  });

  final String id, orderNumber, status, restaurant, restaurantId, fulfillment;
  final String paymentMethod, paymentStatus, commissionStatus;
  final String customerName, customerPhone, instructions;
  final String? rejectionReason;
  final int total, commissionPaise;
  final int? subtotalPaise, totalPaise;
  final DateTime? createdAt;
  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> timeline;

  int get effectiveTotalPaise => totalPaise ?? total * 100;
  String get displayOrderNumber => orderNumber.isNotEmpty ? orderNumber : 'Order $id';
  bool get isRefunded => paymentStatus == 'DEMO_REFUNDED';

  String get displayPaymentStatus {
    switch (paymentStatus) {
      case 'DEMO_AUTHORIZED':
        return 'Simulated · Authorized';
      case 'DEMO_COMPLETED':
        return 'Simulated · Completed';
      case 'DEMO_REFUNDED':
        return 'Simulated · Refunded';
      case 'DEMO_VOIDED':
        return 'Simulated · Voided';
      default:
        return paymentStatus.replaceAll('_', ' ');
    }
  }

  factory MarketplaceOrder.fromJson(Map<String, dynamic> j) {
    final rawTotalPaise = j['total_paise'] is num ? (j['total_paise'] as num).round() : null;
    final totalRupees = rawTotalPaise != null
        ? (rawTotalPaise / 100).round()
        : (j['total'] as num? ?? 0).round();
    return MarketplaceOrder(
      id: '${j['id']}',
      orderNumber: j['order_number'] as String? ?? '',
      status: j['status'] as String? ?? 'PLACED',
      restaurantId: j['restaurant_id'] != null ? '${j['restaurant_id']}' : '',
      restaurant: j['restaurant_name'] as String? ?? '',
      fulfillment: j['fulfillment'] as String? ?? 'pickup',
      subtotalPaise: j['subtotal_paise'] is num ? (j['subtotal_paise'] as num).round() : null,
      totalPaise: rawTotalPaise ?? totalRupees * 100,
      total: totalRupees,
      paymentMethod: j['payment_method'] as String? ?? 'demo',
      paymentStatus: j['payment_status'] as String? ?? 'DEMO_AUTHORIZED',
      commissionPaise: (j['commission_paise'] as num? ?? 0).toInt(),
      commissionStatus: j['commission_status'] as String? ?? 'pending',
      rejectionReason: j['rejection_reason'] as String?,
      customerName: j['customer_name'] as String? ?? '',
      customerPhone: j['customer_phone'] as String? ?? '',
      instructions: j['instructions'] as String? ?? '',
      createdAt: j['created_at'] is String ? DateTime.tryParse(j['created_at'] as String) : null,
      items: (j['items'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      timeline: (j['timeline'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
    );
  }
}
