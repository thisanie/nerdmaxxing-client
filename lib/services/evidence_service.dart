import '../models/evidence_submission.dart';
import 'api_client.dart';
import 'app_cache.dart';
import 'package:dio/dio.dart';
import 'dart:typed_data';

class EvidenceService {
  final ApiClient api;
  EvidenceService(this.api);

  Future<bool> hasSubmitted(
    String challengeId, {
    String? cacheKey,
  }) async {
    try {
      final data = await api.get('/evidence/status/$challengeId');
      final submitted = data is Map && data['has_submitted'] == true;
      await _cacheSubmittedFlag(cacheKey ?? challengeId, submitted);
      return submitted;
    } on ApiException catch (error) {
      if (error.isNotFound && cacheKey != null) {
        return await getCachedSubmittedFlag(cacheKey) ?? false;
      }
      rethrow;
    }
  }

  Future<bool?> getCachedSubmittedFlag(String cacheKey) async {
    final data = await AppCache.read('evidence_submitted_$cacheKey');
    return data is Map && data['has_submitted'] is bool
        ? data['has_submitted'] as bool
        : null;
  }

  Future<EvidenceSubmission?> getSubmission(String submissionId) async {
    final data = await api.get('/evidence/$submissionId');
    final submission = _parseSubmission(data);
    if (submission != null) await cacheStatus(submission);
    return submission;
  }

