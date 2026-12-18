import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nerdmaxxing_client/services/api_client.dart';
import 'package:nerdmaxxing_client/services/evidence_service.dart';
import 'package:nerdmaxxing_client/services/token_storage.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('submits text evidence as JSON to the text endpoint', () async {
    final api = _FakeApiClient();
    final service = EvidenceService(api);

    final submission = await service.submitText(
      'participant-1',
      textContent: '  I completed the challenge.  ',
      explanation: '  I followed the instructions.  ',
      requiresExplanation: true,
    );

    expect(submission.id, 'submission-1');
    expect(api.events, [
      'POST /evidence/participation/participant-1/text',
    ]);
    expect(api.finalBody, {
      'text_content': 'I completed the challenge.',
      'explanation': 'I followed the instructions.',
    });
  });

  test('rejects invalid text evidence without making a request', () async {
    final api = _FakeApiClient();
    final service = EvidenceService(api);

    await expectLater(
      service.submitText(
        'participant-1',
        textContent: '   ',
      ),
      throwsA(isA<ApiException>()),
    );
    await expectLater(
      service.submitText(
        'participant-1',
        textContent: 'valid text',
        requiresExplanation: true,
      ),
      throwsA(isA<ApiException>()),
    );

    expect(api.events, isEmpty);
  });

  test('omits a blank optional explanation from the JSON request', () async {
    final api = _FakeApiClient();
    final service = EvidenceService(api);

    await service.submitText(
      'participant-1',
      textContent: 'The challenge is complete.',
    );

    expect(api.finalBody, {'text_content': 'The challenge is complete.'});
  });

  test('uploads video bytes to storage then submits only metadata', () async {
    final api = _FakeApiClient();
    final service = EvidenceService(api);
    final bytes = Uint8List.fromList([1, 2, 3, 4]);

    final submission = await service.submit(
      'participant-1',
      explanation: 'Here is my attempt.',
      textContent: 'extra context',
      fileBytes: bytes,
      fileName: 'attempt.mov',
      fileContentType: 'video/quicktime',
      videoUpload: true,
    );

    expect(submission.id, 'submission-1');
    expect(api.events, [
      'POST /evidence/participation/participant-1/upload-url',
      'PUT https://storage.example/upload',
      'POST /evidence/participation/participant-1',
    ]);
    expect(api.presignQuery, {
      'file_name': 'attempt.mov',
      'content_type': 'video/quicktime',
      'file_size': 4,
    });
    expect(api.uploadedBytes, bytes);
    expect(api.uploadedContentType, 'video/quicktime');

    final form = api.finalBody as FormData;
    expect(form.files, isEmpty);
    expect(Map.fromEntries(form.fields), {
      'explanation': 'Here is my attempt.',
      'text_content': 'extra context',
      'uploaded_key': 'evidence/attempt.mov',
      'uploaded_file_name': 'attempt.mov',
      'uploaded_content_type': 'video/quicktime',
      'uploaded_file_size': '4',
    });
  });

  test('keeps non-video evidence as a multipart file upload', () async {
    final api = _FakeApiClient();
    final service = EvidenceService(api);

    await service.submit(
      'participant-1',
      explanation: 'Evidence attached.',
      fileBytes: Uint8List.fromList([8, 9]),
      fileName: 'proof.png',
    );

    expect(api.events, ['POST /evidence/participation/participant-1']);
    final form = api.finalBody as FormData;
    expect(form.files, hasLength(1));
    expect(form.files.single.key, 'file');
  });

  test('reports presign failures and does not continue to storage', () async {
    final api = _FakeApiClient()..presignFailure = ApiException(500, 'unavailable');
    final service = EvidenceService(api);

    await expectLater(
      service.submit(
        'participant-1',
        explanation: '',
        fileBytes: Uint8List.fromList([1]),
        fileName: 'attempt.mp4',
        fileContentType: 'video/mp4',
        videoUpload: true,
      ),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          contains('Could not prepare video upload'),
        ),
      ),
    );

    expect(api.events, ['POST /evidence/participation/participant-1/upload-url']);
  });

  test('reports storage failures and does not submit evidence metadata', () async {
    final api = _FakeApiClient()..storageFailure = ApiException(403, 'denied');
    final service = EvidenceService(api);

    await expectLater(
      service.submit(
        'participant-1',
        explanation: '',
        fileBytes: Uint8List.fromList([1]),
        fileName: 'attempt.mp4',
        fileContentType: 'video/mp4',
        videoUpload: true,
      ),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          contains('Video upload to storage failed'),
        ),
      ),
    );

    expect(api.events, [
      'POST /evidence/participation/participant-1/upload-url',
      'PUT https://storage.example/upload',
    ]);
  });

  test('reports final submission failures after successful storage upload', () async {
    final api = _FakeApiClient()..submissionFailure = ApiException(500, 'unavailable');
    final service = EvidenceService(api);

    await expectLater(
      service.submit(
        'participant-1',
        explanation: '',
        fileBytes: Uint8List.fromList([1]),
        fileName: 'attempt.mp4',
        fileContentType: 'video/mp4',
        videoUpload: true,
      ),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          contains('Video uploaded, but evidence submission failed'),
        ),
      ),
    );

    expect(api.events, [
      'POST /evidence/participation/participant-1/upload-url',
      'PUT https://storage.example/upload',
      'POST /evidence/participation/participant-1',
    ]);
  });
}

class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(tokenStorage: TokenStorage());

  final List<String> events = [];
  Map<String, dynamic>? presignQuery;
  Object? finalBody;
  Uint8List? uploadedBytes;
  String? uploadedContentType;
  ApiException? presignFailure;
  ApiException? storageFailure;
  ApiException? submissionFailure;

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    bool skipAuth = false,
  }) async {
    events.add('POST $path');
    if (path.endsWith('/upload-url')) {
      if (presignFailure case final error?) throw error;
      presignQuery = query;
      return {
        'upload_url': 'https://storage.example/upload',
        'storage_key': 'evidence/attempt.mov',
      };
    }
    if (submissionFailure case final error?) throw error;
    finalBody = data;
    return {
      'id': 'submission-1',
      'challenge_id': 'challenge-1',
      'participant_id': 'participant-1',
      'user_id': 'user-1',
      'status': 'PENDING',
    };
  }

  @override
  Future<void> putBytesToUrl(
    String url,
    Uint8List bytes, {
    required String contentType,
  }) async {
    events.add('PUT $url');
    if (storageFailure case final error?) throw error;
    uploadedBytes = bytes;
    uploadedContentType = contentType;
  }
}