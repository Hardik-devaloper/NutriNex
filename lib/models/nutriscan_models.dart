class NutriUser {
  const NutriUser({
    required this.id,
    required this.email,
    required this.fullName,
    this.emailVerified = false,
  });

  final int id;
  final String email;
  final String fullName;
  final bool emailVerified;

  factory NutriUser.fromJson(Map<String, dynamic> j) => NutriUser(
        id: (j['id'] as num?)?.toInt() ?? 0,
        email: (j['email'] as String?) ?? '',
        fullName: (j['full_name'] as String?) ?? '',
        emailVerified: j['email_verified'] as bool? ?? false,
      );
}

class AuthSessionInfo {
  const AuthSessionInfo({
    required this.id,
    this.deviceName,
    this.devicePlatform,
    required this.createdAt,
    required this.lastUsedAt,
    required this.expiresAt,
    this.isCurrent = false,
  });

  final String id;
  final String? deviceName;
  final String? devicePlatform;
  final DateTime createdAt;
  final DateTime lastUsedAt;
  final DateTime expiresAt;
  final bool isCurrent;

  factory AuthSessionInfo.fromJson(Map<String, dynamic> j) => AuthSessionInfo(
        id: (j['id'] as String?) ?? '',
        deviceName: j['device_name'] as String?,
        devicePlatform: j['device_platform'] as String?,
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.now(),
        lastUsedAt: DateTime.tryParse((j['last_used_at'] as String?) ?? '') ?? DateTime.now(),
        expiresAt: DateTime.tryParse((j['expires_at'] as String?) ?? '') ?? DateTime.now(),
        isCurrent: j['is_current'] as bool? ?? false,
      );
}

class NutriContractMappers {
  static const List<String> allowedDietaryPreferences = [
    'vegetarian',
    'vegan',
    'eggitarian',
    'omnivore',
    'pescatarian',
    'keto',
    'other',
  ];

  static const List<String> allowedFitnessGoals = [
    'weight_loss',
    'maintenance',
    'muscle_gain',
    'healthy_lifestyle',
  ];

  static const List<String> allowedActivityLevels = [
    'sedentary',
    'lightly_active',
    'moderately_active',
    'very_active',
  ];

  static const List<String> allowedGenders = [
    'male',
    'female',
    'other',
    'prefer_not_to_say',
  ];

  static String? validateAdultAge(int? age) {
    if (age == null || age < 18 || age > 120) {
      return 'Age must be between 18 and 120 years.';
    }
    return null;
  }

  static String normalizeMealType(String raw) {
    final cleaned = raw.trim().toLowerCase();
    return switch (cleaned) {
      'snacks' || 'snack' => 'snack',
      'breakfast' => 'breakfast',
      'lunch' => 'lunch',
      'dinner' => 'dinner',
      _ => 'snack',
    };
  }

  static String normalizeDietPreference(String? raw) {
    final cleaned = (raw ?? '').trim().toLowerCase();
    return switch (cleaned) {
      'non_veg' || 'non-veg' || 'nonveg' || 'omnivore' => 'omnivore',
      'eggetarian' || 'eggitarian' => 'eggitarian',
      'vegetarian' => 'vegetarian',
      'vegan' => 'vegan',
      'pescatarian' => 'pescatarian',
      'keto' => 'keto',
      'other' => 'other',
      _ => 'vegetarian',
    };
  }

  static String normalizeFitnessGoal(String? raw) {
    final cleaned = (raw ?? '').trim().toLowerCase();
    return switch (cleaned) {
      'lose_weight' || 'fat_loss' || 'weight_loss' => 'weight_loss',
      'maintain_weight' || 'maintain' || 'maintenance' => 'maintenance',
      'muscle_gain' => 'muscle_gain',
      'athletic_performance' || 'healthy_lifestyle' => 'healthy_lifestyle',
      _ => 'maintenance',
    };
  }

  static String normalizeActivityLevel(String? raw) {
    final cleaned = (raw ?? '').trim().toLowerCase();
    return allowedActivityLevels.contains(cleaned) ? cleaned : 'moderately_active';
  }

  static String normalizeGender(String? raw) {
    final cleaned = (raw ?? '').trim().toLowerCase();
    return allowedGenders.contains(cleaned) ? cleaned : 'prefer_not_to_say';
  }