  Future<EvidenceQueuePage> listActiveSubmissions({
    int limit = 20,
    int offset = 0,
  }) async {
    final data = await api.get(
      '/evidence/admin/active',
      query: {'limit': limit, 'offset': offset},
    );
    return EvidenceQueuePage.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<EvidenceApprovalStatus> getApprovalStatus(String submissionId) async {
    final data = await api.get('/evidence/$submissionId/is-approved');
    return EvidenceApprovalStatus.fromJson(Map<String, dynamic>.from(data));
  }

  Future<EvidenceSubmission?> getCachedStatus(String cacheKey) async {
    final data = await AppCache.read('evidence_status_$cacheKey');
    if (data is Map && data['submitted'] == false) return null;
    return data is Map
      ? _parseSubmission(data)
        : null;
  }

  Future<void> cacheStatus(EvidenceSubmission submission) async {
    await _cacheStatus(submission.participantId, submission);
  }

  Future<EvidenceSubmission> submitText(
    String participantId, {
    required String textContent,
    String explanation = '',
    bool requiresExplanation = false,
  }) async {
    final normalizedText = textContent.trim();
    final normalizedExplanation = explanation.trim();
    if (normalizedText.isEmpty) {
      throw ApiException(null, 'Enter text evidence before submitting.');
    }
    if (normalizedText.length > 20000) {
      throw ApiException(null, 'Text evidence cannot exceed 20,000 characters.');
    }
    if (normalizedExplanation.length > 5000) {
      throw ApiException(null, 'Explanation cannot exceed 5,000 characters.');
    }
    if (requiresExplanation && normalizedExplanation.isEmpty) {
      throw ApiException(null, 'Add an explanation before submitting.');
    }

    final data = await api.post(
      '/evidence/participation/$participantId/text',
      data: {
        'text_content': normalizedText,
        if (normalizedExplanation.isNotEmpty)
          'explanation': normalizedExplanation,
      },
    );
    final submission = EvidenceSubmission.fromJson(data);
    await _cacheSubmittedFlag(submission.participantId, true);
    await cacheStatus(submission);
    return submission;
  }

  Future<EvidenceSubmission> submit(
    String participantId, {
    required String explanation,
    String? textContent,
    String? externalUrl,
    Uint8List? fileBytes,
    String? fileName,
    bool videoUpload = false,
    String? fileContentType,
  }) async {
    final uploadedFields = <String, dynamic>{};
    if (videoUpload) {
      if (fileBytes == null) {
        throw ApiException(null, 'Choose a video before submitting.');
      }
      if (fileContentType == null || fileContentType.isEmpty) {
        throw ApiException(null, 'Could not determine the video content type.');
      }

      final uploadedFileName = fileName ?? 'evidence-file';
      dynamic uploadDetails;
      try {
        uploadDetails = await api.post(
          '/evidence/participation/$participantId/upload-url',
          query: {
            'file_name': uploadedFileName,
            'content_type': fileContentType,
            'file_size': fileBytes.length,
          },
        );
      } on ApiException catch (error) {
        throw _stageError('Could not prepare video upload', error);
      }

      if (uploadDetails is! Map) {
        throw ApiException(
          null,
          'Could not prepare video upload: the server returned an invalid response.',
        );
      }
      final uploadUrl = uploadDetails['upload_url']?.toString();
      final storageKey = uploadDetails['storage_key']?.toString();
      final parsedUploadUrl = uploadUrl == null ? null : Uri.tryParse(uploadUrl);
      if (uploadUrl == null ||
          uploadUrl.isEmpty ||
          parsedUploadUrl == null ||
          !parsedUploadUrl.hasScheme ||
          parsedUploadUrl.host.isEmpty ||
          storageKey == null ||
          storageKey.isEmpty) {
        throw ApiException(
          null,
          'Could not prepare video upload: the server returned incomplete upload details.',
        );
      }

      try {
        await api.putBytesToUrl(
          uploadUrl,
          fileBytes,
          contentType: fileContentType,
        );
      } on ApiException catch (error) {
        throw _stageError('Video upload to storage failed', error);
      }

      uploadedFields.addAll({
        'uploaded_key': storageKey,
        'uploaded_file_name': uploadedFileName,
        'uploaded_content_type': fileContentType,
        'uploaded_file_size': fileBytes.length,
      });
    }

    final formFields = <String, dynamic>{
      'explanation': explanation,
      if (textContent != null && textContent.isNotEmpty)
        'text_content': textContent,
      if (externalUrl != null && externalUrl.isNotEmpty)
        'external_url': externalUrl,
      ...uploadedFields,
      if (!videoUpload && fileBytes != null)
        'file': MultipartFile.fromBytes(
          fileBytes,
          filename: fileName ?? 'evidence-file',
        ),
    };

    dynamic data;
    try {
      data = await api.post(
        '/evidence/participation/$participantId',
        data: FormData.fromMap(formFields),
      );
    } on ApiException catch (error) {
      if (videoUpload) {
        throw _stageError('Video uploaded, but evidence submission failed', error);
      }
      rethrow;
    }
    final submission = EvidenceSubmission.fromJson(data);
    await _cacheSubmittedFlag(submission.participantId, true);
    await cacheStatus(submission);
    return submission;
  }

  ApiException _stageError(String stage, ApiException error) => ApiException(
    error.statusCode,
    '$stage: ${error.message}',
    isNetworkError: error.isNetworkError,
    isTimeout: error.isTimeout,
    requestId: error.requestId,
    method: error.method,
    path: error.path,
  );

  Future<EvidenceSubmission> selfVerify(String submissionId) async {
    final data = await api.post('/evidence/$submissionId/self-verify');
    final submission = EvidenceSubmission.fromJson(data);
    await cacheStatus(submission);
    return submission;
  }

  Future<EvidenceSubmission> verify(
    String submissionId, {
    required String decision,
    String? note,
  }) async {
    final data = await api.post(
      '/evidence/$submissionId/verify',
      data: {'decision': decision, 'note': note},
    );
    final submission = EvidenceSubmission.fromJson(data);
    await cacheStatus(submission);
    return submission;
  }

  Future<void> _cacheStatus(
    String cacheKey,
    EvidenceSubmission? submission,
  ) async {
    if (cacheKey.isEmpty) return;
    await AppCache.write(
      'evidence_status_$cacheKey',
      submission == null
          ? <String, dynamic>{'submitted': false}
          : {
              'id': submission.id,
              'challenge_id': submission.challengeId,
              'participant_id': submission.participantId,
              'user_id': submission.userId,
              'status': submission.status,
              'explanation': submission.explanation,
              'submitted_at': submission.submittedAt?.toIso8601String(),
              'reviewed_at': submission.reviewedAt?.toIso8601String(),
              'aura_awarded': submission.auraAwarded,
              'day_streak': submission.dayStreak,
            },
    );
  }

  Future<void> _cacheSubmittedFlag(String cacheKey, bool submitted) async {
    if (cacheKey.isEmpty) return;
    await AppCache.write(
      'evidence_submitted_$cacheKey',
      {'has_submitted': submitted},
    );
  }

  EvidenceSubmission? _parseSubmission(dynamic data) {
    if (data is! Map) return null;
    final json = Map<String, dynamic>.from(data);
    if (json['id'] == null) return null;
    return EvidenceSubmission.fromJson(json);
  }
}
