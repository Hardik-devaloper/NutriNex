import 'package:gymmane/models/exercise.dart';
import 'package:gymmane/models/measure.dart';
import 'package:gymmane/models/nutrition.dart';
import 'package:gymmane/models/nutriscan_models.dart';
import 'package:gymmane/models/route_track.dart';
import 'package:gymmane/models/workout.dart';

class CloudSyncConflict<T> {
  const CloudSyncConflict({
    required this.clientId,
    required this.reason,
    required this.clientUpdatedAt,
    required this.serverUpdatedAt,
    required this.serverRecord,
  });

  final String clientId;
  final String reason;
  final DateTime clientUpdatedAt;
  final DateTime serverUpdatedAt;
  final T serverRecord;

  factory CloudSyncConflict.fromJson(
    Map<String, dynamic> j,
    T Function(Map<String, dynamic>) decodeRecord,
  ) =>
      CloudSyncConflict(
        clientId: (j['client_id'] as String?) ?? '',
        reason: (j['reason'] as String?) ?? 'server_newer',
        clientUpdatedAt:
            DateTime.tryParse((j['client_updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        serverUpdatedAt:
            DateTime.tryParse((j['server_updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        serverRecord: decodeRecord((j['server_record'] as Map<String, dynamic>?) ?? const {}),
      );
}

class CloudSyncBatchResult<T> {
  const CloudSyncBatchResult({
    required this.serverTime,
    required this.createdCount,
    required this.updatedCount,
    required this.deletedCount,
    required this.unchangedCount,
    required this.applied,
    required this.conflicts,
    this.rejectedClientIds = const [],
  });

  final DateTime serverTime;
  final int createdCount;
  final int updatedCount;
  final int deletedCount;
  final int unchangedCount;
  final List<T> applied;
  final List<CloudSyncConflict<T>> conflicts;
  final List<String> rejectedClientIds;

  factory CloudSyncBatchResult.fromJson(
    Map<String, dynamic> j,
    T Function(Map<String, dynamic>) decode,
  ) =>
      CloudSyncBatchResult(
        serverTime: DateTime.tryParse((j['server_time'] as String?) ?? '') ?? DateTime.now().toUtc(),
        createdCount: (j['created_count'] as num?)?.toInt() ?? 0,
        updatedCount: (j['updated_count'] as num?)?.toInt() ?? 0,
        deletedCount: (j['deleted_count'] as num?)?.toInt() ?? 0,
        unchangedCount: (j['unchanged_count'] as num?)?.toInt() ?? 0,
        applied: (j['applied'] as List<dynamic>?)
                ?.map((e) => decode(e as Map<String, dynamic>))
                .toList() ??
            const [],
        conflicts: (j['conflicts'] as List<dynamic>?)
                ?.map((e) => CloudSyncConflict.fromJson(e as Map<String, dynamic>, decode))
                .toList() ??
            const [],
        rejectedClientIds: (j['rejected_client_ids'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
      );
}

class CloudSyncPullResult<T> {
  const CloudSyncPullResult({
    required this.serverTime,
    required this.nextSince,
    required this.items,
    required this.totalMatching,
    required this.limit,
    required this.offset,
    required this.hasMore,
  });

  final DateTime serverTime;
  final DateTime nextSince;
  final List<T> items;
  final int totalMatching;
  final int limit;
  final int offset;
  final bool hasMore;

  factory CloudSyncPullResult.fromJson(
    Map<String, dynamic> j,
    T Function(Map<String, dynamic>) decode,
  ) =>
      CloudSyncPullResult(
        serverTime: DateTime.tryParse((j['server_time'] as String?) ?? '') ?? DateTime.now().toUtc(),
        nextSince: DateTime.tryParse((j['next_since'] as String?) ?? '') ?? DateTime.now().toUtc(),
        items: (j['items'] as List<dynamic>?)
                ?.map((e) => decode(e as Map<String, dynamic>))
                .toList() ??
            const [],
        totalMatching: (j['total_matching'] as num?)?.toInt() ?? 0,
        limit: (j['limit'] as num?)?.toInt() ?? 100,
        offset: (j['offset'] as num?)?.toInt() ?? 0,
        hasMore: j['has_more'] as bool? ?? false,
      );
}

class CloudMealEntry {
  const CloudMealEntry({
    required this.id,
    required this.userId,
    this.clientId,
    required this.entrySource,
    this.recipeId,
    required this.date,
    required this.mealType,
    this.foodId,
    this.portionId,
    required this.foodName,
    required this.portionUnit,
    required this.portionQuantity,
    required this.gramWeightConsumed,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.fiber,
    this.sugar,
    this.sodiumMg,
    required this.dataConfidence,
    this.extraMacros,
    required this.loggedAt,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final int id;
  final int userId;
  final String? clientId;
  final String entrySource;
  final int? recipeId;
  final String date;
  final String mealType;
  final int? foodId;
  final int? portionId;
  final String foodName;
  final String portionUnit;
  final double portionQuantity;
  final double gramWeightConsumed;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double? fiber;
  final double? sugar;
  final double? sodiumMg;
  final String dataConfidence;
  final Map<String, double>? extraMacros;
  final DateTime loggedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  Meal get mealEnum => switch (NutriContractMappers.normalizeMealType(mealType)) {
        'breakfast' => Meal.breakfast,
        'lunch' => Meal.lunch,
        'dinner' => Meal.dinner,
        _ => Meal.snacks,
      };

  factory CloudMealEntry.fromJson(Map<String, dynamic> j) => CloudMealEntry(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        clientId: j['client_id'] as String?,
        entrySource: (j['entry_source'] as String?) ?? 'catalog',
        recipeId: (j['recipe_id'] as num?)?.toInt(),
        date: (j['date']?.toString()) ?? '',
        mealType: NutriContractMappers.normalizeMealType((j['meal_type'] as String?) ?? 'snack'),
        foodId: (j['food_id'] as num?)?.toInt(),
        portionId: (j['portion_id'] as num?)?.toInt(),
        foodName: (j['food_name'] as String?) ?? '',
        portionUnit: (j['portion_unit'] as String?) ?? 'serving',
        portionQuantity: (j['portion_quantity'] as num?)?.toDouble() ?? 1.0,
        gramWeightConsumed: (j['gram_weight_consumed'] as num?)?.toDouble() ?? 100.0,
        calories: (j['calories'] as num?)?.toDouble() ?? 0.0,
        protein: (j['protein'] as num?)?.toDouble() ?? 0.0,
        carbs: (j['carbs'] as num?)?.toDouble() ?? 0.0,
        fat: (j['fat'] as num?)?.toDouble() ?? 0.0,
        fiber: (j['fiber'] as num?)?.toDouble(),
        sugar: (j['sugar'] as num?)?.toDouble(),
        sodiumMg: (j['sodium_mg'] as num?)?.toDouble(),
        dataConfidence: (j['data_confidence'] as String?) ?? 'user_provided',
        extraMacros: (j['extra_macros'] as Map<String, dynamic>?)?.map(
          (k, v) => MapEntry(k, (v as num).toDouble()),
        ),
        loggedAt: DateTime.tryParse((j['logged_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class CloudWaterLog {
  const CloudWaterLog({
    required this.id,
    required this.userId,
    required this.clientId,
    required this.loggedAt,
    required this.date,
    required this.amountMl,
    this.note,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final int id;
  final int userId;
  final String clientId;
  final DateTime loggedAt;
  final String date;
  final int amountMl;
  final String? note;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory CloudWaterLog.fromJson(Map<String, dynamic> j) => CloudWaterLog(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        clientId: (j['client_id'] as String?) ?? '',
        loggedAt: DateTime.tryParse((j['logged_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        date: (j['date'] as String?) ?? '',
        amountMl: (j['amount_ml'] as num?)?.toInt() ?? 0,
        note: j['note'] as String?,
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class CloudWaterDailySummary {
  const CloudWaterDailySummary({
    required this.date,
    required this.totalMl,
    required this.entryCount,
    required this.goalMl,
    required this.progressPercent,
    required this.logs,
  });

  final String date;
  final int totalMl;
  final int entryCount;
  final int goalMl;
  final double progressPercent;
  final List<CloudWaterLog> logs;

  factory CloudWaterDailySummary.fromJson(Map<String, dynamic> j) => CloudWaterDailySummary(
        date: (j['date'] as String?) ?? '',
        totalMl: (j['total_ml'] as num?)?.toInt() ?? 0,
        entryCount: (j['entry_count'] as num?)?.toInt() ?? 0,
        goalMl: (j['goal_ml'] as num?)?.toInt() ?? 2500,
        progressPercent: (j['progress_percent'] as num?)?.toDouble() ?? 0.0,
        logs: (j['logs'] as List<dynamic>?)
                ?.map((e) => CloudWaterLog.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );
}

class CloudWaterHistoryDay {
  const CloudWaterHistoryDay({
    required this.date,
    required this.totalMl,
    required this.entryCount,
  });

  final String date;
  final int totalMl;
  final int entryCount;

  factory CloudWaterHistoryDay.fromJson(Map<String, dynamic> j) => CloudWaterHistoryDay(
        date: (j['date'] as String?) ?? '',
        totalMl: (j['total_ml'] as num?)?.toInt() ?? 0,
        entryCount: (j['entry_count'] as num?)?.toInt() ?? 0,
      );
}

class CloudBodyweightLog {
  const CloudBodyweightLog({
    required this.id,
    required this.userId,
    required this.clientId,
    required this.loggedAt,
    required this.date,
    required this.weightKg,
    this.note,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final int id;
  final int userId;
  final String clientId;
  final DateTime loggedAt;
  final String date;
  final double weightKg;
  final String? note;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory CloudBodyweightLog.fromJson(Map<String, dynamic> j) => CloudBodyweightLog(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        clientId: (j['client_id'] as String?) ?? '',
        loggedAt: DateTime.tryParse((j['logged_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        date: (j['date'] as String?) ?? '',
        weightKg: (j['weight_kg'] as num?)?.toDouble() ?? 0.0,
        note: j['note'] as String?,
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class CloudBodyMeasurement {
  const CloudBodyMeasurement({
    required this.id,
    required this.userId,
    required this.clientId,
    required this.loggedAt,
    required this.date,
    required this.metricKey,
    required this.value,
    this.leftValue,
    this.rightValue,
    this.lowValue,
    this.pulse,
    this.unit,
    this.note,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final int id;
  final int userId;
  final String clientId;
  final DateTime loggedAt;
  final String date;
  final String metricKey;
  final double value;
  final double? leftValue;
  final double? rightValue;
  final double? lowValue;
  final int? pulse;
  final String? unit;
  final String? note;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory CloudBodyMeasurement.fromJson(Map<String, dynamic> j) => CloudBodyMeasurement(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        clientId: (j['client_id'] as String?) ?? '',
        loggedAt: DateTime.tryParse((j['logged_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        date: (j['date'] as String?) ?? '',
        metricKey: (j['metric_key'] as String?) ?? '',
        value: (j['value'] as num?)?.toDouble() ?? 0.0,
        leftValue: (j['left_value'] as num?)?.toDouble(),
        rightValue: (j['right_value'] as num?)?.toDouble(),
        lowValue: (j['low_value'] as num?)?.toDouble(),
        pulse: (j['pulse'] as num?)?.toInt(),
        unit: j['unit'] as String?,
        note: j['note'] as String?,
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class CloudCustomMeasurementDef {
  const CloudCustomMeasurementDef({
    required this.id,
    required this.userId,
    required this.clientId,
    required this.name,
    required this.unit,
    required this.isLength,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final int id;
  final int userId;
  final String clientId;
  final String name;
  final String unit;
  final bool isLength;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory CloudCustomMeasurementDef.fromJson(Map<String, dynamic> j) => CloudCustomMeasurementDef(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        clientId: (j['client_id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        unit: (j['unit'] as String?) ?? '',
        isLength: j['is_length'] as bool? ?? true,
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class CloudBodyProgressSummary {
  const CloudBodyProgressSummary({
    this.latestWeightKg,
    this.startingWeightKg,
    this.weightChangeKg,
    this.latestWeightAt,
    required this.totalWeightLogs,
    required this.totalMeasurements,
    required this.metricKeys,
  });

  final double? latestWeightKg;
  final double? startingWeightKg;
  final double? weightChangeKg;
  final DateTime? latestWeightAt;
  final int totalWeightLogs;
  final int totalMeasurements;
  final List<String> metricKeys;

  factory CloudBodyProgressSummary.fromJson(Map<String, dynamic> j) => CloudBodyProgressSummary(
        latestWeightKg: (j['latest_weight_kg'] as num?)?.toDouble(),
        startingWeightKg: (j['starting_weight_kg'] as num?)?.toDouble(),
        weightChangeKg: (j['weight_change_kg'] as num?)?.toDouble(),
        latestWeightAt: DateTime.tryParse((j['latest_weight_at'] as String?) ?? ''),
        totalWeightLogs: (j['total_weight_logs'] as num?)?.toInt() ?? 0,
        totalMeasurements: (j['total_measurements'] as num?)?.toInt() ?? 0,
        metricKeys: (j['metric_keys'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      );
}

class CloudWorkoutSet {
  const CloudWorkoutSet({
    required this.id,
    required this.setIndex,
    required this.reps,
    required this.weightKg,
    required this.setKind,
    this.rpe,
    this.durationSec,
    this.distanceKm,
    this.note,
    this.leftReps,
    this.rightReps,
  });

  final int id;
  final int setIndex;
  final int reps;
  final double weightKg;
  final String setKind;
  final double? rpe;
  final int? durationSec;
  final double? distanceKm;
  final String? note;
  final int? leftReps;
  final int? rightReps;

  factory CloudWorkoutSet.fromJson(Map<String, dynamic> j) => CloudWorkoutSet(
        id: (j['id'] as num?)?.toInt() ?? 0,
        setIndex: (j['set_index'] as num?)?.toInt() ?? 0,
        reps: (j['reps'] as num?)?.toInt() ?? 0,
        weightKg: (j['weight_kg'] as num?)?.toDouble() ?? 0.0,
        setKind: (j['set_kind'] as String?) ?? 'normal',
        rpe: (j['rpe'] as num?)?.toDouble(),
        durationSec: (j['duration_sec'] as num?)?.toInt(),
        distanceKm: (j['distance_km'] as num?)?.toDouble(),
        note: j['note'] as String?,
        leftReps: (j['left_reps'] as num?)?.toInt(),
        rightReps: (j['right_reps'] as num?)?.toInt(),
      );
}

class CloudWorkoutExercise {
  const CloudWorkoutExercise({
    required this.id,
    required this.clientId,
    required this.exerciseKey,
    required this.exerciseName,
    required this.primaryMuscle,
    required this.orderIndex,
    this.incline,
    this.calories,
    required this.sets,
  });

  final int id;
  final String clientId;
  final String exerciseKey;
  final String exerciseName;
  final String primaryMuscle;
  final int orderIndex;
  final double? incline;
  final double? calories;
  final List<CloudWorkoutSet> sets;

  factory CloudWorkoutExercise.fromJson(Map<String, dynamic> j) => CloudWorkoutExercise(
        id: (j['id'] as num?)?.toInt() ?? 0,
        clientId: (j['client_id'] as String?) ?? '',
        exerciseKey: (j['exercise_key'] as String?) ?? '',
        exerciseName: (j['exercise_name'] as String?) ?? '',
        primaryMuscle: (j['primary_muscle'] as String?) ?? '',
        orderIndex: (j['order_index'] as num?)?.toInt() ?? 0,
        incline: (j['incline'] as num?)?.toDouble(),
        calories: (j['calories'] as num?)?.toDouble(),
        sets: (j['sets'] as List<dynamic>?)
                ?.map((e) => CloudWorkoutSet.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );
}

class CloudWorkoutSession {
  const CloudWorkoutSession({
    required this.id,
    required this.userId,
    required this.clientId,
    this.routineClientId,
    this.name,
    required this.startedAt,
    required this.date,
    required this.durationSec,
    this.hrAvg,
    this.hrMax,
    this.sleepHours,
    this.energyLevel,
    this.ratingStars,
    this.strain,
    required this.isDeload,
    this.route,
    required this.totalVolumeKg,
    required this.totalSets,
    required this.exercises,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final int id;
  final int userId;
  final String clientId;
  final String? routineClientId;
  final String? name;
  final DateTime startedAt;
  final String date;
  final int durationSec;
  final int? hrAvg;
  final int? hrMax;
  final double? sleepHours;
  final int? energyLevel;
  final int? ratingStars;
  final double? strain;
  final bool isDeload;
  final List<Map<String, dynamic>>? route;
  final double totalVolumeKg;
  final int totalSets;
  final List<CloudWorkoutExercise> exercises;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory CloudWorkoutSession.fromJson(Map<String, dynamic> j) => CloudWorkoutSession(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        clientId: (j['client_id'] as String?) ?? '',
        routineClientId: j['routine_client_id'] as String?,
        name: j['name'] as String?,
        startedAt: DateTime.tryParse((j['started_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        date: (j['date'] as String?) ?? '',
        durationSec: (j['duration_sec'] as num?)?.toInt() ?? 0,
        hrAvg: (j['hr_avg'] as num?)?.toInt(),
        hrMax: (j['hr_max'] as num?)?.toInt(),
        sleepHours: (j['sleep_hours'] as num?)?.toDouble(),
        energyLevel: (j['energy_level'] as num?)?.toInt(),
        ratingStars: (j['rating_stars'] as num?)?.toInt(),
        strain: (j['strain'] as num?)?.toDouble(),
        isDeload: j['is_deload'] as bool? ?? false,
        route: (j['route'] as List<dynamic>?)
            ?.map((e) => (e as Map).cast<String, dynamic>())
            .toList(),
        totalVolumeKg: (j['total_volume_kg'] as num?)?.toDouble() ?? 0.0,
        totalSets: (j['total_sets'] as num?)?.toInt() ?? 0,
        exercises: (j['exercises'] as List<dynamic>?)
                ?.map((e) => CloudWorkoutExercise.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class CloudWorkoutRoutine {
  const CloudWorkoutRoutine({
    required this.id,
    required this.userId,
    required this.clientId,
    required this.name,
    this.groupName,
    this.colorHex,
    required this.archived,
    required this.config,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final int id;
  final int userId;
  final String clientId;
  final String name;
  final String? groupName;
  final String? colorHex;
  final bool archived;
  final Map<String, dynamic> config;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory CloudWorkoutRoutine.fromJson(Map<String, dynamic> j) => CloudWorkoutRoutine(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        clientId: (j['client_id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        groupName: j['group_name'] as String?,
        colorHex: j['color_hex'] as String?,
        archived: j['archived'] as bool? ?? false,
        config: (j['config'] as Map<String, dynamic>?) ?? const {},
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class CloudCustomExercise {
  const CloudCustomExercise({
    required this.id,
    required this.userId,
    required this.clientId,
    required this.name,
    required this.primaryMuscle,
    required this.secondaryMuscles,
    required this.equipment,
    required this.difficulty,
    required this.mode,
    required this.kind,
    required this.steps,
    required this.aliases,
    this.art,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final int id;
  final int userId;
  final String clientId;
  final String name;
  final String primaryMuscle;
  final List<String> secondaryMuscles;
  final String equipment;
  final String difficulty;
  final String mode;
  final String kind;
  final List<String> steps;
  final List<String> aliases;
  final String? art;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory CloudCustomExercise.fromJson(Map<String, dynamic> j) => CloudCustomExercise(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        clientId: (j['client_id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        primaryMuscle: (j['primary_muscle'] as String?) ?? '',
        secondaryMuscles:
            (j['secondary_muscles'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
        equipment: (j['equipment'] as String?) ?? 'bodyweight',
        difficulty: (j['difficulty'] as String?) ?? 'intermediate',
        mode: (j['mode'] as String?) ?? 'repsWeight',
        kind: (j['kind'] as String?) ?? 'strength',
        steps: (j['steps'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
        aliases: (j['aliases'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
        art: j['art'] as String?,
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class CloudPersonalRecord {
  const CloudPersonalRecord({
    required this.id,
    required this.userId,
    required this.clientId,
    required this.exerciseKey,
    required this.exerciseName,
    required this.prKind,
    required this.bestValue,
    this.oneRmKg,
    required this.achievedAt,
    this.sourceSessionClientId,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final int id;
  final int userId;
  final String clientId;
  final String exerciseKey;
  final String exerciseName;
  final String prKind;
  final double bestValue;
  final double? oneRmKg;
  final DateTime achievedAt;
  final String? sourceSessionClientId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory CloudPersonalRecord.fromJson(Map<String, dynamic> j) => CloudPersonalRecord(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        clientId: (j['client_id'] as String?) ?? '',
        exerciseKey: (j['exercise_key'] as String?) ?? '',
        exerciseName: (j['exercise_name'] as String?) ?? '',
        prKind: (j['pr_kind'] as String?) ?? 'weight',
        bestValue: (j['best_value'] as num?)?.toDouble() ?? 0.0,
        oneRmKg: (j['one_rm_kg'] as num?)?.toDouble(),
        achievedAt: DateTime.tryParse((j['achieved_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        sourceSessionClientId: j['source_session_client_id'] as String?,
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class CloudExerciseHistoryEntry {
  const CloudExerciseHistoryEntry({
    required this.sessionClientId,
    this.sessionName,
    required this.date,
    required this.startedAt,
    required this.exerciseKey,
    required this.exerciseName,
    required this.bestWeightKg,
    required this.bestReps,
    required this.bestOneRmKg,
    required this.totalVolumeKg,
    required this.sets,
  });

  final String sessionClientId;
  final String? sessionName;
  final String date;
  final DateTime startedAt;
  final String exerciseKey;
  final String exerciseName;
  final double bestWeightKg;
  final int bestReps;
  final double bestOneRmKg;
  final double totalVolumeKg;
  final List<CloudWorkoutSet> sets;

  factory CloudExerciseHistoryEntry.fromJson(Map<String, dynamic> j) => CloudExerciseHistoryEntry(
        sessionClientId: (j['session_client_id'] as String?) ?? '',
        sessionName: j['session_name'] as String?,
        date: (j['date'] as String?) ?? '',
        startedAt: DateTime.tryParse((j['started_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        exerciseKey: (j['exercise_key'] as String?) ?? '',
        exerciseName: (j['exercise_name'] as String?) ?? '',
        bestWeightKg: (j['best_weight_kg'] as num?)?.toDouble() ?? 0.0,
        bestReps: (j['best_reps'] as num?)?.toInt() ?? 0,
        bestOneRmKg: (j['best_one_rm_kg'] as num?)?.toDouble() ?? 0.0,
        totalVolumeKg: (j['total_volume_kg'] as num?)?.toDouble() ?? 0.0,
        sets: (j['sets'] as List<dynamic>?)
                ?.map((e) => CloudWorkoutSet.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );
}

class CloudKitchenSettings {
  const CloudKitchenSettings({
    required this.userId,
    this.groceryBudgetInr,
    required this.currency,
    required this.totalEstimatedCostInr,
    required this.purchasedCostInr,
    this.remainingBudgetInr,
    this.updatedAt,
  });

  final int userId;
  final double? groceryBudgetInr;
  final String currency;
  final double totalEstimatedCostInr;
  final double purchasedCostInr;
  final double? remainingBudgetInr;
  final DateTime? updatedAt;

  factory CloudKitchenSettings.fromJson(Map<String, dynamic> j) => CloudKitchenSettings(
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        groceryBudgetInr: (j['grocery_budget_inr'] as num?)?.toDouble(),
        currency: (j['currency'] as String?) ?? 'INR',
        totalEstimatedCostInr: (j['total_estimated_cost_inr'] as num?)?.toDouble() ?? 0.0,
        purchasedCostInr: (j['purchased_cost_inr'] as num?)?.toDouble() ?? 0.0,
        remainingBudgetInr: (j['remaining_budget_inr'] as num?)?.toDouble(),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? ''),
      );
}

class CloudMealPlan {
  const CloudMealPlan({
    required this.id,
    required this.userId,
    required this.clientId,
    required this.name,
    required this.planType,
    this.colorHex,
    required this.items,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final int id;
  final int userId;
  final String clientId;
  final String name;
  final String planType;
  final String? colorHex;
  final List<Map<String, dynamic>> items;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory CloudMealPlan.fromJson(Map<String, dynamic> j) => CloudMealPlan(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        clientId: (j['client_id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        planType: (j['plan_type'] as String?) ?? 'saved_meal',
        colorHex: j['color_hex'] as String?,
        items: (j['items'] as List<dynamic>?)
                ?.map((e) => (e as Map).cast<String, dynamic>())
                .toList() ??
            const [],
        notes: j['notes'] as String?,
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class CloudProgressRecord {
  const CloudProgressRecord({
    required this.id,
    required this.userId,
    required this.clientId,
    required this.recordType,
    this.date,
    required this.payload,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final int id;
  final int userId;
  final String clientId;
  final String recordType;
  final String? date;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory CloudProgressRecord.fromJson(Map<String, dynamic> j) => CloudProgressRecord(
        id: (j['id'] as num?)?.toInt() ?? 0,
        userId: (j['user_id'] as num?)?.toInt() ?? 0,
        clientId: (j['client_id'] as String?) ?? '',
        recordType: (j['record_type'] as String?) ?? '',
        date: j['date'] as String?,
        payload: (j['payload'] as Map<String, dynamic>?) ?? const {},
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now().toUtc(),
        deletedAt: DateTime.tryParse((j['deleted_at'] as String?) ?? ''),
      );
}

class CloudUnifiedSyncPull {
  const CloudUnifiedSyncPull({
    required this.serverTime,
    required this.diary,
    required this.water,
    required this.bodyweight,
    required this.measurements,
    required this.customMeasures,
    required this.workoutSessions,
    required this.workoutRoutines,
    required this.customExercises,
    required this.personalRecords,
    required this.pantryItems,
    required this.groceryItems,
    required this.kitchenSettings,
    required this.savedRecipes,
    required this.mealPlans,
    required this.progressRecords,
  });

  final DateTime serverTime;
  final CloudSyncPullResult<CloudMealEntry> diary;
  final CloudSyncPullResult<CloudWaterLog> water;
  final CloudSyncPullResult<CloudBodyweightLog> bodyweight;
  final CloudSyncPullResult<CloudBodyMeasurement> measurements;
  final CloudSyncPullResult<CloudCustomMeasurementDef> customMeasures;
  final CloudSyncPullResult<CloudWorkoutSession> workoutSessions;
  final CloudSyncPullResult<CloudWorkoutRoutine> workoutRoutines;
  final CloudSyncPullResult<CloudCustomExercise> customExercises;
  final CloudSyncPullResult<CloudPersonalRecord> personalRecords;
  final CloudSyncPullResult<PantryItem> pantryItems;
  final CloudSyncPullResult<GroceryItem> groceryItems;
  final CloudKitchenSettings kitchenSettings;
  final CloudSyncPullResult<GeneratedRecipe> savedRecipes;
  final CloudSyncPullResult<CloudMealPlan> mealPlans;
  final CloudSyncPullResult<CloudProgressRecord> progressRecords;

  factory CloudUnifiedSyncPull.fromJson(Map<String, dynamic> j) => CloudUnifiedSyncPull(
        serverTime: DateTime.tryParse((j['server_time'] as String?) ?? '') ?? DateTime.now().toUtc(),
        diary: CloudSyncPullResult.fromJson(
          (j['diary'] as Map<String, dynamic>?) ?? const {},
          CloudMealEntry.fromJson,
        ),
        water: CloudSyncPullResult.fromJson(
          (j['water'] as Map<String, dynamic>?) ?? const {},
          CloudWaterLog.fromJson,
        ),
        bodyweight: CloudSyncPullResult.fromJson(
          (j['bodyweight'] as Map<String, dynamic>?) ?? const {},
          CloudBodyweightLog.fromJson,
        ),
        measurements: CloudSyncPullResult.fromJson(
          (j['measurements'] as Map<String, dynamic>?) ?? const {},
          CloudBodyMeasurement.fromJson,
        ),
        customMeasures: CloudSyncPullResult.fromJson(
          (j['custom_measures'] as Map<String, dynamic>?) ?? const {},
          CloudCustomMeasurementDef.fromJson,
        ),
        workoutSessions: CloudSyncPullResult.fromJson(
          (j['workout_sessions'] as Map<String, dynamic>?) ?? const {},
          CloudWorkoutSession.fromJson,
        ),
        workoutRoutines: CloudSyncPullResult.fromJson(
          (j['workout_routines'] as Map<String, dynamic>?) ?? const {},
          CloudWorkoutRoutine.fromJson,
        ),
        customExercises: CloudSyncPullResult.fromJson(
          (j['custom_exercises'] as Map<String, dynamic>?) ?? const {},
          CloudCustomExercise.fromJson,
        ),
        personalRecords: CloudSyncPullResult.fromJson(
          (j['personal_records'] as Map<String, dynamic>?) ?? const {},
          CloudPersonalRecord.fromJson,
        ),
        pantryItems: CloudSyncPullResult.fromJson(
          (j['pantry_items'] as Map<String, dynamic>?) ?? const {},
          PantryItem.fromJson,
        ),
        groceryItems: CloudSyncPullResult.fromJson(
          (j['grocery_items'] as Map<String, dynamic>?) ?? const {},
          GroceryItem.fromJson,
        ),
        kitchenSettings: CloudKitchenSettings.fromJson(
          (j['kitchen_settings'] as Map<String, dynamic>?) ?? const {},
        ),
        savedRecipes: CloudSyncPullResult.fromJson(
          (j['saved_recipes'] as Map<String, dynamic>?) ?? const {},
          GeneratedRecipe.fromJson,
        ),
        mealPlans: CloudSyncPullResult.fromJson(
          (j['meal_plans'] as Map<String, dynamic>?) ?? const {},
          CloudMealPlan.fromJson,
        ),
        progressRecords: CloudSyncPullResult.fromJson(
          (j['progress_records'] as Map<String, dynamic>?) ?? const {},
          CloudProgressRecord.fromJson,
        ),
      );
}

class GymManeApiMappers {
  static String workoutSessionClientId(LoggedSession s) =>
      'ws_${s.date.microsecondsSinceEpoch}';

  static String waterSipClientId(WaterSip w) =>
      'water_${w.at.microsecondsSinceEpoch}_${w.ml}';

  static String bodyweightClientId(BodyweightEntry b) =>
      'bw_${b.date.microsecondsSinceEpoch}';

  static String bodyMeasureClientId(BodyMeasure m) =>
      'bm_${m.key}_${m.date.microsecondsSinceEpoch}';

  static String setKindToApi(SetKind kind) => switch (kind) {
        SetKind.warmup => 'warmup',
        SetKind.drop => 'drop',
        SetKind.failure => 'failure',
        SetKind.restPause => 'restPause',
        SetKind.cluster => 'cluster',
        SetKind.normal => 'normal',
      };

  static Map<String, dynamic> workoutSessionToApiPayload(
    LoggedSession s, {
    String? clientId,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) =>
      {
        'client_id': clientId ?? workoutSessionClientId(s),
        if (s.routineId != null && s.routineId!.isNotEmpty) 'routine_client_id': s.routineId,
        if (s.name != null && s.name!.trim().isNotEmpty) 'name': s.name!.trim(),
        'started_at': s.date.toUtc().toIso8601String(),
        'date': NutriContractMappers.isoDateOnly(s.date),
        'duration_sec': s.durationSec < 0 ? 0 : s.durationSec,
        if (s.hrAvg != null && s.hrAvg! > 0) 'hr_avg': s.hrAvg,
        if (s.hrMax != null && s.hrMax! > 0) 'hr_max': s.hrMax,
        if (s.sleep != null && s.sleep! > 0) 'sleep_hours': s.sleep,
        if (s.energy != null && s.energy! > 0) 'energy_level': s.energy,
        if (s.stars != null && s.stars! > 0) 'rating_stars': s.stars,
        if (s.strain != null && s.strain! >= 0) 'strain': s.strain,
        'is_deload': s.deload,
        if (s.route != null)
          'route': s.route!.points
              .map((p) => {
                    'lat': p.lat,
                    'lon': p.lon,
                    't': ?p.t,
                    'ele': ?p.ele,
                  })
              .toList(),
        'exercises': [
          for (var ei = 0; ei < s.exercises.length; ei++)
            {
              'client_id': '${clientId ?? workoutSessionClientId(s)}_ex_${ei}_${s.exercises[ei].id}',
              'exercise_key': s.exercises[ei].id,
              'exercise_name': s.exercises[ei].name,
              'primary_muscle': s.exercises[ei].primary,
              'order_index': ei,
              if (s.exercises[ei].incline != null) 'incline': s.exercises[ei].incline,
              if (s.exercises[ei].kcal != null) 'calories': s.exercises[ei].kcal,
              'sets': [
                for (final st in s.exercises[ei].sets)
                  {
                    'reps': st.reps < 0 ? 0 : st.reps,
                    'weight_kg': st.weight < 0 ? 0.0 : st.weight,
                    'set_kind': setKindToApi(st.kind),
                    if (st.rpe != null && st.rpe! >= 1 && st.rpe! <= 10) 'rpe': st.rpe,
                    if (st.sec != null && st.sec! >= 0) 'duration_sec': st.sec,
                    if (st.km != null && st.km! >= 0) 'distance_km': st.km,
                    if (st.note.isNotEmpty) 'note': st.note,
                    if (st.left != null && st.left! >= 0) 'left_reps': st.left,
                    if (st.right != null && st.right! >= 0) 'right_reps': st.right,
                  },
              ],
            },
        ],
        if (updatedAt != null) 'updated_at': updatedAt.toUtc().toIso8601String(),
        if (deletedAt != null) 'deleted_at': deletedAt.toUtc().toIso8601String(),
      };

  static Map<String, dynamic> routineToApiPayload(
    Routine r, {
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) {
    final json = r.toJson();
    return {
      'client_id': r.id,
      'name': r.name.trim().isEmpty ? 'Workout Routine' : r.name.trim(),
      if (r.group.isNotEmpty) 'group_name': r.group,
      if (r.color != 0) 'color_hex': '#${r.color.toRadixString(16).padLeft(8, '0')}',
      'archived': r.archived,
      'config': json,
      if (updatedAt != null) 'updated_at': updatedAt.toUtc().toIso8601String(),
      if (deletedAt != null) 'deleted_at': deletedAt.toUtc().toIso8601String(),
    };
  }

  static Map<String, dynamic> customExerciseToApiPayload(
    Exercise e, {
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) =>
      {
        'client_id': e.id,
        'name': e.name.trim(),
        'primary_muscle': e.primary,
        'secondary_muscles': e.secondary,
        'equipment': e.equipment.isEmpty ? 'bodyweight' : e.equipment,
        'difficulty': e.difficulty.isEmpty ? 'intermediate' : e.difficulty,
        'mode': e.mode.isEmpty ? 'repsWeight' : e.mode,
        'kind': e.kind.isEmpty ? 'strength' : e.kind,
        'steps': e.steps,
        'aliases': e.aliases,
        if (e.art.isNotEmpty) 'art': e.art,
        if (updatedAt != null) 'updated_at': updatedAt.toUtc().toIso8601String(),
        if (deletedAt != null) 'deleted_at': deletedAt.toUtc().toIso8601String(),
      };

  static Map<String, dynamic> foodEntryToSyncItem(
    FoodEntry e, {
    String entrySource = 'custom',
    int? catalogFoodId,
    int? recipeId,
    String portionUnit = 'serving',
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) {
    final total = e.total;
    final extra = <String, double>{
      if (total.chol > 0) 'ch': total.chol,
      if (total.animal > 0) 'an': total.animal,
      if (total.sat > 0) 'sa': total.sat,
      if (total.trans > 0) 'tf': total.trans,
      if (total.mono > 0) 'mu': total.mono,
      if (total.poly > 0) 'po': total.poly,
      if (total.iron > 0) 'fe': total.iron,
      if (total.potassium > 0) 'ka': total.potassium,
      if (total.aminoProtein > 0) 'ap': total.aminoProtein,
    };
    return {
      'client_id': e.id,
      'entry_source': catalogFoodId != null ? 'catalog' : (recipeId != null ? 'recipe' : entrySource),
      'food_id': ?catalogFoodId,
      'recipe_id': ?recipeId,
      'meal_type': NutriContractMappers.normalizeMealType(e.meal.id),
      'portion_unit': portionUnit,
      'portion_quantity': e.servings <= 0 ? 1.0 : e.servings,
      'date': NutriContractMappers.isoDateOnly(e.at),
      if (catalogFoodId == null) 'food_name': e.name.trim().isEmpty ? 'Custom Food' : e.name.trim(),
      if (catalogFoodId == null)
        'gram_weight_consumed': e.totalGrams > 0 ? e.totalGrams : (100.0 * (e.servings <= 0 ? 1.0 : e.servings)),
      if (catalogFoodId == null) 'calories': total.kcal < 0 ? 0.0 : total.kcal,
      if (catalogFoodId == null) 'protein': total.protein < 0 ? 0.0 : total.protein,
      if (catalogFoodId == null) 'carbs': total.carbs < 0 ? 0.0 : total.carbs,
      if (catalogFoodId == null) 'fat': total.fat < 0 ? 0.0 : total.fat,
      if (catalogFoodId == null && total.fiber > 0) 'fiber': total.fiber,
      if (catalogFoodId == null && total.sugar > 0) 'sugar': total.sugar,
      if (catalogFoodId == null && total.sodium > 0) 'sodium_mg': total.sodium,
      if (extra.isNotEmpty) 'extra_macros': extra,
      'logged_at': e.at.toUtc().toIso8601String(),
      'updated_at': (updatedAt ?? DateTime.now()).toUtc().toIso8601String(),
      if (deletedAt != null) 'deleted_at': deletedAt.toUtc().toIso8601String(),
    };
  }

  static SetKind setKindFromApi(String raw) => switch (raw.trim()) {
        'warmup' => SetKind.warmup,
        'drop' => SetKind.drop,
        'failure' => SetKind.failure,
        'restPause' => SetKind.restPause,
        'cluster' => SetKind.cluster,
        _ => SetKind.normal,
      };

  static FoodEntry mealEntryToLocal(CloudMealEntry m) {
    final servings = m.portionQuantity > 0 ? m.portionQuantity : 1.0;
    final perGrams = m.gramWeightConsumed / servings;
    final ex = m.extraMacros ?? const <String, double>{};
    return FoodEntry(
      id: m.clientId ?? 'cloud_me_${m.id}',
      at: m.loggedAt.toLocal(),
      meal: m.mealEnum,
      name: m.foodName,
      foodId: m.foodId?.toString() ?? '',
      servings: servings,
      grams: perGrams > 0 ? perGrams : 100.0,
      per: Macros(
        kcal: m.calories / servings,
        protein: m.protein / servings,
        carbs: m.carbs / servings,
        fat: m.fat / servings,
        fiber: (m.fiber ?? 0.0) / servings,
        sugar: (m.sugar ?? 0.0) / servings,
        sodium: (m.sodiumMg ?? 0.0) / servings,
        chol: (ex['ch'] ?? 0.0) / servings,
        animal: (ex['an'] ?? 0.0) / servings,
        sat: (ex['sa'] ?? 0.0) / servings,
        trans: (ex['tf'] ?? 0.0) / servings,
        mono: (ex['mu'] ?? 0.0) / servings,
        poly: (ex['po'] ?? 0.0) / servings,
        iron: (ex['fe'] ?? 0.0) / servings,
        potassium: (ex['ka'] ?? 0.0) / servings,
        aminoProtein: (ex['ap'] ?? 0.0) / servings,
      ),
    );
  }

  static WaterSip waterLogToLocal(CloudWaterLog w) => WaterSip(w.loggedAt.toLocal(), w.amountMl);

  static BodyweightEntry bodyweightToLocal(CloudBodyweightLog b) =>
      BodyweightEntry(b.loggedAt.toLocal(), b.weightKg, note: b.note ?? '');

  static BodyMeasure bodyMeasurementToLocal(CloudBodyMeasurement m) => BodyMeasure(
        m.loggedAt.toLocal(),
        m.metricKey,
        m.value,
        note: m.note ?? '',
        left: m.leftValue,
        right: m.rightValue,
        low: m.lowValue,
        pulse: m.pulse,
      );

  static CustomMeasure customMeasureDefToLocal(CloudCustomMeasurementDef c) => CustomMeasure(
        c.clientId,
        c.name,
        unit: c.unit,
        length: c.isLength,
      );

  static LoggedSession workoutSessionToLocal(CloudWorkoutSession s) {
    final routePoints = s.route
        ?.map((p) {
          final lat = (p['lat'] as num?)?.toDouble();
          final lon = (p['lon'] as num?)?.toDouble();
          if (lat == null || lon == null) return null;
          return RoutePoint(
            lat,
            lon,
            t: (p['t'] as num?)?.toInt(),
            ele: (p['ele'] as num?)?.toDouble(),
          );
        })
        .whereType<RoutePoint>()
        .toList();
    return LoggedSession(
      s.startedAt.toLocal(),
      s.durationSec,
      [
        for (final ex in s.exercises)
          LoggedExercise(
            ex.exerciseKey,
            ex.exerciseName,
            ex.primaryMuscle,
            [
              for (final st in ex.sets)
                LoggedSet(
                  st.reps,
                  st.weightKg,
                  kind: setKindFromApi(st.setKind),
                  rpe: st.rpe,
                  sec: st.durationSec,
                  km: st.distanceKm,
                  note: st.note ?? '',
                  left: st.leftReps,
                  right: st.rightReps,
                ),
            ],
            incline: ex.incline,
            kcal: ex.calories?.round(),
          ),
      ],
      routineId: s.routineClientId,
      name: s.name,
      hrAvg: s.hrAvg,
      hrMax: s.hrMax,
      sleep: s.sleepHours?.round(),
      energy: s.energyLevel,
      stars: s.ratingStars?.toDouble(),
      strain: s.strain?.round(),
      deload: s.isDeload,
      route: (routePoints != null && routePoints.length >= 2) ? RouteTrack(routePoints) : null,
    );
  }

  static Routine routineToLocal(CloudWorkoutRoutine r) {
    if (r.config['ex'] is List) {
      return Routine.fromJson({
        ...r.config,
        'id': r.clientId,
        'n': r.name,
        if (r.groupName != null) 'g': r.groupName,
        'a': r.archived,
      });
    }
    return Routine(
      r.clientId,
      r.name,
      [],
      group: r.groupName ?? '',
      archived: r.archived,
    );
  }

  static Exercise customExerciseToLocal(CloudCustomExercise e) => Exercise(
        id: e.clientId,
        name: e.name,
        primary: e.primaryMuscle,
        secondary: e.secondaryMuscles,
        equipment: e.equipment,
        difficulty: e.difficulty,
        art: e.art ?? '',
        steps: e.steps,
        mode: e.mode == 'repsWeight' ? '' : e.mode,
        aliases: e.aliases,
        kind: e.kind == 'strength' ? '' : e.kind,
      );

  static MealPlan mealPlanToLocal(CloudMealPlan p) => MealPlan(
        id: p.clientId,
        name: p.name,
        color: 0,
        items: [for (final item in p.items) FoodEntry.fromJson(item)],
      );
}