  static String budgetTierFromInr(String? raw) {
    final cleaned = (raw ?? '').trim().toLowerCase();
    if (cleaned == 'budget' || cleaned == 'moderate' || cleaned == 'flexible') {
      return cleaned;
    }
    final numeric = double.tryParse(cleaned.replaceAll(RegExp(r'[^0-9.]'), ''));
    if (numeric == null) return 'moderate';
    if (numeric <= 150) return 'budget';
    if (numeric <= 400) return 'moderate';
    return 'flexible';
  }

  static String isoDateOnly(DateTime d) {
    final local = d;
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }
}

class NutriProfile {
  const NutriProfile({
    this.id = 0,
    this.userId = 0,
    this.age,
    this.heightCm,
    this.weightKg,
    this.gender,
    required this.dietaryPreference,
    required this.activityLevel,
    required this.fitnessGoal,
    this.allergies = const [],
    this.healthConditions = const [],
    this.healthDataConsent = false,
    this.bmi,
    this.bmiCategory,
    this.estimatedDailyCalories,
    this.onboardingCompleted = false,
  });

  final int id;
  final int userId;
  final int? age;
  final double? heightCm;
  final double? weightKg;
  final String? gender;
  final String dietaryPreference;
  final String activityLevel;
  final String fitnessGoal;
  final List<String> allergies;
  final List<String> healthConditions;
  final bool healthDataConsent;
  final double? bmi;
  final String? bmiCategory;
  final int? estimatedDailyCalories;
  final bool onboardingCompleted;

