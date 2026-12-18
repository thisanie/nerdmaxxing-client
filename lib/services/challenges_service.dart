import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../models/challenge.dart';
import '../models/challenge_detail.dart';
import 'api_client.dart';
import 'app_cache.dart';

class ChallengesService {
  final ApiClient api;
  ChallengesService(this.api);
  Future<Challenge?>? _suggestedOrigamiChallenge;

  Future<List<Challenge>> list({
    int limit = 20,
    int offset = 0,
    String? category,
  }) async {
    final data = await api.get(
      '/challenges',
      query: {'limit': limit, 'offset': offset, 'category': ?category},
    );
    if (offset == 0 && category == null) {
      await AppCache.write('challenges_initial', data);
    }
    return (data as List).map((e) => Challenge.fromJson(e)).toList();
  }

  Future<List<Challenge>?> getCachedInitial() async {
    final data = await AppCache.read('challenges_initial');
    return data is List
        ? data
              .whereType<Map>()
              .map((item) => Challenge.fromJson(Map<String, dynamic>.from(item)))
              .toList()
        : null;
  }

  Future<Challenge> getBySlug(String slug) async {
    final data = await api.get('/challenges/$slug');
    return Challenge.fromJson(data);
  }

  Future<Challenge?> getSuggestedOrigamiChallenge() {
    return _suggestedOrigamiChallenge ??= _findSuggestedOrigamiChallenge();
  }

  Future<Challenge?> _findSuggestedOrigamiChallenge() async {
    const pageSize = 100;
    for (var offset = 0; offset < 10000; offset += pageSize) {
      final challenges = await list(limit: pageSize, offset: offset);
      for (final challenge in challenges) {
        final title = challenge.title.toLowerCase();
        if (title.contains('origami') && title.contains('crane')) {
          return challenge;
        }
      }
      if (challenges.length < pageSize) break;
    }
    return null;
  }

  Future<ChallengeDetail> getDetailBySlug(String slug) async {
    final data = await api.get('/challenges/$slug/detail');
    await AppCache.write('challenge_detail_$slug', data);
    return ChallengeDetail.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<ChallengeDetail?> getCachedDetailBySlug(String slug) async {
    final data = await AppCache.read('challenge_detail_$slug');
    return data is Map
        ? ChallengeDetail.fromJson(Map<String, dynamic>.from(data))
        : null;
  }

  Future<ChessComDiagnosticResult> checkChessComProfile(
    String username,
  ) async {
    final normalizedUsername = username.trim();
    if (normalizedUsername.isEmpty) {
      throw ApiException(null, 'Enter a Chess.com username to check.');
    }
    final response = await api.post(
      '/integrations/chess_com/check',
      data: {'username': normalizedUsername},
      skipAuth: true,
    );
    if (response is! Map) {
      throw ApiException(
        null,
        'The Chess.com diagnostic returned an invalid response.',
      );
    }
    final data = Map<String, dynamic>.from(response);
    final rawRating = data['rapid_rating'];
    final rapidRating = rawRating is num
        ? rawRating
        : num.tryParse(rawRating?.toString() ?? '');
    return ChessComDiagnosticResult(
      username: data['username']?.toString(),
      profileLocation: data['profile_location']?.toString(),
      rapidRating: rapidRating,
      ratingMeets1000: data['rating_meets_1000'] == true,
    );
  }

  Future<bool> verifyProvider({
    required String verifyUrl,
    required String participantId,
    required Map<String, dynamic> input,
  }) async {
    final url = verifyUrl.trim();
    if (url.isEmpty) {
      throw ApiException(null, 'This challenge has no provider verification URL.');
    }
    if (!url.contains('{participant_id}')) {
      throw ApiException(
        null,
        'The provider verification URL is missing the participation ID placeholder.',
      );
    }

    var endpoint = url.replaceAll('{participant_id}', participantId);
    final parsedEndpoint = Uri.tryParse(endpoint);
    final apiBasePath = Uri.parse(ApiClient.baseUrl).path.replaceFirst(
      RegExp(r'/+$'),
      '',
    );
    if (parsedEndpoint != null &&
        !parsedEndpoint.hasScheme &&
        apiBasePath.isNotEmpty &&
        (parsedEndpoint.path == apiBasePath ||
            parsedEndpoint.path.startsWith('$apiBasePath/'))) {
      endpoint = parsedEndpoint
          .replace(path: parsedEndpoint.path.substring(apiBasePath.length))
          .toString();
    }
    final response = await api.post(endpoint, data: input);
    if (response is! bool) {
      throw ApiException(
        null,
        'The server returned an invalid provider verification response.',
      );
    }
    return response;
  }

  Future<bool> getSaveStatus(String slug) async {
    final data = await api.get('/challenges/$slug/save-status');
    if (data is bool) return data;
    if (data is Map) {
      return data['saved'] == true || data['is_saved'] == true;
    }
    return false;
  }

  Future<void> save(String slug) async {
    await api.post('/challenges/$slug/save');
  }

  Future<void> unsave(String slug) async {
    await api.delete('/challenges/$slug/save');
  }

  Future<Challenge> create({
    required String title,
    required Uint8List imageBytes,
    required String imageFilename,
    required List<ChallengeResource> resources,
    required String shortDescription,
    required String fullDescription,
    required String difficultyLevel,
    int? estimatedEffortMinMinutes,
    int? estimatedEffortMaxMinutes,
    required String verificationType,
  }) async {
    final payload = {
      'title': title,
      'image_url': null,
      'resources': resources.map((r) => r.toCreateJson()).toList(),
      'short_description': shortDescription,
      'full_description': fullDescription,
      'difficulty_level': difficultyLevel,
      'estimated_effort_min_minutes': ?estimatedEffortMinMinutes,
      'estimated_effort_max_minutes': ?estimatedEffortMaxMinutes,
      'estimated_duration_minutes': null,
      'category_ids': <String>[],
      'verification_type': verificationType,
    };
    final payloadJson = jsonEncode(payload);
    final data = await api.post(
      '/challenges',
      data: FormData.fromMap({
        'payload': payloadJson,
        'image': MultipartFile.fromBytes(imageBytes, filename: imageFilename),
      }),
    );
    return Challenge.fromJson(data);
  }

  Future<Challenge> createAdminChallenge({
    required Map<String, dynamic> payload,
  }) async {
    final data = await api.post('/admin/challenges', data: payload);
    return Challenge.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> scheduleDailyChallenge({
    required String challengeId,
    required DateTime date,
    required double bonusMultiplier,
  }) async {
    await api.post(
      '/admin/challenges/$challengeId/daily',
      data: {
        'daily_date':
            '${date.year.toString().padLeft(4, '0')}-'
            '${date.month.toString().padLeft(2, '0')}-'
            '${date.day.toString().padLeft(2, '0')}',
        'bonus_multiplier': bonusMultiplier,
      },
    );
  }
}

class ChessComDiagnosticResult {
  final String? username;
  final String? profileLocation;
  final num? rapidRating;
  final bool ratingMeets1000;

  const ChessComDiagnosticResult({
    required this.username,
    required this.profileLocation,
    required this.rapidRating,
    required this.ratingMeets1000,
  });
}
