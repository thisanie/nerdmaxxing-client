import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

import '../models/daily_quest.dart';
import 'api_client.dart';

class DailyQuestsService {
  final ApiClient api;

  DailyQuestsService(this.api);

  Future<List<AdminDailyQuest>> listAdminQuests() async {
    final data = await api.get('/admin/daily-quests');
    final items = data is List
        ? data
        : data is Map
        ? data['quests'] ?? data['items'] ?? data['data']
        : null;
    if (items is! List) {
      throw ApiException(null, 'The Daily Quest list could not be read.');
    }
    return items
        .whereType<Map>()
        .map(
          (item) => AdminDailyQuest.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList();
  }

  Future<List<AdminDailyQuestAttempt>> listAdminAttempts({
    String status = 'PENDING_REVIEW',
  }) async {
    final data = await api.get(
      '/admin/daily-quests/attempts',
      query: {'status': status},
    );
    final items = data is List
        ? data
        : data is Map
        ? data['attempts'] ?? data['items'] ?? data['data']
        : null;
    if (items is! List) {
      throw ApiException(null, 'Daily Quest evidence could not be read.');
    }
    return items
        .whereType<Map>()
        .map(
          (item) => AdminDailyQuestAttempt.fromJson(
            Map<String, dynamic>.from(item),
          ),
        )
        .toList();
  }

  Future<String> getAdminAttemptEvidenceUrl(String attemptId) async {
    final data = await api.get(
      '/admin/daily-quests/attempts/$attemptId/evidence-url',
    );
    if (data is String && data.isNotEmpty) return data;
    if (data is Map) {
      final response = Map<String, dynamic>.from(data);
      for (final key in ['url', 'evidence_url', 'signed_url', 'download_url']) {
        final value = response[key];
        if (value is String && value.isNotEmpty) return value;
      }
      for (final value in response.values) {
        if (value is String && value.isNotEmpty) return value;
      }
    }
    throw ApiException(null, 'The Daily Quest evidence link could not be read.');
  }

  Future<void> reviewAdminAttempt({
    required String attemptId,
    required String decision,
    String? note,
  }) async {
    await api.post(
      '/admin/daily-quests/attempts/$attemptId/review',
      data: {
        'decision': decision,
        if (note != null && note.isNotEmpty) 'note': note,
      },
    );
  }

  Future<AdminDailyQuest> createAdminDraft({
    required Map<String, dynamic> payload,
  }) async {
    final data = await api.post('/admin/daily-quests', data: payload);
    if (data is! Map) {
      throw ApiException(null, 'The Daily Quest draft could not be read.');
    }
    final response = Map<String, dynamic>.from(data);
    final quest = response['quest'] ?? response['daily_quest'] ?? response;
    if (quest is! Map) {
      throw ApiException(null, 'The Daily Quest draft could not be read.');
    }
    return AdminDailyQuest.fromJson(Map<String, dynamic>.from(quest));
  }

  Future<void> scheduleAdminQuest({
    required String questId,
    required DateTime localDate,
  }) async {
    final formattedDate =
        '${localDate.year.toString().padLeft(4, '0')}-'
        '${localDate.month.toString().padLeft(2, '0')}-'
        '${localDate.day.toString().padLeft(2, '0')}';
    await api.post(
      '/admin/daily-quests/$questId/schedule',
      data: {'local_date': formattedDate},
    );
  }

  Future<String> getLocalTimezone() async {
    try {
      return (await FlutterTimezone.getLocalTimezone()).identifier;
    } catch (_) {
      return 'UTC';
    }
  }

  Future<DailyQuestArchivePage> getArchive({
    String? timezone,
    String? before,
    int limit = 30,
  }) async {
    final resolvedTimezone = timezone ?? await getLocalTimezone();
    final data = await api.get(
      '/daily-quests/archive',
      query: {
        'timezone': resolvedTimezone,
        'limit': limit,
        if (before != null) 'before': before,
      },
    );
    if (data is! Map || data['items'] is! List) {
      throw ApiException(null, 'Past Daily Challenges could not be read.');
    }
    try {
      final response = Map<String, dynamic>.from(data);
      final items = <DailyQuestArchiveItem>[];
      for (final rawItem in response['items'] as List) {
        if (rawItem is! Map) {
          throw const FormatException(
            'A past Daily Challenge item could not be read.',
          );
        }
        items.add(
          DailyQuestArchiveItem.fromJson(Map<String, dynamic>.from(rawItem)),
        );
      }
      final nextBefore = response['next_before']?.toString();
      return DailyQuestArchivePage(
        items: items,
        nextBefore: nextBefore == null || nextBefore.isEmpty
            ? null
            : nextBefore,
      );
    } on FormatException catch (error) {
      throw ApiException(null, error.message);
    }
  }

  Future<DailyQuestArchiveItem> startArchive({
    required String localDate,
    String? timezone,
  }) async {
    final resolvedTimezone = timezone ?? await getLocalTimezone();
    final data = await api.post(
      '/daily-quests/archive/${Uri.encodeComponent(localDate)}/start',
      query: {'timezone': resolvedTimezone},
    );
    return _parseArchiveItem(data);
  }

  Future<DailyQuestQuizSession> startArchiveQuizSession({
    required String localDate,
    String? timezone,
  }) async {
    final resolvedTimezone = timezone ?? await getLocalTimezone();
    final data = await api.post(
      '/daily-quests/archive/${Uri.encodeComponent(localDate)}/quiz/session',
      query: {'timezone': resolvedTimezone},
    );
    return DailyQuestQuizSession.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  Future<DailyQuestQuizSession> submitArchiveQuizAnswer({
    required String sessionId,
    required int questionIndex,
    int? answerOptionIndex,
  }) async {
    final data = await api.post(
      '/daily-quests/archive/quiz/sessions/'
      '${Uri.encodeComponent(sessionId)}/answer',
      data: {
        'question_index': questionIndex,
        'answer_option_index': answerOptionIndex,
      },
    );
    return DailyQuestQuizSession.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  Future<DailyQuestToday> getToday({String? timezone}) async {
    final resolvedTimezone = timezone ?? await getLocalTimezone();
    final data = await api.get(
      '/daily-quests/today',
      query: {'timezone': resolvedTimezone},
    );
    return DailyQuestToday.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<DailyQuestAttempt> startToday({String? timezone}) async {
    final resolvedTimezone = timezone ?? await getLocalTimezone();
    final data = await api.post(
      '/daily-quests/today/start?timezone='
      '${Uri.encodeQueryComponent(resolvedTimezone)}',
    );
    return _parseAttempt(data, fallbackStatus: 'IN_PROGRESS');
  }

  Future<DailyQuestAttempt> submitQuiz(
    List<int> answers, {
    String? timezone,
  }) async {
    final resolvedTimezone = timezone ?? await getLocalTimezone();
    final data = await api.post(
      '/daily-quests/today/quiz?timezone='
      '${Uri.encodeQueryComponent(resolvedTimezone)}',
      data: {'answers': answers},
    );
    return _parseAttempt(data, fallbackStatus: 'IN_PROGRESS');
  }

  Future<DailyQuestQuizSession> startQuizSession({String? timezone}) async {
    final resolvedTimezone = timezone ?? await getLocalTimezone();
    final data = await api.post(
      '/daily-quests/today/quiz/session?timezone='
      '${Uri.encodeQueryComponent(resolvedTimezone)}',
    );
    return DailyQuestQuizSession.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  Future<DailyQuestQuizSession> submitQuizAnswer({
    required String sessionId,
    required int questionIndex,
    int? answerOptionIndex,
  }) async {
    final data = await api.post(
      '/daily-quests/today/quiz/sessions/$sessionId/answer',
      data: {
        'question_index': questionIndex,
        'answer_option_index': answerOptionIndex,
      },
    );
    return DailyQuestQuizSession.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  Future<DailyQuestAttemptResult> getAttemptResult(String attemptId) async {
    final data = await api.get('/daily-quests/attempts/$attemptId/result');
    return DailyQuestAttemptResult.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  Future<DailyQuestAttempt> submitEvidence({
    required Uint8List bytes,
    required String filename,
    required String verificationType,
    String? timezone,
  }) async {
    _validateEvidenceSize(bytes, verificationType);

    final resolvedTimezone = timezone ?? await getLocalTimezone();
    final data = await api.post(
      '/daily-quests/today/evidence?timezone='
      '${Uri.encodeQueryComponent(resolvedTimezone)}',
      data: FormData.fromMap({
        'file': MultipartFile.fromBytes(bytes, filename: filename),
      }),
    );
    return _parseAttempt(data, fallbackStatus: 'PENDING_REVIEW');
  }

  Future<DailyQuestArchiveItem> submitArchiveEvidence({
    required String localDate,
    required Uint8List bytes,
    required String filename,
    required String verificationType,
    String? timezone,
  }) async {
    _validateEvidenceSize(bytes, verificationType);
    final resolvedTimezone = timezone ?? await getLocalTimezone();
    final data = await api.post(
      '/daily-quests/archive/${Uri.encodeComponent(localDate)}/evidence',
      query: {'timezone': resolvedTimezone},
      data: FormData.fromMap({
        'file': MultipartFile.fromBytes(bytes, filename: filename),
      }),
    );
    return _parseArchiveItem(data);
  }

  void _validateEvidenceSize(Uint8List bytes, String verificationType) {
    final normalizedType = verificationType.toUpperCase();
    final limitBytes = normalizedType == 'VIDEO'
        ? 50 * 1024 * 1024
        : 10 * 1024 * 1024;
    if (bytes.length > limitBytes) {
      final limitLabel = normalizedType == 'VIDEO' ? '50 MiB' : '10 MiB';
      throw ApiException(null, 'Choose a file smaller than $limitLabel.');
    }
  }

  DailyQuestArchiveItem _parseArchiveItem(Object? data) {
    if (data is! Map) {
      throw ApiException(null, 'The archived quest response could not be read.');
    }
    try {
      return DailyQuestArchiveItem.fromJson(Map<String, dynamic>.from(data));
    } on FormatException catch (error) {
      throw ApiException(null, error.message);
    }
  }

  DailyQuestAttempt _parseAttempt(
    Object? data, {
    required String fallbackStatus,
  }) {
    if (data is Map) {
      final response = Map<String, dynamic>.from(data);
      final attempt = response['attempt'] ??
          response['current_attempt'] ??
          response['result'];
      if (attempt is Map) {
        return DailyQuestAttempt.fromJson(Map<String, dynamic>.from(attempt));
      }
      if (response.containsKey('status') ||
          response.containsKey('state') ||
          response.containsKey('score') ||
          response.containsKey('score_percent') ||
          response.containsKey('passed') ||
          response.containsKey('completed')) {
        return DailyQuestAttempt.fromJson(response);
      }
    }
    return DailyQuestAttempt(status: fallbackStatus);
  }
}