  factory NutriProfile.fromJson(Map<String, dynamic> j) => NutriProfile(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        age: (j['age'] as num?)?.toInt(),
        heightCm: (j['height_cm'] as num?)?.toDouble(),
        weightKg: (j['weight_kg'] as num?)?.toDouble(),
        gender: j['gender'] is String ? NutriContractMappers.normalizeGender(j['gender'] as String) : null,
        dietaryPreference:
            NutriContractMappers.normalizeDietPreference(j['dietary_preference'] as String?),
        activityLevel:
            NutriContractMappers.normalizeActivityLevel(j['activity_level'] as String?),
        fitnessGoal: NutriContractMappers.normalizeFitnessGoal(j['fitness_goal'] as String?),
        allergies: (j['allergies'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        healthConditions: (j['health_conditions'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        healthDataConsent: j['health_data_consent'] as bool? ?? false,
        bmi: (j['bmi'] as num?)?.toDouble(),
        bmiCategory: j['bmi_category'] as String?,
        estimatedDailyCalories: (j['estimated_daily_calories'] as num?)?.toInt(),
        onboardingCompleted: j['onboarding_completed'] as bool? ?? false,
      );
}

class CatalogPortion {
  const CatalogPortion({
    required this.id,
    required this.foodId,
    required this.unitName,
    required this.gramWeight,
    this.description,
    this.isDefault = false,
  });

  final int id;
  final int foodId;
  final String unitName;
  final double gramWeight;
  final String? description;
  final bool isDefault;

  factory CatalogPortion.fromJson(Map<String, dynamic> j) => CatalogPortion(
        id: (j['id'] as num?)?.toInt() ?? 0,
        foodId: (j['food_id'] as num?)?.toInt() ?? 0,
        unitName: (j['unit_name'] as String?) ?? '100g',
        gramWeight: (j['gram_weight'] as num?)?.toDouble() ?? 100.0,
        description: j['description'] as String?,
        isDefault: j['is_default'] as bool? ?? false,
      );
}

class CatalogFood {
  const CatalogFood({
    required this.id,
    required this.name,
    this.regionalName,
    required this.category,
    required this.dietaryType,
    required this.dataSource,
    this.sourceAttribution,
    required this.preparationType,
    required this.dataConfidence,
    required this.caloriesPer100g,
    required this.proteinPer100g,
    required this.carbsPer100g,
    required this.fatPer100g,
    this.fiberPer100g,
    this.sugarPer100g,
    this.sodiumMgPer100g,
    this.createdByUserId,
    this.portions = const [],
  });

  final int id;
  final String name;
  final String? regionalName;
  final String category;
  final String dietaryType;
  final String dataSource;
  final String? sourceAttribution;
  final String preparationType;
  final String dataConfidence;
  final double caloriesPer100g;
  final double proteinPer100g;
  final double carbsPer100g;
  final double fatPer100g;
  // Explicitly nullable so unknown micronutrients are never shown as 0.
  final double? fiberPer100g;
  final double? sugarPer100g;
  final double? sodiumMgPer100g;
  final int? createdByUserId;
  final List<CatalogPortion> portions;

  CatalogPortion get defaultPortion {
    for (final p in portions) {
      if (p.isDefault) return p;
    }
    if (portions.isNotEmpty) return portions.first;
    return CatalogPortion(
      id: 0,
      foodId: id,
      unitName: '100g',
      gramWeight: 100.0,
      description: '100g standard basis',
      isDefault: true,
    );
  }

  factory CatalogFood.fromJson(Map<String, dynamic> j) => CatalogFood(
        id: (j['id'] as num?)?.toInt() ?? 0,
        name: (j['name'] as String?) ?? '',
        regionalName: j['regional_name'] as String?,
        category: (j['category'] as String?) ?? 'Food',
        dietaryType: (j['dietary_type'] as String?) ?? 'vegetarian',
        dataSource: (j['data_source'] as String?) ?? 'ICMR_NIN_CURATED',
        sourceAttribution: j['source_attribution'] as String?,
        preparationType: (j['preparation_type'] as String?) ?? 'cooked_recipe',
        dataConfidence: (j['data_confidence'] as String?) ?? 'estimated',
        caloriesPer100g: (j['calories_per_100g'] as num?)?.toDouble() ?? 0,
        proteinPer100g: (j['protein_per_100g'] as num?)?.toDouble() ?? 0,
        carbsPer100g: (j['carbs_per_100g'] as num?)?.toDouble() ?? 0,
        fatPer100g: (j['fat_per_100g'] as num?)?.toDouble() ?? 0,
        fiberPer100g: (j['fiber_per_100g'] as num?)?.toDouble(),
        sugarPer100g: (j['sugar_per_100g'] as num?)?.toDouble(),
        sodiumMgPer100g: (j['sodium_mg_per_100g'] as num?)?.toDouble(),
        createdByUserId: (j['created_by_user_id'] as num?)?.toInt(),
        portions: (j['portions'] as List<dynamic>?)
                ?.map((e) => CatalogPortion.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );
}

class RecipeIngredientItem {
  const RecipeIngredientItem({
    required this.name,
    required this.quantity,
    required this.unit,
    this.gramWeight,
    this.preparationState = 'raw',
    this.isAvailable = true,
    this.isPantryStaple = false,
    this.isMissing = false,
    this.inCatalog = false,
    this.foodId,
    this.dataConfidence = 'estimated',
  });

  final String name;
  final double quantity;
  final String unit;
  final double? gramWeight;
  final String preparationState;
  final bool isAvailable;
  final bool isPantryStaple;
  final bool isMissing;
  final bool inCatalog;
  final int? foodId;
  final String dataConfidence;

  Map<String, dynamic> toJson() => {
        'name': name,
        'quantity': quantity,
        'unit': unit,
        'gram_weight': gramWeight,
        'preparation_state': preparationState,
        'is_available': isAvailable,
        'is_pantry_staple': isPantryStaple,
        'is_missing': isMissing,
        'in_catalog': inCatalog,
        'food_id': foodId,
        'data_confidence': dataConfidence,
      };

  factory RecipeIngredientItem.fromJson(Map<String, dynamic> j) => RecipeIngredientItem(
        name: (j['name'] as String?) ?? '',
        quantity: (j['quantity'] as num?)?.toDouble() ?? 1.0,
        unit: (j['unit'] as String?) ?? 'unit',
        gramWeight: (j['gram_weight'] as num?)?.toDouble(),
        preparationState: (j['preparation_state'] as String?) ?? 'raw',
        isAvailable: j['is_available'] as bool? ?? true,
        isPantryStaple: j['is_pantry_staple'] as bool? ?? false,
        isMissing: j['is_missing'] as bool? ?? false,
        inCatalog: j['in_catalog'] as bool? ?? false,
        foodId: (j['food_id'] as num?)?.toInt(),
        dataConfidence: (j['data_confidence'] as String?) ?? 'estimated',
      );
}

class MacroNumbers {
  const MacroNumbers({
    this.calories,
    this.protein,
    this.carbs,
    this.fat,
    this.fiber,
  });

  final double? calories;
  final double? protein;
  final double? carbs;
  final double? fat;
  final double? fiber;

  factory MacroNumbers.fromJson(Map<String, dynamic> j) => MacroNumbers(
        calories: (j['calories'] as num?)?.toDouble(),
        protein: (j['protein'] as num?)?.toDouble(),
        carbs: (j['carbs'] as num?)?.toDouble(),
        fat: (j['fat'] as num?)?.toDouble(),
        fiber: (j['fiber'] as num?)?.toDouble(),
      );
}

class GeneratedRecipe {
  const GeneratedRecipe({
    this.savedId,
    this.clientId,
    required this.title,
    this.description,
    required this.servings,
    this.prepTimeMinutes,
    this.cookTimeMinutes,
    this.cuisine,
    this.ingredients = const [],
    this.instructions = const [],
    this.perServingMacros,
    this.totalMacros,
    this.dataConfidence = 'estimated',
    this.isPartialEstimate = false,
    this.verifiedIngredientCount = 0,
    this.unresolvedIngredientCount = 0,
    this.unresolvedIngredients = const [],
    this.allergenSafe = true,
    this.dietarySafe = true,
    this.detectedAllergens = const [],
    this.safetyWarnings = const [],
    this.nutritionExplanation,
    this.estimatedCostInr,
    this.rawNutrition = const {},
    this.rawSafety = const {},
    this.updatedAt,
    this.deletedAt,
  });

  final int? savedId;
  final String? clientId;
  final String title;
  final String? description;
  final int servings;
  final int? prepTimeMinutes;
  final int? cookTimeMinutes;
  final String? cuisine;
  final List<RecipeIngredientItem> ingredients;
  final List<String> instructions;
  final MacroNumbers? perServingMacros;
  final MacroNumbers? totalMacros;
  final String dataConfidence;
  final bool isPartialEstimate;
  final int verifiedIngredientCount;
  final int unresolvedIngredientCount;
  final List<String> unresolvedIngredients;
  final bool allergenSafe;
  final bool dietarySafe;
  final List<String> detectedAllergens;
  final List<String> safetyWarnings;
  final String? nutritionExplanation;
  final String? estimatedCostInr;
  final Map<String, dynamic> rawNutrition;
  final Map<String, dynamic> rawSafety;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  List<RecipeIngredientItem> get missingIngredients =>
      ingredients.where((e) => e.isMissing || !e.isAvailable).toList();

  GeneratedRecipe copyWith({
    int? savedId,
    String? clientId,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) =>
      GeneratedRecipe(
        savedId: savedId ?? this.savedId,
        clientId: clientId ?? this.clientId,
        title: title,
        description: description,
        servings: servings,
        prepTimeMinutes: prepTimeMinutes,
        cookTimeMinutes: cookTimeMinutes,
        cuisine: cuisine,
        ingredients: ingredients,
        instructions: instructions,
        perServingMacros: perServingMacros,
        totalMacros: totalMacros,
        dataConfidence: dataConfidence,
        isPartialEstimate: isPartialEstimate,
        verifiedIngredientCount: verifiedIngredientCount,
        unresolvedIngredientCount: unresolvedIngredientCount,
        unresolvedIngredients: unresolvedIngredients,
        allergenSafe: allergenSafe,
        dietarySafe: dietarySafe,
        detectedAllergens: detectedAllergens,
        safetyWarnings: safetyWarnings,
        nutritionExplanation: nutritionExplanation,
        estimatedCostInr: estimatedCostInr,
        rawNutrition: rawNutrition,
        rawSafety: rawSafety,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: deletedAt ?? this.deletedAt,
      );

  Map<String, dynamic> toJson({DateTime? deletedAtOverride}) {
    final nutritionMap = rawNutrition.isNotEmpty
        ? rawNutrition
        : <String, dynamic>{
            if (perServingMacros?.calories != null) 'per_serving_calories': perServingMacros!.calories,
            if (perServingMacros?.protein != null) 'per_serving_protein': perServingMacros!.protein,
            if (perServingMacros?.carbs != null) 'per_serving_carbs': perServingMacros!.carbs,
            if (perServingMacros?.fat != null) 'per_serving_fat': perServingMacros!.fat,
            if (perServingMacros?.fiber != null) 'per_serving_fiber': perServingMacros!.fiber,
            if (totalMacros?.calories != null) 'calories': totalMacros!.calories,
            if (totalMacros?.protein != null) 'protein': totalMacros!.protein,
            if (totalMacros?.carbs != null) 'carbs': totalMacros!.carbs,
            if (totalMacros?.fat != null) 'fat': totalMacros!.fat,
            if (totalMacros?.fiber != null) 'fiber': totalMacros!.fiber,
            'data_confidence': dataConfidence,
          };
    final del = deletedAtOverride ?? deletedAt;
    return {
      if (savedId != null) 'id': savedId,
      if (clientId != null && clientId!.isNotEmpty) 'client_id': clientId,
      'title': title,
      'description': description,
      'servings': servings,
      'prep_time_minutes': prepTimeMinutes,
      'cook_time_minutes': cookTimeMinutes,
      'cuisine': cuisine,
      'ingredients': ingredients.map((e) => e.toJson()).toList(),
      'instructions': instructions,
      'nutrition': nutritionMap,
      'safety': rawSafety,
      'nutrition_explanation': nutritionExplanation,
      'estimated_cost_inr': estimatedCostInr,
      'updated_at': (updatedAt ?? DateTime.now()).toUtc().toIso8601String(),
      if (del != null) 'deleted_at': del.toUtc().toIso8601String(),
    };
  }

  static double? _completenessKnown(
    Map<String, dynamic> nutrition,
    String key, {
    int? divideBy,
  }) {
    final comp = nutrition[key] as Map<String, dynamic>?;
    if (comp == null) return null;
    if (divideBy != null && comp['per_serving_known_subtotal'] != null) {
      return (comp['per_serving_known_subtotal'] as num).toDouble();
    }
    final sub = (comp['known_subtotal'] as num?)?.toDouble();
    if (sub == null) return null;
    return divideBy != null && divideBy > 0 ? (sub / divideBy) : sub;
  }

  factory GeneratedRecipe.fromJson(Map<String, dynamic> j, {int? savedId}) {
    final nutrition = (j['nutrition'] as Map<String, dynamic>?) ?? const {};
    final safety = (j['safety'] as Map<String, dynamic>?) ?? const {};
    final servings = (j['servings'] as num?)?.toInt() ?? 2;
    final safeServings = servings > 0 ? servings : 1;

    final parsedIngredients = (j['ingredients'] as List<dynamic>?)
            ?.map((e) => RecipeIngredientItem.fromJson(e as Map<String, dynamic>))
            .toList() ??
        const <RecipeIngredientItem>[];

    final verifiedCount = (nutrition['verified_ingredient_count'] as num?)?.toInt() ??
        parsedIngredients.where((i) => i.inCatalog && i.gramWeight != null).length;
    final rawUnresolved = <String>[
      ...((j['unresolved_ingredients'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const []),
      ...((nutrition['unresolved_ingredients'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const []),
    ];
    final compMissing = ((nutrition['calories_completeness']
                as Map<String, dynamic>?)?['missing_ingredient_names']
            as List<dynamic>?)
        ?.map((e) => e.toString())
        .toList();
    final unresolvedSource = rawUnresolved.isNotEmpty
        ? rawUnresolved
        : (compMissing ?? const <String>[]);
    final unresolvedList = <String>[];
    for (final s in unresolvedSource) {
      if (s.trim().isNotEmpty && !unresolvedList.contains(s)) {
        unresolvedList.add(s);
      }
    }
    final unresolvedCount = (nutrition['unresolved_ingredient_count'] as num?)?.toInt() ??
        (unresolvedList.isNotEmpty
            ? unresolvedList.length
            : parsedIngredients.where((i) => !i.inCatalog || i.gramWeight == null).length);

    final hasCompleteCal = nutrition['per_serving_calories'] != null ||
        nutrition['calories'] != null ||
        nutrition['per_serving_macros'] != null;

    // Preserve true Unknown (null) when ZERO ingredients have verified nutrition.
    final hasAnyVerifiedMacro = hasCompleteCal || verifiedCount > 0;

    final legacyPerServing = nutrition['per_serving_macros'] as Map<String, dynamic>?;
    final legacyTotal = nutrition['total_macros'] as Map<String, dynamic>?;

    double? pickPerServing(String exactKey, String partialKey, String compKey, String legacyKey) {
      final exact = (nutrition[exactKey] as num?)?.toDouble();
      if (exact != null) return exact;
      final legacy = (legacyPerServing?[legacyKey] as num?)?.toDouble();
      if (legacy != null) return legacy;
      if (!hasAnyVerifiedMacro) return null;
      final partial = (nutrition[partialKey] as num?)?.toDouble();
      if (partial != null) return partial;
      return _completenessKnown(nutrition, compKey, divideBy: safeServings);
    }

    double? pickTotal(String exactKey, String partialKey, String compKey, String legacyKey) {
      final exact = (nutrition[exactKey] as num?)?.toDouble();
      if (exact != null) return exact;
      final legacy = (legacyTotal?[legacyKey] as num?)?.toDouble();
      if (legacy != null) return legacy;
      if (!hasAnyVerifiedMacro) return null;
      final partial = (nutrition[partialKey] as num?)?.toDouble();
      if (partial != null) return partial;
      return _completenessKnown(nutrition, compKey);
    }

    final psCal = pickPerServing('per_serving_calories', 'partial_per_serving_calories', 'calories_completeness', 'calories');
    final psPro = pickPerServing('per_serving_protein', 'partial_per_serving_protein', 'protein_completeness', 'protein');
    final psCarbs = pickPerServing('per_serving_carbs', 'partial_per_serving_carbs', 'carbs_completeness', 'carbs');
    final psFat = pickPerServing('per_serving_fat', 'partial_per_serving_fat', 'fat_completeness', 'fat');
    final psFiber = (nutrition['per_serving_fiber'] as num?)?.toDouble() ??
        (legacyPerServing?['fiber'] as num?)?.toDouble();

    final totCal = pickTotal('calories', 'partial_calories', 'calories_completeness', 'calories');
    final totPro = pickTotal('protein', 'partial_protein', 'protein_completeness', 'protein');
    final totCarbs = pickTotal('carbs', 'partial_carbs', 'carbs_completeness', 'carbs');
    final totFat = pickTotal('fat', 'partial_fat', 'fat_completeness', 'fat');
    final totFiber = (nutrition['fiber'] as num?)?.toDouble() ??
        (legacyTotal?['fiber'] as num?)?.toDouble();

    final perServingMacros = (psCal != null || psPro != null || psCarbs != null || psFat != null)
        ? MacroNumbers(calories: psCal, protein: psPro, carbs: psCarbs, fat: psFat, fiber: psFiber)
        : null;
    final totalMacros = (totCal != null || totPro != null || totCarbs != null || totFat != null)
        ? MacroNumbers(calories: totCal, protein: totPro, carbs: totCarbs, fat: totFat, fiber: totFiber)
        : null;

    final isPartial = nutrition['is_partial'] as bool? ??
        (nutrition['per_serving_calories'] == null &&
            psCal != null &&
            unresolvedCount > 0);

    final allergenViolations = (safety['allergen_violations'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const [];
    final dietaryViolations = (safety['dietary_violations'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const [];
    final unresolvedAllergens = (safety['unresolved_allergens'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const [];
    final healthWarnings = (safety['health_warnings'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const [];
    final safetyStatus = (safety['safety_status'] as String?) ?? '';
    return GeneratedRecipe(
      savedId: savedId ?? (j['id'] as num?)?.toInt(),
      clientId: (j['client_id'] as String?) ?? (j['recipe_id'] as String?),
      title: (j['title'] as String?) ?? 'Generated Recipe',
      description: j['description'] as String?,
      servings: servings,
      prepTimeMinutes: (j['prep_time_minutes'] as num?)?.toInt(),
      cookTimeMinutes: (j['cook_time_minutes'] as num?)?.toInt(),
      cuisine: j['cuisine'] as String?,
      ingredients: parsedIngredients,
      instructions: (j['instructions'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      perServingMacros: perServingMacros,
      totalMacros: totalMacros,
      dataConfidence: (nutrition['data_confidence'] as String?) ?? 'estimated',
      isPartialEstimate: isPartial,
      verifiedIngredientCount: verifiedCount,
      unresolvedIngredientCount: unresolvedCount,
      unresolvedIngredients: unresolvedList,
      allergenSafe: safety['is_safe_for_allergies'] as bool? ??
          safety['allergen_free'] as bool? ??
          (allergenViolations.isEmpty && (safety['is_safe'] as bool? ?? safetyStatus != 'blocked')),
      dietarySafe: safety['is_compliant_with_diet'] as bool? ??
          safety['dietary_compliant'] as bool? ??
          dietaryViolations.isEmpty,
      detectedAllergens: [
        ...allergenViolations,
        ...((safety['detected_allergens'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const []),
      ],
      safetyWarnings: [
        ...dietaryViolations,
        ...healthWarnings,
        if (unresolvedAllergens.isNotEmpty)
          'Uncalibrated ingredient check: ${unresolvedAllergens.length} item(s) could not be automatically verified.',
        ...((safety['warnings'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const []),
      ],
      nutritionExplanation: j['nutrition_explanation'] as String?,
      estimatedCostInr: j['estimated_cost_inr'] as String?,
      rawNutrition: nutrition,
      rawSafety: safety,
      updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? ''),
      deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
    );
  }
}

class CoachMessage {
  const CoachMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.timestamp,
    this.suggestedFollowups = const [],
    this.model,
    this.isError = false,
  });

  final String id;
  final String role; // 'user' | 'assistant'
  final String content;
  final DateTime timestamp;
  final List<String> suggestedFollowups;
  final String? model;
  final bool isError;

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'content': content,
        'timestamp': timestamp.toIso8601String(),
        'suggested_followups': suggestedFollowups,
        'model': model,
        'is_error': isError,
      };

  factory CoachMessage.fromJson(Map<String, dynamic> j) => CoachMessage(
        id: (j['id'] as String?) ?? DateTime.now().microsecondsSinceEpoch.toString(),
        role: (j['role'] as String?) ?? 'assistant',
        content: (j['content'] as String?) ?? '',
        timestamp: DateTime.tryParse((j['timestamp'] as String?) ?? '') ?? DateTime.now(),
        suggestedFollowups: (j['suggested_followups'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        model: j['model'] as String?,
        isError: j['is_error'] as bool? ?? false,
      );
}

class ScannedFoodItem {
  ScannedFoodItem({
    required this.foodName,
    required this.estimatedServingLabel,
    this.estimatedGrams,
    this.calories,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.fiberG,
    this.inCatalog = false,
    this.foodId,
    this.dataConfidence = 'estimated',
    this.notes,
  });

  String foodName;
  String estimatedServingLabel;
  double? estimatedGrams;
  double? calories;
  double? proteinG;
  double? carbsG;
  double? fatG;
  double? fiberG;
  final bool inCatalog;
  final int? foodId;
  final String dataConfidence;
  final String? notes;

  factory ScannedFoodItem.fromJson(Map<String, dynamic> j) => ScannedFoodItem(
        foodName: (j['food_name'] as String?) ?? 'Food',
        estimatedServingLabel: (j['estimated_serving_label'] as String?) ?? '1 serving',
        estimatedGrams: (j['estimated_grams'] as num?)?.toDouble(),
        calories: (j['calories'] as num?)?.toDouble(),
        proteinG: (j['protein_g'] as num?)?.toDouble(),
        carbsG: (j['carbs_g'] as num?)?.toDouble(),
        fatG: (j['fat_g'] as num?)?.toDouble(),
        fiberG: (j['fiber_g'] as num?)?.toDouble(),
        inCatalog: j['in_catalog'] as bool? ?? false,
        foodId: (j['food_id'] as num?)?.toInt(),
        dataConfidence: (j['data_confidence'] as String?) ?? 'estimated',
        notes: j['notes'] as String?,
      );
}

class PantryItem {
  const PantryItem({
    required this.id,
    this.remoteId,
    required this.name,
    required this.quantity,
    required this.unit,
    this.category = 'Pantry',
    this.expiryDate,
    this.lowStockThreshold = 1.0,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final int? remoteId;
  final String name;
  final double quantity;
  final String unit;
  final String category;
  final DateTime? expiryDate;
  final double lowStockThreshold;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  bool get isLowStock => quantity <= lowStockThreshold;

  bool get isExpiringSoon {
    if (expiryDate == null) return false;
    final diff = expiryDate!.difference(DateTime.now()).inDays;
    return diff <= 3;
  }

  bool get isExpired {
    if (expiryDate == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return expiryDate!.isBefore(today);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        if (remoteId != null) 'remote_id': remoteId,
        'name': name,
        'quantity': quantity,
        'unit': unit,
        'category': category,
        'expiry_date': expiryDate?.toIso8601String(),
        'low_stock_threshold': lowStockThreshold,
        if (updatedAt != null) 'updated_at': updatedAt!.toUtc().toIso8601String(),
      };

  Map<String, dynamic> toServerSyncJson({DateTime? deletedAt}) => {
        'client_id': id,
        'name': name,
        'quantity': quantity,
        'unit': unit,
        'category': category,
        if (expiryDate != null) 'expiry_date': NutriContractMappers.isoDateOnly(expiryDate!),
        'low_stock_threshold': lowStockThreshold,
        'updated_at': (updatedAt ?? DateTime.now()).toUtc().toIso8601String(),
        if (deletedAt != null) 'deleted_at': deletedAt.toUtc().toIso8601String(),
      };

  factory PantryItem.fromJson(Map<String, dynamic> j) => PantryItem(
        id: (j['client_id'] as String?) ?? (j['id']?.toString() ?? ''),
        remoteId: (j['remote_id'] as num?)?.toInt() ??
            (j['client_id'] != null ? (j['id'] as num?)?.toInt() : null),
        name: (j['name'] as String?) ?? '',
        quantity: (j['quantity'] as num?)?.toDouble() ?? 1.0,
        unit: (j['unit'] as String?) ?? 'unit',
        category: (j['category'] as String?) ?? 'Pantry',
        expiryDate: DateTime.tryParse((j['expiry_date'] as String?) ?? ''),
        lowStockThreshold: (j['low_stock_threshold'] as num?)?.toDouble() ?? 1.0,
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? ''),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class GroceryItem {
  const GroceryItem({
    required this.id,
    this.remoteId,
    required this.name,
    required this.quantity,
    required this.unit,
    this.estimatedCostInr,
    this.purchased = false,
    this.sourceLabel,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final int? remoteId;
  final String name;
  final double quantity;
  final String unit;
  final double? estimatedCostInr;
  final bool purchased;
  final String? sourceLabel;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  GroceryItem copyWith({
    bool? purchased,
    double? estimatedCostInr,
    int? remoteId,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) =>
      GroceryItem(
        id: id,
        remoteId: remoteId ?? this.remoteId,
        name: name,
        quantity: quantity,
        unit: unit,
        estimatedCostInr: estimatedCostInr ?? this.estimatedCostInr,
        purchased: purchased ?? this.purchased,
        sourceLabel: sourceLabel,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: deletedAt ?? this.deletedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        if (remoteId != null) 'remote_id': remoteId,
        'name': name,
        'quantity': quantity,
        'unit': unit,
        'estimated_cost_inr': estimatedCostInr,
        'purchased': purchased,
        'source_label': sourceLabel,
        if (updatedAt != null) 'updated_at': updatedAt!.toUtc().toIso8601String(),
      };

  Map<String, dynamic> toServerSyncJson({DateTime? deletedAt}) => {
        'client_id': id,
        'name': name,
        'quantity': quantity,
        'unit': unit,
        'estimated_cost_inr': estimatedCostInr ?? 0.0,
        'purchased': purchased,
        'source_label': (sourceLabel == null || sourceLabel!.trim().isEmpty) ? 'Manual' : sourceLabel,
        'updated_at': (updatedAt ?? DateTime.now()).toUtc().toIso8601String(),
        if (deletedAt != null) 'deleted_at': deletedAt.toUtc().toIso8601String(),
      };

  factory GroceryItem.fromJson(Map<String, dynamic> j) => GroceryItem(
        id: (j['client_id'] as String?) ?? (j['id']?.toString() ?? ''),
        remoteId: (j['remote_id'] as num?)?.toInt() ??
            (j['client_id'] != null ? (j['id'] as num?)?.toInt() : null),
        name: (j['name'] as String?) ?? '',
        quantity: (j['quantity'] as num?)?.toDouble() ?? 1.0,
        unit: (j['unit'] as String?) ?? 'unit',
        estimatedCostInr: (j['estimated_cost_inr'] as num?)?.toDouble(),
        purchased: j['purchased'] as bool? ?? false,
        sourceLabel: j['source_label'] as String?,
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? ''),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class FamilyMemberDemo {
  const FamilyMemberDemo({
    required this.id,
    required this.name,
    required this.relation,
    required this.dietaryPreference,
    this.allergies = const [],
    required this.dailyCalorieTarget,
    this.notes,
  });

  final String id;
  final String name;
  final String relation;
  final String dietaryPreference;
  final List<String> allergies;
  final int dailyCalorieTarget;
  final String? notes;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'relation': relation,
        'dietary_preference': dietaryPreference,
        'allergies': allergies,
        'daily_calorie_target': dailyCalorieTarget,
        'notes': notes,
      };

  factory FamilyMemberDemo.fromJson(Map<String, dynamic> j) => FamilyMemberDemo(
        id: (j['id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        relation: (j['relation'] as String?) ?? 'Family',
        dietaryPreference: (j['dietary_preference'] as String?) ?? 'vegetarian',
        allergies: (j['allergies'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        dailyCalorieTarget: (j['daily_calorie_target'] as num?)?.toInt() ?? 2000,
        notes: j['notes'] as String?,
      );
}
