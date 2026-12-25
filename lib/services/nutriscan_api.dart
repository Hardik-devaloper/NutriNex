import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gymmane/models/nutriscan_cloud_models.dart';
import 'package:gymmane/models/nutriscan_models.dart';
import 'package:gymmane/services/auth_storage.dart';

class NutriApiException implements Exception {
  NutriApiException({
    required this.message,
    this.statusCode,
    this.isNetworkError = false,
    this.retryAfterSeconds,
  });

  final String message;
  final int? statusCode;
  final bool isNetworkError;
  final int? retryAfterSeconds;

  bool get isAuthError => statusCode == 401 || statusCode == 403;
  bool get isValidationError => statusCode == 422 || statusCode == 400;
  bool get isRateLimited => statusCode == 429;
  bool get isServerError => statusCode != null && statusCode! >= 500;
  bool get isRetryable => isNetworkError || isRateLimited || isServerError;

  @override
  String toString() => message;
}

class AuthSessionResult {
  const AuthSessionResult({required this.accessToken, required this.user});

  final String accessToken;
  final NutriUser user;
}

class CoachReplyResult {
  const CoachReplyResult({
    required this.reply,
    required this.suggestedFollowups,
    required this.provider,
    required this.model,
    required this.usedProfileContext,
    required this.usedDiaryContext,
  });

  final String reply;
  final List<String> suggestedFollowups;
  final String provider;
  final String model;
  final bool usedProfileContext;
  final bool usedDiaryContext;
}

class ScannerAnalysisResult {
  const ScannerAnalysisResult({
    required this.dishSummary,
    required this.items,
    required this.disclaimer,
    required this.provider,
    required this.model,
  });

  final String dishSummary;
  final List<ScannedFoodItem> items;
  final String disclaimer;
  final String provider;
  final String model;
}

typedef NutriHttpTransport =
    Future<NutriRawHttpResponse> Function(
      String method,
      Uri uri,
      Map<String, String> headers,
      String? bodyJson,
      Duration timeout,
    );

class NutriRawHttpResponse {
  const NutriRawHttpResponse({required this.statusCode, required this.body, this.headers = const {}});

  final int statusCode;
  final String body;
  final Map<String, String> headers;
}

class NutriScanApi {
  NutriScanApi({AuthStorage? storage, NutriHttpTransport? transport, this.onSessionExpired})
    : _storage = storage ?? AuthStorage.instance,
      _transport = transport;

  final AuthStorage _storage;
  final NutriHttpTransport? _transport;
  @visibleForTesting
  NutriHttpTransport? testTransportOverride;
  VoidCallback? onSessionExpired;

  Future<bool>? _refreshInFlight;

  static String get defaultServerUrl => AuthStorage.defaultServerUrl;

  Future<String> getBaseUrl() => _storage.getServerUrl();

  Future<void> setBaseUrl(String? url) => _storage.setServerUrl(url);

  static DateTime? jwtExpiryUtc(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (payload is Map<String, dynamic>) {
        final exp = payload['exp'];
        if (exp is num) {
          return DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000, isUtc: true);
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static bool isTokenExpiringSoon(String? token, {Duration threshold = const Duration(seconds: 45)}) {
    if (token == null || token.isEmpty) return true;
    final exp = jwtExpiryUtc(token);
    if (exp == null) return false;
    return DateTime.now().toUtc().add(threshold).isAfter(exp);
  }

  Future<NutriRawHttpResponse> _send(
    String method,
    Uri uri,
    Map<String, String> headers,
    String? bodyJson,
    Duration timeout,
  ) async {
    final activeTransport = testTransportOverride ?? _transport;
    if (activeTransport != null) {
      return activeTransport(method, uri, headers, bodyJson, timeout);
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.openUrl(method, uri).timeout(timeout);
      headers.forEach(request.headers.set);
      if (bodyJson != null) {
        final encoded = utf8.encode(bodyJson);
        request.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
        request.contentLength = encoded.length;
        request.add(encoded);
      }
      final response = await request.close().timeout(timeout);
      final raw = await response.transform(utf8.decoder).join();
      final resHeaders = <String, String>{};
      response.headers.forEach((name, values) {
        if (values.isNotEmpty) {
          resHeaders[name.toLowerCase()] = values.first;
        }
      });
      return NutriRawHttpResponse(statusCode: response.statusCode, body: raw, headers: resHeaders);
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> refreshAccessToken() {
    final existing = _refreshInFlight;
    if (existing != null) return existing;
    final future = _performRefresh().whenComplete(() => _refreshInFlight = null);
    _refreshInFlight = future;
    return future;
  }

  Future<bool> _performRefresh() async {
    final refreshToken = await _storage.getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) return false;

    final baseUrl = await _storage.getServerUrl();
    if (baseUrl.isEmpty) return false;
    final uri = Uri.parse('$baseUrl/api/v1/auth/refresh');
    try {
      final res = await _send(
        'POST',
        uri,
        {HttpHeaders.acceptHeader: 'application/json'},
        jsonEncode({'refresh_token': refreshToken}),
        const Duration(seconds: 15),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = _tryDecodeJson(res.body);
        if (decoded is Map<String, dynamic>) {
          final nextAccess = decoded['access_token'] as String?;
          final nextRefresh = decoded['refresh_token'] as String?;
          final nextSid = decoded['session_id'] as String?;
          if (nextAccess != null && nextAccess.isNotEmpty) {
            await _storage.setToken(nextAccess);
            if (nextRefresh != null && nextRefresh.isNotEmpty) {
              await _storage.setRefreshToken(nextRefresh);
            }
            if (nextSid != null && nextSid.isNotEmpty) {
              await _storage.setSessionId(nextSid);
            }
            return true;
          }
        }
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        await _storage.clearSession();
        onSessionExpired?.call();
      }
      return false;
    } on TimeoutException {
      return false;
    } on SocketException {
      return false;
    } on HttpException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
    bool allowRefresh = true,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final baseUrl = await _storage.getServerUrl();
    if (baseUrl.isEmpty) {
      throw NutriApiException(message: 'Backend HTTPS API URL is not configured.', isNetworkError: true);
    }
    final uri = Uri.parse('$baseUrl$path');
    final encodedBody = body == null ? null : jsonEncode(body);

    try {
      String? token;
      if (auth) {
        token = await _storage.getToken();
        if (allowRefresh && isTokenExpiringSoon(token)) {
          final rt = await _storage.getRefreshToken();
          if (rt != null && rt.isNotEmpty) {
            final refreshed = await refreshAccessToken();
            if (refreshed) {
              token = await _storage.getToken();
            } else {
              final remaining = await _storage.getToken();
              if (remaining == null || remaining.isEmpty) {
                throw NutriApiException(message: 'Session expired. Please sign in again.', statusCode: 401);
              }
            }
          }
        }
        if (token == null || token.isEmpty) {
          throw NutriApiException(message: 'Authentication required.', statusCode: 401);
        }
      }

      final headers = <String, String>{
        HttpHeaders.acceptHeader: 'application/json',
        if (auth && token != null && token.isNotEmpty) HttpHeaders.authorizationHeader: 'Bearer $token',
      };

      final response = await _send(method, uri, headers, encodedBody, timeout);

      if (response.statusCode == 401 && auth && allowRefresh) {
        final refreshed = await refreshAccessToken();
        if (refreshed) {
          return await _request(method, path, body: body, auth: auth, allowRefresh: false, timeout: timeout);
        }
      }

      final decoded = response.body.trim().isEmpty ? null : _tryDecodeJson(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return decoded;
      }

      String detail = 'Request failed (${response.statusCode})';
      if (decoded is Map<String, dynamic> && decoded['detail'] != null) {
        final d = decoded['detail'];
        if (d is List && d.isNotEmpty) {
          final first = d.first;
          if (first is Map<String, dynamic>) {
            final loc = (first['loc'] as List<dynamic>?)
                ?.where((x) => x.toString() != 'body')
                .map((x) => x.toString())
                .join('.');
            final msg = first['msg']?.toString() ?? detail;
            detail = (loc != null && loc.isNotEmpty) ? '$loc: $msg' : msg;
          } else {
            detail = first.toString();
          }
        } else {
          detail = d.toString();
        }
      } else if (response.statusCode == 403) {
        detail = 'Access denied (${response.statusCode}). Please check account permissions.';
      } else if (response.statusCode == 429) {
        detail = 'Too many requests. Please wait a moment and try again.';
      } else if (response.statusCode >= 500) {
        detail = 'Server temporarily unavailable (${response.statusCode}). Please try again.';
      }
      final retryAfter = int.tryParse(response.headers['retry-after'] ?? '');
      throw NutriApiException(
        message: detail,
        statusCode: response.statusCode,
        retryAfterSeconds: retryAfter,
      );
    } on NutriApiException {
      rethrow;
    } on TimeoutException {
      throw NutriApiException(
        message: 'Server request timed out. Check backend connection.',
        isNetworkError: true,
      );
    } on SocketException catch (e) {
      throw NutriApiException(
        message: 'Backend unreachable at $baseUrl (${e.message})',
        isNetworkError: true,
      );
    } on HttpException catch (e) {
      throw NutriApiException(message: 'HTTP error: ${e.message}', isNetworkError: true);
    }
  }

  dynamic _tryDecodeJson(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return raw;
    }
  }

  Future<bool> checkHealth() async {
    try {
      final res = await _request('GET', '/health', auth: false, timeout: const Duration(seconds: 5));
      return res is Map<String, dynamic> && (res['success'] == true || res['status'] == 'ok');
    } catch (_) {
      return false;
    }
  }

  Future<AuthSessionResult> register({
    required String email,
    required String password,
    required String fullName,
  }) async {
    await _request(
      'POST',
      '/api/v1/auth/register',
      auth: false,
      body: {'email': email.trim(), 'password': password, 'full_name': fullName.trim()},
    );
    return login(email: email, password: password);
  }

  Future<AuthSessionResult> login({
    required String email,
    required String password,
    String? deviceName,
  }) async {
    final json =
        await _request(
              'POST',
              '/api/v1/auth/login',
              auth: false,
              body: {
                'email': email.trim(),
                'password': password,
                'device_platform': AuthStorage.platformLabel,
                if (deviceName != null && deviceName.trim().isNotEmpty) 'device_name': deviceName.trim(),
              },
            )
            as Map<String, dynamic>;
    final token = (json['access_token'] as String?) ?? '';
    final refreshToken = json['refresh_token'] as String?;
    final sessionId = json['session_id'] as String?;
    await _storage.setToken(token);
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await _storage.setRefreshToken(refreshToken);
    }
    if (sessionId != null && sessionId.isNotEmpty) {
      await _storage.setSessionId(sessionId);
    }
    final user = await fetchMe();
    await _storage.setUserId(user.id);
    await _storage.setEmail(user.email);
    await _storage.setFullName(user.fullName);
    return AuthSessionResult(accessToken: token, user: user);
  }

  Future<void> logout({bool allDevices = false}) async {
    final refreshToken = await _storage.getRefreshToken();
    try {
      await _request(
        'POST',
        '/api/v1/auth/logout',
        allowRefresh: false,
        timeout: const Duration(seconds: 8),
        body: {
          if (refreshToken != null && refreshToken.isNotEmpty) 'refresh_token': refreshToken,
          'all_devices': allDevices,
        },
      );
    } catch (_) {
      // Local credentials must still be cleared even when offline.
    } finally {
      await _storage.clearSession();
    }
  }

  Future<List<AuthSessionInfo>> listSessions() async {
    final list = await _request('GET', '/api/v1/auth/sessions') as List<dynamic>;
    return list.map((e) => AuthSessionInfo.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> revokeSession(String sessionId) async {
    await _request('DELETE', '/api/v1/auth/sessions/$sessionId');
  }

  Future<void> changePassword({required String currentPassword, required String newPassword}) async {
    await _request(
      'POST',
      '/api/v1/auth/change-password',
      body: {'current_password': currentPassword, 'new_password': newPassword},
    );
    await _storage.clearSession();
  }

  Future<void> deleteAccount({required String password, required String confirmation}) async {
    await _request(
      'POST',
      '/api/v1/auth/delete-account',
      body: {'password': password, 'confirmation': confirmation},
    );
    await _storage.clearSession();
  }

  Future<NutriUser> fetchMe() async {
    final json = await _request('GET', '/api/v1/auth/me') as Map<String, dynamic>;
    return NutriUser.fromJson(json);
  }

  Future<NutriProfile?> fetchProfile() async {
    try {
      final json = await _request('GET', '/api/v1/profile/me') as Map<String, dynamic>;
      return NutriProfile.fromJson(json);
    } on NutriApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<NutriProfile> saveProfile({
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
    final ageErr = NutriContractMappers.validateAdultAge(age);
    if (ageErr != null) {
      throw NutriApiException(message: ageErr, statusCode: 422);
    }
    final normGender = NutriContractMappers.normalizeGender(gender);
    final normDiet = NutriContractMappers.normalizeDietPreference(dietaryPreference);
    final normActivity = NutriContractMappers.normalizeActivityLevel(activityLevel);
    final normGoal = NutriContractMappers.normalizeFitnessGoal(fitnessGoal);
    final json =
        await _request(
              'PUT',
              '/api/v1/profile/me',
              body: {
                'age': age,
                'height_cm': heightCm,
                'weight_kg': weightKg,
                'gender': normGender,
                'dietary_preference': normDiet,
                'activity_level': normActivity,
                'fitness_goal': normGoal,
                'allergies': healthDataConsent ? allergies : <String>[],
                'health_conditions': <String>[],
                'health_data_consent': healthDataConsent,
              },
            )
            as Map<String, dynamic>;
    return NutriProfile.fromJson(json);
  }

  Future<List<CatalogFood>> searchFoods(
    String query, {
    String? category,
    String? dietaryType,
    int limit = 25,
  }) async {
    final params = <String, String>{
      'q': query.trim(),
      'limit': '$limit',
      if (category != null && category.trim().isNotEmpty) 'category': category.trim(),
      if (dietaryType != null && dietaryType.trim().isNotEmpty) 'dietary_type': dietaryType.trim(),
    };
    final qs = Uri(queryParameters: params).query;
    final list = await _request('GET', '/api/v1/foods/search?$qs', auth: false) as List<dynamic>;
    return list.map((e) => CatalogFood.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<CatalogFood>> listCustomFoods() async {
    final list = await _request('GET', '/api/v1/foods/custom') as List<dynamic>;
    return list.map((e) => CatalogFood.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CatalogFood> createCustomFood({
    required String name,
    String? regionalName,
    required String category,
    required String dietaryType,
    required double caloriesPer100g,
    required double proteinPer100g,
    required double carbsPer100g,
    required double fatPer100g,
    double? fiberPer100g,
    required String servingUnitName,
    required double servingGramWeight,
  }) async {
    final json =
        await _request(
              'POST',
              '/api/v1/foods/custom',
              body: {
                'name': name,
                if (regionalName != null && regionalName.trim().isNotEmpty)
                  'regional_name': regionalName.trim(),
                'category': category,
                'dietary_type': dietaryType,
                'calories_per_100g': caloriesPer100g,
                'protein_per_100g': proteinPer100g,
                'carbs_per_100g': carbsPer100g,
                'fat_per_100g': fatPer100g,
                if (fiberPer100g != null) 'fiber_per_100g': fiberPer100g,
                'serving_unit_name': servingUnitName,
                'serving_gram_weight': servingGramWeight,
              },
            )
            as Map<String, dynamic>;
    return CatalogFood.fromJson(json);
  }

  String _querySuffix(Map<String, String?> params) {
    final clean = <String, String>{};
    params.forEach((k, v) {
      if (v != null && v.trim().isNotEmpty) clean[k] = v.trim();
    });
    if (clean.isEmpty) return '';
    return '?${Uri(queryParameters: clean).query}';
  }

  Future<CloudMealEntry> createDiaryEntry({
    int? foodId,
    int? recipeId,
    String? clientId,
    String entrySource = 'catalog',
    required String mealType,
    double portionQuantity = 1.0,
    String portionUnit = 'serving',
    String? dateIso,
    String? foodName,
    double? gramWeightConsumed,
    double? calories,
    double? protein,
    double? carbs,
    double? fat,
    double? fiber,
    double? sugar,
    double? sodiumMg,
    String? dataConfidence,
    Map<String, double>? extraMacros,
    DateTime? loggedAt,
  }) async {
    final normalizedMeal = NutriContractMappers.normalizeMealType(mealType);
    final resolvedSource = foodId != null
        ? 'catalog'
        : (recipeId != null ? 'recipe' : (entrySource == 'scanned' ? 'scanned' : 'custom'));
    final body = <String, dynamic>{
      if (clientId != null && clientId.trim().isNotEmpty) 'client_id': clientId.trim(),
      'entry_source': resolvedSource,
      if (foodId != null) 'food_id': foodId,
      if (recipeId != null) 'recipe_id': recipeId,
      'meal_type': normalizedMeal,
      'portion_quantity': portionQuantity <= 0 ? 1.0 : portionQuantity,
      'portion_unit': portionUnit.trim().isEmpty ? 'serving' : portionUnit.trim(),
      if (dateIso != null) 'date': dateIso,
      if (foodName != null && foodName.trim().isNotEmpty) 'food_name': foodName.trim(),
      if (gramWeightConsumed != null && gramWeightConsumed > 0) 'gram_weight_consumed': gramWeightConsumed,
      if (calories != null) 'calories': calories,
      if (protein != null) 'protein': protein,
      if (carbs != null) 'carbs': carbs,
      if (fat != null) 'fat': fat,
      if (fiber != null) 'fiber': fiber,
      if (sugar != null) 'sugar': sugar,
      if (sodiumMg != null) 'sodium_mg': sodiumMg,
      if (dataConfidence != null) 'data_confidence': dataConfidence,
      if (extraMacros != null && extraMacros.isNotEmpty) 'extra_macros': extraMacros,
      if (loggedAt != null) 'logged_at': loggedAt.toUtc().toIso8601String(),
    };
    final json = await _request('POST', '/api/v1/diary/entries', body: body) as Map<String, dynamic>;
    return CloudMealEntry.fromJson(json);
  }

  Future<List<CloudMealEntry>> listDiaryEntries({String? dateIso, String? mealType}) async {
    final qs = _querySuffix({
      'date': dateIso,
      if (mealType != null) 'meal_type': NutriContractMappers.normalizeMealType(mealType),
    });
    final list = await _request('GET', '/api/v1/diary/entries$qs') as List<dynamic>;
    return list.map((e) => CloudMealEntry.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<CloudMealEntry>> getDiaryHistory({
    String? startDateIso,
    String? endDateIso,
    String? mealType,
    int limit = 100,
    int offset = 0,
  }) async {
    final qs = _querySuffix({
      'start_date': startDateIso,
      'end_date': endDateIso,
      if (mealType != null) 'meal_type': NutriContractMappers.normalizeMealType(mealType),
      'limit': '$limit',
      'offset': '$offset',
    });
    final list = await _request('GET', '/api/v1/diary/history$qs') as List<dynamic>;
    return list.map((e) => CloudMealEntry.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CloudMealEntry> updateDiaryEntry(int entryId, Map<String, dynamic> patch) async {
    final normalized = Map<String, dynamic>.from(patch);
    if (normalized['meal_type'] is String) {
      normalized['meal_type'] = NutriContractMappers.normalizeMealType(normalized['meal_type'] as String);
    }
    final json =
        await _request('PATCH', '/api/v1/diary/entries/$entryId', body: normalized) as Map<String, dynamic>;
    return CloudMealEntry.fromJson(json);
  }

  Future<void> deleteDiaryEntry(int entryId) async {
    await _request('DELETE', '/api/v1/diary/entries/$entryId');
  }

  Future<CloudSyncBatchResult<CloudMealEntry>> syncDiaryEntries(List<Map<String, dynamic>> items) async {
    final json = await _request('POST', '/api/v1/diary/sync', body: {'items': items}) as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, CloudMealEntry.fromJson);
  }

  /// Calls the SmartMeal Marketplace API through the existing session, refresh
  /// and transport handling. Pass `auth: false` for public discovery endpoints.
  Future<dynamic> marketplaceRequest(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
  }) =>
      _request(method, '/api/v1/marketplace$path', body: body, auth: auth);

  Future<CloudSyncPullResult<CloudMealEntry>> pullDiaryChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) async {
    final qs = _querySuffix({
      if (since != null) 'since': since.toUtc().toIso8601String(),
      'include_deleted': '$includeDeleted',
      'limit': '$limit',
      'offset': '$offset',
    });
    final json = await _request('GET', '/api/v1/diary/changes$qs') as Map<String, dynamic>;
    return CloudSyncPullResult.fromJson(json, CloudMealEntry.fromJson);
  }

  Future<Map<String, dynamic>> fetchDailyDiarySummary({String? dateIso}) async {
    final qs = dateIso == null ? '' : '?date=$dateIso';
    return await _request('GET', '/api/v1/diary/summary$qs') as Map<String, dynamic>;
  }

  Future<GeneratedRecipe> generateRecipe({
    required List<String> availableIngredients,
    List<String> preferredCuisines = const ['Indian'],
    int? maxPrepTimeMinutes,
    int servings = 2,
    String? mealType,
    String? budgetInr,
    String? notes,
    bool pantryStaplesAvailable = true,
  }) async {
    final cuisine = preferredCuisines.isNotEmpty && preferredCuisines.first.trim().isNotEmpty
        ? preferredCuisines.first.trim()
        : 'Indian';
    final cappedTime = maxPrepTimeMinutes?.clamp(5, 180);
    final cappedServings = servings.clamp(1, 12);
    final normalizedMeal = mealType != null && mealType.trim().isNotEmpty
        ? NutriContractMappers.normalizeMealType(mealType)
        : null;

    final json =
        await _request(
              'POST',
              '/api/v1/recipes/generate',
              timeout: const Duration(seconds: 45),
              body: {
                'available_ingredients': availableIngredients,
                'pantry_staples_available': pantryStaplesAvailable,
                'cuisine_preference': cuisine,
                if (cappedTime != null) 'max_cooking_time_minutes': cappedTime,
                'target_servings': cappedServings,
                'budget_tier': NutriContractMappers.budgetTierFromInr(budgetInr),
                if (normalizedMeal != null) 'meal_type': normalizedMeal,
              },
            )
            as Map<String, dynamic>;
    return GeneratedRecipe.fromJson(json);
  }

  Future<List<GeneratedRecipe>> listSavedRecipes() async {
    final list = await _request('GET', '/api/v1/recipes/saved') as List<dynamic>;
    return list
        .map((e) => GeneratedRecipe.fromJson(e as Map<String, dynamic>, savedId: (e['id'] as num?)?.toInt()))
        .toList();
  }

  Future<GeneratedRecipe> saveRecipe(GeneratedRecipe recipe) async {
    final json =
        await _request(
              'POST',
              '/api/v1/recipes/saved',
              body: {
                if (recipe.clientId != null && recipe.clientId!.trim().isNotEmpty)
                  'client_id': recipe.clientId!.trim(),
                'title': recipe.title,
                'description': recipe.description,
                'servings': recipe.servings,
                'prep_time_minutes': recipe.prepTimeMinutes,
                'cook_time_minutes': recipe.cookTimeMinutes,
                'cuisine': recipe.cuisine,
                'ingredients': recipe.ingredients.map((e) => e.toJson()).toList(),
                'instructions': recipe.instructions,
                'nutrition': recipe.rawNutrition,
                'safety': recipe.rawSafety,
                'nutrition_explanation': recipe.nutritionExplanation,
                'estimated_cost_inr': recipe.estimatedCostInr,
              },
            )
            as Map<String, dynamic>;
    return GeneratedRecipe.fromJson(json, savedId: (json['id'] as num?)?.toInt());
  }

  Future<void> deleteSavedRecipe(int recipeId) async {
    await _request('DELETE', '/api/v1/recipes/saved/$recipeId');
  }

  Future<CloudSyncBatchResult<GeneratedRecipe>> syncSavedRecipes(List<Map<String, dynamic>> items) async {
    final json =
        await _request('POST', '/api/v1/recipes/saved/sync', body: {'items': items}) as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(
      json,
      (m) => GeneratedRecipe.fromJson(m, savedId: (m['id'] as num?)?.toInt()),
    );
  }

  Future<CloudSyncPullResult<GeneratedRecipe>> pullSavedRecipeChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) async {
    final qs = _querySuffix({
      if (since != null) 'since': since.toUtc().toIso8601String(),
      'include_deleted': '$includeDeleted',
      'limit': '$limit',
      'offset': '$offset',
    });
    final json = await _request('GET', '/api/v1/recipes/saved/changes$qs') as Map<String, dynamic>;
    return CloudSyncPullResult.fromJson(
      json,
      (m) => GeneratedRecipe.fromJson(m, savedId: (m['id'] as num?)?.toInt()),
    );
  }

  // ---------------------------------------------------------------------------
  // Water Tracking
  // ---------------------------------------------------------------------------

  Future<CloudWaterLog> logWater({
    String? clientId,
    DateTime? loggedAt,
    String? dateIso,
    required int amountMl,
    String? note,
  }) async {
    final json =
        await _request(
              'POST',
              '/api/v1/water',
              body: {
                if (clientId != null && clientId.trim().isNotEmpty) 'client_id': clientId.trim(),
                if (loggedAt != null) 'logged_at': loggedAt.toUtc().toIso8601String(),
                if (dateIso != null) 'date': dateIso,
                'amount_ml': amountMl.clamp(1, 10000),
                if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
              },
            )
            as Map<String, dynamic>;
    return CloudWaterLog.fromJson(json);
  }

  Future<List<CloudWaterLog>> listWaterLogs({
    String? dateIso,
    String? startDateIso,
    String? endDateIso,
    int limit = 100,
    int offset = 0,
  }) async {
    final qs = _querySuffix({
      'date': dateIso,
      'start_date': startDateIso,
      'end_date': endDateIso,
      'limit': '$limit',
      'offset': '$offset',
    });
    final list = await _request('GET', '/api/v1/water$qs') as List<dynamic>;
    return list.map((e) => CloudWaterLog.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CloudWaterDailySummary> fetchWaterDailySummary({String? dateIso}) async {
    final qs = _querySuffix({'date': dateIso});
    final json = await _request('GET', '/api/v1/water/daily$qs') as Map<String, dynamic>;
    return CloudWaterDailySummary.fromJson(json);
  }

  Future<List<CloudWaterHistoryDay>> fetchWaterHistory({
    String? startDateIso,
    String? endDateIso,
    int days = 30,
  }) async {
    final qs = _querySuffix({'start_date': startDateIso, 'end_date': endDateIso, 'days': '$days'});
    final list = await _request('GET', '/api/v1/water/history$qs') as List<dynamic>;
    return list.map((e) => CloudWaterHistoryDay.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CloudWaterLog> updateWaterLog(int logId, Map<String, dynamic> patch) async {
    final json = await _request('PATCH', '/api/v1/water/$logId', body: patch) as Map<String, dynamic>;
    return CloudWaterLog.fromJson(json);
  }

  Future<void> deleteWaterLog(int logId) async {
    await _request('DELETE', '/api/v1/water/$logId');
  }

  Future<CloudSyncBatchResult<CloudWaterLog>> syncWaterLogs(List<Map<String, dynamic>> items) async {
    final json = await _request('POST', '/api/v1/water/sync', body: {'items': items}) as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, CloudWaterLog.fromJson);
  }

  Future<CloudSyncPullResult<CloudWaterLog>> pullWaterChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) async {
    final qs = _querySuffix({
      if (since != null) 'since': since.toUtc().toIso8601String(),
      'include_deleted': '$includeDeleted',
      'limit': '$limit',
      'offset': '$offset',
    });
    final json = await _request('GET', '/api/v1/water/changes$qs') as Map<String, dynamic>;
    return CloudSyncPullResult.fromJson(json, CloudWaterLog.fromJson);
  }

  // ---------------------------------------------------------------------------
  // Body Weight & Measurements
  // ---------------------------------------------------------------------------

  Future<CloudBodyweightLog> logBodyweight({
    String? clientId,
    DateTime? loggedAt,
    String? dateIso,
    required double weightKg,
    String? note,
  }) async {
    final json =
        await _request(
              'POST',
              '/api/v1/body/weight',
              body: {
                if (clientId != null && clientId.trim().isNotEmpty) 'client_id': clientId.trim(),
                if (loggedAt != null) 'logged_at': loggedAt.toUtc().toIso8601String(),
                if (dateIso != null) 'date': dateIso,
                'weight_kg': weightKg,
                if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
              },
            )
            as Map<String, dynamic>;
    return CloudBodyweightLog.fromJson(json);
  }

  Future<List<CloudBodyweightLog>> listBodyweightLogs({
    String? startDateIso,
    String? endDateIso,
    int limit = 100,
    int offset = 0,
  }) async {
    final qs = _querySuffix({
      'start_date': startDateIso,
      'end_date': endDateIso,
      'limit': '$limit',
      'offset': '$offset',
    });
    final list = await _request('GET', '/api/v1/body/weight$qs') as List<dynamic>;
    return list.map((e) => CloudBodyweightLog.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CloudBodyweightLog> updateBodyweightLog(int entryId, Map<String, dynamic> patch) async {
    final json = await _request('PATCH', '/api/v1/body/weight/$entryId', body: patch) as Map<String, dynamic>;
    return CloudBodyweightLog.fromJson(json);
  }

  Future<void> deleteBodyweightLog(int entryId) async {
    await _request('DELETE', '/api/v1/body/weight/$entryId');
  }

  Future<CloudSyncBatchResult<CloudBodyweightLog>> syncBodyweightLogs(
    List<Map<String, dynamic>> items,
  ) async {
    final json =
        await _request('POST', '/api/v1/body/weight/sync', body: {'items': items}) as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, CloudBodyweightLog.fromJson);
  }

  Future<CloudBodyMeasurement> logBodyMeasurement({
    String? clientId,
    DateTime? loggedAt,
    String? dateIso,
    required String metricKey,
    required double value,
    double? leftValue,
    double? rightValue,
    double? lowValue,
    int? pulse,
    String? unit,
    String? note,
  }) async {
    final json =
        await _request(
              'POST',
              '/api/v1/body/measurements',
              body: {
                if (clientId != null && clientId.trim().isNotEmpty) 'client_id': clientId.trim(),
                if (loggedAt != null) 'logged_at': loggedAt.toUtc().toIso8601String(),
                if (dateIso != null) 'date': dateIso,
                'metric_key': metricKey,
                'value': value,
                if (leftValue != null) 'left_value': leftValue,
                if (rightValue != null) 'right_value': rightValue,
                if (lowValue != null) 'low_value': lowValue,
                if (pulse != null) 'pulse': pulse,
                if (unit != null && unit.trim().isNotEmpty) 'unit': unit.trim(),
                if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
              },
            )
            as Map<String, dynamic>;
    return CloudBodyMeasurement.fromJson(json);
  }

  Future<List<CloudBodyMeasurement>> listBodyMeasurements({
    String? metricKey,
    String? startDateIso,
    String? endDateIso,
    int limit = 100,
    int offset = 0,
  }) async {
    final qs = _querySuffix({
      'metric_key': metricKey,
      'start_date': startDateIso,
      'end_date': endDateIso,
      'limit': '$limit',
      'offset': '$offset',
    });
    final list = await _request('GET', '/api/v1/body/measurements$qs') as List<dynamic>;
    return list.map((e) => CloudBodyMeasurement.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> deleteBodyMeasurement(int entryId) async {
    await _request('DELETE', '/api/v1/body/measurements/$entryId');
  }

  Future<CloudSyncBatchResult<CloudBodyMeasurement>> syncBodyMeasurements(
    List<Map<String, dynamic>> items,
  ) async {
    final json =
        await _request('POST', '/api/v1/body/measurements/sync', body: {'items': items})
            as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, CloudBodyMeasurement.fromJson);
  }

  Future<CloudCustomMeasurementDef> createCustomMeasureDef({
    String? clientId,
    required String name,
    required String unit,
    bool isLength = true,
  }) async {
    final json =
        await _request(
              'POST',
              '/api/v1/body/custom-measures',
              body: {
                if (clientId != null && clientId.trim().isNotEmpty) 'client_id': clientId.trim(),
                'name': name,
                'unit': unit,
                'is_length': isLength,
              },
            )
            as Map<String, dynamic>;
    return CloudCustomMeasurementDef.fromJson(json);
  }

  Future<List<CloudCustomMeasurementDef>> listCustomMeasureDefs() async {
    final list = await _request('GET', '/api/v1/body/custom-measures') as List<dynamic>;
    return list.map((e) => CloudCustomMeasurementDef.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CloudSyncBatchResult<CloudCustomMeasurementDef>> syncCustomMeasureDefs(
    List<Map<String, dynamic>> items,
  ) async {
    final json =
        await _request('POST', '/api/v1/body/custom-measures/sync', body: {'items': items})
            as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, CloudCustomMeasurementDef.fromJson);
  }

  Future<CloudBodyProgressSummary> fetchBodyProgress() async {
    final json = await _request('GET', '/api/v1/body/progress') as Map<String, dynamic>;
    return CloudBodyProgressSummary.fromJson(json);
  }

  // ---------------------------------------------------------------------------
  // Workouts, Routines, Custom Exercises & Personal Records
  // ---------------------------------------------------------------------------

  Future<CloudWorkoutSession> createWorkoutSession(Map<String, dynamic> payload) async {
    final json = await _request('POST', '/api/v1/workouts/sessions', body: payload) as Map<String, dynamic>;
    return CloudWorkoutSession.fromJson(json);
  }

  Future<List<CloudWorkoutSession>> listWorkoutSessions({
    String? startDateIso,
    String? endDateIso,
    String? routineClientId,
    int limit = 50,
    int offset = 0,
  }) async {
    final qs = _querySuffix({
      'start_date': startDateIso,
      'end_date': endDateIso,
      'routine_client_id': routineClientId,
      'limit': '$limit',
      'offset': '$offset',
    });
    final list = await _request('GET', '/api/v1/workouts/sessions$qs') as List<dynamic>;
    return list.map((e) => CloudWorkoutSession.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CloudWorkoutSession> updateWorkoutSession(int sessionId, Map<String, dynamic> payload) async {
    final json =
        await _request('PUT', '/api/v1/workouts/sessions/$sessionId', body: payload) as Map<String, dynamic>;
    return CloudWorkoutSession.fromJson(json);
  }

  Future<void> deleteWorkoutSession(int sessionId) async {
    await _request('DELETE', '/api/v1/workouts/sessions/$sessionId');
  }

  Future<CloudSyncBatchResult<CloudWorkoutSession>> syncWorkoutSessions(
    List<Map<String, dynamic>> items, {
    bool recalculatePrs = true,
  }) async {
    final json =
        await _request(
              'POST',
              '/api/v1/workouts/sessions/sync',
              body: {'items': items, 'recalculate_prs': recalculatePrs},
            )
            as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, CloudWorkoutSession.fromJson);
  }

  Future<CloudWorkoutRoutine> createWorkoutRoutine(Map<String, dynamic> payload) async {
    final json = await _request('POST', '/api/v1/workouts/routines', body: payload) as Map<String, dynamic>;
    return CloudWorkoutRoutine.fromJson(json);
  }

  Future<List<CloudWorkoutRoutine>> listWorkoutRoutines({bool includeArchived = true}) async {
    final qs = _querySuffix({'include_archived': '$includeArchived'});
    final list = await _request('GET', '/api/v1/workouts/routines$qs') as List<dynamic>;
    return list.map((e) => CloudWorkoutRoutine.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CloudSyncBatchResult<CloudWorkoutRoutine>> syncWorkoutRoutines(
    List<Map<String, dynamic>> items,
  ) async {
    final json =
        await _request('POST', '/api/v1/workouts/routines/sync', body: {'items': items})
            as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, CloudWorkoutRoutine.fromJson);
  }

  Future<CloudCustomExercise> createCustomExercise(Map<String, dynamic> payload) async {
    final json =
        await _request('POST', '/api/v1/workouts/exercises/custom', body: payload) as Map<String, dynamic>;
    return CloudCustomExercise.fromJson(json);
  }

  Future<List<CloudCustomExercise>> listCustomExercises() async {
    final list = await _request('GET', '/api/v1/workouts/exercises/custom') as List<dynamic>;
    return list.map((e) => CloudCustomExercise.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CloudSyncBatchResult<CloudCustomExercise>> syncCustomExercises(
    List<Map<String, dynamic>> items,
  ) async {
    final json =
        await _request('POST', '/api/v1/workouts/exercises/custom/sync', body: {'items': items})
            as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, CloudCustomExercise.fromJson);
  }

  Future<List<CloudPersonalRecord>> listPersonalRecords({String? exerciseKey}) async {
    final qs = _querySuffix({'exercise_key': exerciseKey});
    final list = await _request('GET', '/api/v1/workouts/prs$qs') as List<dynamic>;
    return list.map((e) => CloudPersonalRecord.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CloudSyncBatchResult<CloudPersonalRecord>> syncPersonalRecords(
    List<Map<String, dynamic>> items,
  ) async {
    final json =
        await _request('POST', '/api/v1/workouts/prs/sync', body: {'items': items}) as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, CloudPersonalRecord.fromJson);
  }

  Future<List<CloudExerciseHistoryEntry>> fetchExerciseHistory(
    String exerciseKey, {
    int limit = 30,
    int offset = 0,
  }) async {
    final qs = _querySuffix({'limit': '$limit', 'offset': '$offset'});
    final list =
        await _request('GET', '/api/v1/workouts/exercises/${Uri.encodeComponent(exerciseKey)}/history$qs')
            as List<dynamic>;
    return list.map((e) => CloudExerciseHistoryEntry.fromJson(e as Map<String, dynamic>)).toList();
  }

  // ---------------------------------------------------------------------------
  // Kitchen: Pantry, Grocery & INR Budget Settings
  // ---------------------------------------------------------------------------

  Future<PantryItem> createPantryItem(PantryItem item) async {
    final json =
        await _request(
              'POST',
              '/api/v1/kitchen/pantry',
              body: {
                'client_id': item.id,
                'name': item.name,
                'quantity': item.quantity,
                'unit': item.unit,
                'category': item.category,
                if (item.expiryDate != null)
                  'expiry_date': NutriContractMappers.isoDateOnly(item.expiryDate!),
                'low_stock_threshold': item.lowStockThreshold,
              },
            )
            as Map<String, dynamic>;
    return PantryItem.fromJson(json);
  }

  Future<List<PantryItem>> listPantryItems({bool lowStockOnly = false}) async {
    final qs = _querySuffix({'low_stock_only': '$lowStockOnly'});
    final list = await _request('GET', '/api/v1/kitchen/pantry$qs') as List<dynamic>;
    return list.map((e) => PantryItem.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CloudSyncBatchResult<PantryItem>> syncPantryItems(List<Map<String, dynamic>> items) async {
    final json =
        await _request('POST', '/api/v1/kitchen/pantry/sync', body: {'items': items}) as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, PantryItem.fromJson);
  }

  Future<GroceryItem> createGroceryItem(GroceryItem item) async {
    final json =
        await _request(
              'POST',
              '/api/v1/kitchen/grocery',
              body: {
                'client_id': item.id,
                'name': item.name,
                'quantity': item.quantity,
                'unit': item.unit,
                'estimated_cost_inr': item.estimatedCostInr ?? 0.0,
                'purchased': item.purchased,
                'source_label': item.sourceLabel ?? 'Manual',
              },
            )
            as Map<String, dynamic>;
    return GroceryItem.fromJson(json);
  }

  Future<List<GroceryItem>> listGroceryItems() async {
    final list = await _request('GET', '/api/v1/kitchen/grocery') as List<dynamic>;
    return list.map((e) => GroceryItem.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CloudSyncBatchResult<GroceryItem>> syncGroceryItems(List<Map<String, dynamic>> items) async {
    final json =
        await _request('POST', '/api/v1/kitchen/grocery/sync', body: {'items': items})
            as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, GroceryItem.fromJson);
  }

  Future<CloudKitchenSettings> fetchKitchenSettings() async {
    final json = await _request('GET', '/api/v1/kitchen/settings') as Map<String, dynamic>;
    return CloudKitchenSettings.fromJson(json);
  }

  Future<CloudKitchenSettings> updateKitchenSettings({
    double? groceryBudgetInr,
    String currency = 'INR',
  }) async {
    final json =
        await _request(
              'PUT',
              '/api/v1/kitchen/settings',
              body: {
                if (groceryBudgetInr != null) 'grocery_budget_inr': groceryBudgetInr,
                'currency': currency,
              },
            )
            as Map<String, dynamic>;
    return CloudKitchenSettings.fromJson(json);
  }

  // ---------------------------------------------------------------------------
  // Meal Plans, Progress Records & Unified Sync Pull
  // ---------------------------------------------------------------------------

  Future<CloudMealPlan> createMealPlan(Map<String, dynamic> payload) async {
    final json = await _request('POST', '/api/v1/plans/meals', body: payload) as Map<String, dynamic>;
    return CloudMealPlan.fromJson(json);
  }

  Future<List<CloudMealPlan>> listMealPlans() async {
    final list = await _request('GET', '/api/v1/plans/meals') as List<dynamic>;
    return list.map((e) => CloudMealPlan.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<CloudSyncBatchResult<CloudMealPlan>> syncMealPlans(List<Map<String, dynamic>> items) async {
    final json =
        await _request('POST', '/api/v1/plans/meals/sync', body: {'items': items}) as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, CloudMealPlan.fromJson);
  }

  Future<CloudProgressRecord> upsertProgressRecord(Map<String, dynamic> payload) async {
    final json = await _request('POST', '/api/v1/plans/progress', body: payload) as Map<String, dynamic>;
    return CloudProgressRecord.fromJson(json);
  }

  Future<CloudSyncBatchResult<CloudProgressRecord>> syncProgressRecords(
    List<Map<String, dynamic>> items,
  ) async {
    final json =
        await _request('POST', '/api/v1/plans/progress/sync', body: {'items': items}) as Map<String, dynamic>;
    return CloudSyncBatchResult.fromJson(json, CloudProgressRecord.fromJson);
  }

  Future<CloudSyncPullResult<T>> _pullEndpoint<T>(
    String path,
    T Function(Map<String, dynamic>) decode, {
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) async {
    final qs = _querySuffix({
      if (since != null) 'since': since.toUtc().toIso8601String(),
      'include_deleted': '$includeDeleted',
      'limit': '$limit',
      'offset': '$offset',
    });
    final json = await _request('GET', '$path$qs') as Map<String, dynamic>;
    return CloudSyncPullResult.fromJson(json, decode);
  }

  Future<CloudSyncPullResult<CloudBodyweightLog>> pullBodyweightChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) => _pullEndpoint(
    '/api/v1/body/weight/changes',
    CloudBodyweightLog.fromJson,
    since: since,
    includeDeleted: includeDeleted,
    limit: limit,
    offset: offset,
  );

  Future<CloudSyncPullResult<CloudBodyMeasurement>> pullBodyMeasurementChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) => _pullEndpoint(
    '/api/v1/body/measurements/changes',
    CloudBodyMeasurement.fromJson,
    since: since,
    includeDeleted: includeDeleted,
    limit: limit,
    offset: offset,
  );

  Future<CloudSyncPullResult<CloudCustomMeasurementDef>> pullCustomMeasureChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) => _pullEndpoint(
    '/api/v1/body/custom-measures/changes',
    CloudCustomMeasurementDef.fromJson,
    since: since,
    includeDeleted: includeDeleted,
    limit: limit,
    offset: offset,
  );

  Future<CloudSyncPullResult<CloudWorkoutSession>> pullWorkoutSessionChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 50,
    int offset = 0,
  }) => _pullEndpoint(
    '/api/v1/workouts/sessions/changes',
    CloudWorkoutSession.fromJson,
    since: since,
    includeDeleted: includeDeleted,
    limit: limit,
    offset: offset,
  );

  Future<CloudSyncPullResult<CloudWorkoutRoutine>> pullWorkoutRoutineChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) => _pullEndpoint(
    '/api/v1/workouts/routines/changes',
    CloudWorkoutRoutine.fromJson,
    since: since,
    includeDeleted: includeDeleted,
    limit: limit,
    offset: offset,
  );

  Future<CloudSyncPullResult<CloudCustomExercise>> pullCustomExerciseChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) => _pullEndpoint(
    '/api/v1/workouts/exercises/custom/changes',
    CloudCustomExercise.fromJson,
    since: since,
    includeDeleted: includeDeleted,
    limit: limit,
    offset: offset,
  );

  Future<CloudSyncPullResult<CloudPersonalRecord>> pullPersonalRecordChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) => _pullEndpoint(
    '/api/v1/workouts/prs/changes',
    CloudPersonalRecord.fromJson,
    since: since,
    includeDeleted: includeDeleted,
    limit: limit,
    offset: offset,
  );

  Future<CloudSyncPullResult<PantryItem>> pullPantryChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) => _pullEndpoint(
    '/api/v1/kitchen/pantry/changes',
    PantryItem.fromJson,
    since: since,
    includeDeleted: includeDeleted,
    limit: limit,
    offset: offset,
  );

  Future<CloudSyncPullResult<GroceryItem>> pullGroceryChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) => _pullEndpoint(
    '/api/v1/kitchen/grocery/changes',
    GroceryItem.fromJson,
    since: since,
    includeDeleted: includeDeleted,
    limit: limit,
    offset: offset,
  );

  Future<CloudSyncPullResult<CloudMealPlan>> pullMealPlanChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) => _pullEndpoint(
    '/api/v1/plans/meals/changes',
    CloudMealPlan.fromJson,
    since: since,
    includeDeleted: includeDeleted,
    limit: limit,
    offset: offset,
  );

  Future<CloudSyncPullResult<CloudProgressRecord>> pullProgressRecordChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 100,
    int offset = 0,
  }) => _pullEndpoint(
    '/api/v1/plans/progress/changes',
    CloudProgressRecord.fromJson,
    since: since,
    includeDeleted: includeDeleted,
    limit: limit,
    offset: offset,
  );

  Future<CloudUnifiedSyncPull> pullAllChanges({
    DateTime? since,
    bool includeDeleted = true,
    int limit = 200,
  }) async {
    final qs = _querySuffix({
      if (since != null) 'since': since.toUtc().toIso8601String(),
      'include_deleted': '$includeDeleted',
      'limit': '$limit',
    });
    final json = await _request('GET', '/api/v1/sync/pull$qs') as Map<String, dynamic>;
    return CloudUnifiedSyncPull.fromJson(json);
  }

  Future<CoachReplyResult> sendCoachMessage({
    required String message,
    required List<CoachMessage> history,
    List<String> pantryItems = const [],
    int? waterMlToday,
  }) async {
    final json =
        await _request(
              'POST',
              '/api/v1/coach/chat',
              timeout: const Duration(seconds: 35),
              body: {
                'message': message,
                'history': history
                    .where((m) => !m.isError)
                    .take(12)
                    .map((m) => {'role': m.role, 'content': m.content})
                    .toList(),
                'pantry_items': pantryItems.take(25).toList(),
                if (waterMlToday != null) 'water_ml_today': waterMlToday,
              },
            )
            as Map<String, dynamic>;
    return CoachReplyResult(
      reply: (json['reply'] as String?) ?? '',
      suggestedFollowups:
          (json['suggested_followups'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      provider: (json['provider'] as String?) ?? 'gemini',
      model: (json['model'] as String?) ?? 'gemini-3.1-flash-lite',
      usedProfileContext: json['used_profile_context'] as bool? ?? false,
      usedDiaryContext: json['used_diary_context'] as bool? ?? false,
    );
  }

  Future<ScannerAnalysisResult> analyzeFoodImage({
    required String imageBase64,
    String mimeType = 'image/jpeg',
    String? mealTypeHint,
  }) async {
    final json =
        await _request(
              'POST',
              '/api/v1/scanner/analyze',
              timeout: const Duration(seconds: 45),
              body: {
                'image_base64': imageBase64,
                'mime_type': mimeType,
                if (mealTypeHint != null) 'meal_type_hint': mealTypeHint,
              },
            )
            as Map<String, dynamic>;
    final items =
        (json['items'] as List<dynamic>?)
            ?.map((e) => ScannedFoodItem.fromJson(e as Map<String, dynamic>))
            .toList() ??
        const <ScannedFoodItem>[];
    return ScannerAnalysisResult(
      dishSummary: (json['dish_summary'] as String?) ?? 'Scanned meal',
      items: items,
      disclaimer: (json['disclaimer'] as String?) ?? 'Visual portion estimate — review before logging.',
      provider: (json['provider'] as String?) ?? 'gemini',
      model: (json['model'] as String?) ?? 'gemini-3.1-flash-lite',
    );
  }
}
